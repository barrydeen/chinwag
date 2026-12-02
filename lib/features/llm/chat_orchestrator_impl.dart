import 'package:uuid/uuid.dart';

import '../../core/interfaces/interfaces.dart';
import '../../core/models/models.dart';
import 'openai_llm_client.dart';
import 'thinking_stream_parser.dart';
import 'token_speed_tracker.dart';

/// Default implementation of [ChatOrchestrator].
///
/// Manages user message + attachment persistence, concise conversation
/// auto-titling, streaming thinking/content updates, live `tok/s` telemetry,
/// up to [maxToolRounds] parallel client-side tool-calling rounds, automatic
/// fallback when an endpoint rejects `tools`, clean cancellation persistence,
/// and assistant regeneration.
class ChatOrchestratorImpl implements ChatOrchestrator {
  ChatOrchestratorImpl({
    required this._llmClient,
    required this._conversationRepository,
    required this._messageRepository,
    required this._endpointRepository,
    required this._settingsRepository,
    required this._toolRegistry,
    this._memoryRepository,
    this.maxToolRounds = 5,
    Uuid? uuid,
    DateTime Function()? now,
    int Function()? monotonicNowMs,
  }) : assert(maxToolRounds >= 0),
       _uuid = uuid ?? const Uuid(),
       _now = now ?? (() => DateTime.now().toUtc()),
       _monotonicNowMs = monotonicNowMs ?? _defaultMonotonicClock();

  /// Maximum number of tool-execution rounds permitted in a single turn.
  final int maxToolRounds;

  final LlmClient _llmClient;
  final ConversationRepository _conversationRepository;
  final MessageRepository _messageRepository;
  final EndpointRepository _endpointRepository;
  final SettingsRepository _settingsRepository;
  final ToolRegistry _toolRegistry;
  final MemoryRepository? _memoryRepository;
  final Uuid _uuid;
  final DateTime Function() _now;
  final int Function() _monotonicNowMs;

  static int Function() _defaultMonotonicClock() {
    final stopwatch = Stopwatch()..start();
    return () => stopwatch.elapsedMilliseconds;
  }

  /// Generates a concise single-line title from the first user prompt (or
  /// attached filename if the prompt text is empty).
  static String generateConversationTitle(
    String text, {
    List<ChatAttachment> attachments = const <ChatAttachment>[],
    int maxLength = 48,
  }) {
    var cleaned = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    cleaned = cleaned.replaceFirst(RegExp(r'^[#>*\-•\s]+'), '').trim();

    if (cleaned.isEmpty && attachments.isNotEmpty) {
      cleaned = attachments.first.fileName.trim();
    }
    if (cleaned.isEmpty) {
      return 'New Chat';
    }
    if (cleaned.length <= maxLength) {
      return cleaned;
    }

    final clipped = cleaned.substring(0, maxLength - 1);
    final lastSpace = clipped.lastIndexOf(' ');
    if (lastSpace >= (maxLength * 0.5).floor()) {
      return '${clipped.substring(0, lastSpace).trimRight()}…';
    }
    return '${clipped.trimRight()}…';
  }

  @override
  Stream<LlmTurnUpdate> sendUserMessage({
    required Conversation conversation,
    required EndpointConfig endpoint,
    required String modelId,
    required String text,
    List<ChatAttachment> attachments = const <ChatAttachment>[],
    required bool toolsEnabled,
    CancellationToken? cancelToken,
  }) async* {
    final existingMessages = await _messageRepository.listMessages(
      conversation.id,
    );
    final history = List<ChatMessage>.of(existingMessages);
    final hadUserMessages = existingMessages.any(
      (m) => m.role == MessageRole.user,
    );

    final userMessageId = _uuid.v4();
    final boundAttachments = List<ChatAttachment>.unmodifiable(
      attachments.map(
        (attachment) => attachment.messageId == userMessageId
            ? attachment
            : attachment.copyWith(messageId: userMessageId),
      ),
    );

    final userCreatedAt = _nextTimestamp(history);
    final userMessage = ChatMessage(
      id: userMessageId,
      conversationId: conversation.id,
      role: MessageRole.user,
      content: text,
      endpointId: endpoint.id,
      modelId: modelId,
      status: MessageStatus.complete,
      createdAt: userCreatedAt,
      attachments: boundAttachments,
    );

    await _messageRepository.saveMessage(userMessage);
    history.add(userMessage);

    if (!hadUserMessages && _shouldAutoTitle(conversation.title)) {
      final newTitle = generateConversationTitle(
        text,
        attachments: boundAttachments,
      );
      await _conversationRepository.updateConversationTitle(
        conversation.id,
        newTitle,
      );
    }

    await _conversationRepository.updateFollowUps(
      conversation.id,
      const <String>[],
    );

    await _conversationRepository.touchConversation(
      conversation.id,
      userCreatedAt,
    );

    yield LlmTurnUpdate(
      persistedMessages: List<ChatMessage>.unmodifiable(history),
    );

    yield* _runAssistantLoop(
      conversation: conversation,
      endpoint: endpoint,
      modelId: modelId,
      history: history,
      toolsEnabled: toolsEnabled,
      cancelToken: cancelToken,
    );
  }

  @override
  Stream<LlmTurnUpdate> regenerateLastAssistantMessage({
    required Conversation conversation,
    required EndpointConfig endpoint,
    required String modelId,
    required bool toolsEnabled,
    CancellationToken? cancelToken,
  }) async* {
    final existingMessages = await _messageRepository.listMessages(
      conversation.id,
    );
    final lastUserIndex = existingMessages.lastIndexWhere(
      (m) => m.role == MessageRole.user,
    );

    if (lastUserIndex == -1) {
      yield LlmTurnUpdate(
        isDone: true,
        errorMessage: 'No user message found to regenerate.',
        persistedMessages: List<ChatMessage>.unmodifiable(existingMessages),
      );
      return;
    }

    final history = existingMessages.sublist(0, lastUserIndex + 1);
    if (lastUserIndex + 1 < existingMessages.length) {
      await _messageRepository.deleteMessagesFrom(
        conversation.id,
        existingMessages[lastUserIndex + 1].createdAt,
      );
    }

    await _conversationRepository.updateFollowUps(
      conversation.id,
      const <String>[],
    );

    yield LlmTurnUpdate(
      persistedMessages: List<ChatMessage>.unmodifiable(history),
    );

    yield* _runAssistantLoop(
      conversation: conversation,
      endpoint: endpoint,
      modelId: modelId,
      history: history,
      toolsEnabled: toolsEnabled,
      cancelToken: cancelToken,
    );
  }

  Stream<LlmTurnUpdate> _runAssistantLoop({
    required Conversation conversation,
    required EndpointConfig endpoint,
    required String modelId,
    required List<ChatMessage> history,
    required bool toolsEnabled,
    required CancellationToken? cancelToken,
  }) async* {
    final settings = await _settingsRepository.loadSettings();
    final systemPrompt = await _resolveEffectiveSystemPrompt(
      conversation,
      settings,
    );

    String? noticeMessage;
    var activeTools = const <ToolDefinition>[];
    if (toolsEnabled) {
      if (endpoint.supportsTools == false) {
        noticeMessage =
            'Tools were disabled because this endpoint does not support function calling.';
      } else {
        activeTools = _toolRegistry.definitions;
      }
    }

    final allToolStatuses = <ToolCallStatus>[];
    var toolsFallbackRetried = false;

    for (var round = 0; round <= maxToolRounds; round++) {
      if (cancelToken?.isCancelled ?? false) {
        yield* _persistAndEmitCancelled(
          conversation: conversation,
          endpoint: endpoint,
          modelId: modelId,
          history: history,
          thinkingText: '',
          thinkingDurationMs: 0,
          contentText: '',
          activeToolCalls: allToolStatuses,
          telemetry: TokenTelemetry.zero,
          noticeMessage: noticeMessage,
        );
        return;
      }

      // On the final round (`round == maxToolRounds`), omit tools so the model
      // produces a final textual answer instead of continuing tool calls.
      final roundTools = round < maxToolRounds
          ? activeTools
          : const <ToolDefinition>[];

      final thinkingParser = ThinkingStreamParser(nowMs: _monotonicNowMs);
      final speedTracker = TokenSpeedTracker(nowMs: _monotonicNowMs);
      final toolAccumulator = ToolCallDeltaAccumulator();
      final thinkingBuffer = StringBuffer();
      final contentBuffer = StringBuffer();

      var retryRoundWithoutTools = false;

      try {
        final stream = _llmClient.streamChatCompletion(
          endpoint: endpoint,
          modelId: modelId,
          messages: List<ChatMessage>.unmodifiable(history),
          systemPrompt: systemPrompt,
          tools: roundTools,
          includeUsage: endpoint.supportsStreamOptions != false,
          cancelToken: cancelToken,
        );

        await for (final event in stream) {
          switch (event) {
            case ThinkingDeltaEvent(:final delta):
              final parsed = thinkingParser.addStructuredThinking(delta);
              for (final item in parsed) {
                if (item is ThinkingDeltaEvent) {
                  thinkingBuffer.write(item.delta);
                  speedTracker.recordText(item.delta);
                }
              }
            case ContentDeltaEvent(:final delta):
              final parsed = thinkingParser.addContent(delta);
              for (final item in parsed) {
                if (item is ThinkingDeltaEvent) {
                  thinkingBuffer.write(item.delta);
                  speedTracker.recordText(item.delta);
                } else if (item is ContentDeltaEvent) {
                  contentBuffer.write(item.delta);
                  speedTracker.recordText(item.delta);
                }
              }
            case ToolCallDeltaEvent():
              thinkingParser.markThinkingComplete();
              toolAccumulator.addDelta(event);
              if (event.name != null && event.name!.isNotEmpty) {
                speedTracker.recordText(event.name!);
              }
              if (event.argumentsDelta != null &&
                  event.argumentsDelta!.isNotEmpty) {
                speedTracker.recordText(event.argumentsDelta!);
              }
            case UsageEvent(:final promptTokens, :final completionTokens):
              speedTracker.recordUsage(
                promptTokens: promptTokens,
                completionTokens: completionTokens,
              );
            case FinishEvent():
              _appendFlushedEvents(
                thinkingParser.flush(),
                thinkingBuffer: thinkingBuffer,
                contentBuffer: contentBuffer,
                speedTracker: speedTracker,
              );
          }

          yield LlmTurnUpdate(
            thinkingText: thinkingBuffer.toString(),
            thinkingDurationMs: thinkingParser.thinkingDurationMs,
            isThinking: thinkingParser.isThinking,
            contentText: contentBuffer.toString(),
            activeToolCalls: List<ToolCallStatus>.unmodifiable(allToolStatuses),
            telemetry: speedTracker.snapshot(),
            noticeMessage: noticeMessage,
            isDone: false,
            persistedMessages: List<ChatMessage>.unmodifiable(history),
          );
        }
      } on LlmException catch (error) {
        if (error.isUnsupportedTools &&
            roundTools.isNotEmpty &&
            !toolsFallbackRetried) {
          toolsFallbackRetried = true;
          activeTools = const <ToolDefinition>[];
          noticeMessage =
              'This model or endpoint rejected tool calling; retrying without tools.';
          await _persistToolsUnsupported(endpoint.id);
          yield LlmTurnUpdate(
            activeToolCalls: List<ToolCallStatus>.unmodifiable(allToolStatuses),
            noticeMessage: noticeMessage,
            isDone: false,
            persistedMessages: List<ChatMessage>.unmodifiable(history),
          );
          retryRoundWithoutTools = true;
        } else if (error.isCancelled || (cancelToken?.isCancelled ?? false)) {
          _appendFlushedEvents(
            thinkingParser.flush(),
            thinkingBuffer: thinkingBuffer,
            contentBuffer: contentBuffer,
            speedTracker: speedTracker,
          );
          final telemetry = speedTracker.finalize();
          yield* _persistAndEmitCancelled(
            conversation: conversation,
            endpoint: endpoint,
            modelId: modelId,
            history: history,
            thinkingText: thinkingBuffer.toString(),
            thinkingDurationMs: thinkingParser.thinkingDurationMs,
            contentText: contentBuffer.toString(),
            activeToolCalls: allToolStatuses,
            telemetry: telemetry,
            noticeMessage: noticeMessage,
          );
          return;
        } else {
          _appendFlushedEvents(
            thinkingParser.flush(),
            thinkingBuffer: thinkingBuffer,
            contentBuffer: contentBuffer,
            speedTracker: speedTracker,
          );
          final telemetry = speedTracker.finalize();
          yield* _persistAndEmitError(
            conversation: conversation,
            endpoint: endpoint,
            modelId: modelId,
            history: history,
            thinkingText: thinkingBuffer.toString(),
            thinkingDurationMs: thinkingParser.thinkingDurationMs,
            contentText: contentBuffer.toString(),
            activeToolCalls: allToolStatuses,
            telemetry: telemetry,
            noticeMessage: noticeMessage,
            errorMessage: error.message,
          );
          return;
        }
      } catch (error) {
        _appendFlushedEvents(
          thinkingParser.flush(),
          thinkingBuffer: thinkingBuffer,
          contentBuffer: contentBuffer,
          speedTracker: speedTracker,
        );
        final telemetry = speedTracker.finalize();
        if (cancelToken?.isCancelled ?? false) {
          yield* _persistAndEmitCancelled(
            conversation: conversation,
            endpoint: endpoint,
            modelId: modelId,
            history: history,
            thinkingText: thinkingBuffer.toString(),
            thinkingDurationMs: thinkingParser.thinkingDurationMs,
            contentText: contentBuffer.toString(),
            activeToolCalls: allToolStatuses,
            telemetry: telemetry,
            noticeMessage: noticeMessage,
          );
          return;
        }
        yield* _persistAndEmitError(
          conversation: conversation,
          endpoint: endpoint,
          modelId: modelId,
          history: history,
          thinkingText: thinkingBuffer.toString(),
          thinkingDurationMs: thinkingParser.thinkingDurationMs,
          contentText: contentBuffer.toString(),
          activeToolCalls: allToolStatuses,
          telemetry: telemetry,
          noticeMessage: noticeMessage,
          errorMessage: 'Unexpected error: $error',
        );
        return;
      }

      if (retryRoundWithoutTools) {
        // Re-run the same round index with tools disabled.
        round--;
        continue;
      }

      // Flush any trailing buffered text if the stream ended without FinishEvent.
      _appendFlushedEvents(
        thinkingParser.flush(),
        thinkingBuffer: thinkingBuffer,
        contentBuffer: contentBuffer,
        speedTracker: speedTracker,
      );

      final telemetry = speedTracker.finalize();
      final thinkingText = thinkingBuffer.toString();
      final contentText = contentBuffer.toString();
      final thinkingDurationMs = thinkingParser.thinkingDurationMs;

      if (cancelToken?.isCancelled ?? false) {
        yield* _persistAndEmitCancelled(
          conversation: conversation,
          endpoint: endpoint,
          modelId: modelId,
          history: history,
          thinkingText: thinkingText,
          thinkingDurationMs: thinkingDurationMs,
          contentText: contentText,
          activeToolCalls: allToolStatuses,
          telemetry: telemetry,
          noticeMessage: noticeMessage,
        );
        return;
      }

      final toolCalls = toolAccumulator.buildRecords();
      if (toolCalls.isNotEmpty && round < maxToolRounds) {
        // Persist assistant tool-call message.
        final assistantCreatedAt = _nextTimestamp(history);
        final assistantToolMessage = ChatMessage(
          id: _uuid.v4(),
          conversationId: conversation.id,
          role: MessageRole.assistant,
          content: contentText,
          thinkingContent: thinkingText.isEmpty ? null : thinkingText,
          thinkingDurationMs: thinkingText.isEmpty ? null : thinkingDurationMs,
          toolCalls: toolCalls,
          endpointId: endpoint.id,
          modelId: modelId,
          completionTokens: telemetry.completionTokens > 0
              ? telemetry.completionTokens
              : null,
          promptTokens: telemetry.promptTokens,
          generationDurationMs: telemetry.durationMs > 0
              ? telemetry.durationMs
              : null,
          tokensPerSecond: telemetry.tokensPerSecond > 0
              ? telemetry.tokensPerSecond
              : null,
          tokensEstimated: telemetry.isEstimated,
          status: MessageStatus.complete,
          createdAt: assistantCreatedAt,
        );
        await _messageRepository.saveMessage(assistantToolMessage);
        history.add(assistantToolMessage);

        final roundStatusStartIndex = allToolStatuses.length;
        for (final call in toolCalls) {
          allToolStatuses.add(
            ToolCallStatus(
              id: call.id,
              name: call.name,
              argumentsJson: call.argumentsJson,
              isRunning: true,
            ),
          );
        }

        yield LlmTurnUpdate(
          thinkingText: thinkingText,
          thinkingDurationMs: thinkingDurationMs,
          isThinking: false,
          contentText: contentText,
          activeToolCalls: List<ToolCallStatus>.unmodifiable(allToolStatuses),
          telemetry: telemetry,
          noticeMessage: noticeMessage,
          isDone: false,
          persistedMessages: List<ChatMessage>.unmodifiable(history),
        );

        // Execute all requested tool calls in parallel.
        final results = await Future.wait<ToolExecutionResult>(
          toolCalls.map((call) => _safeExecuteTool(call, settings)),
        );

        for (var i = 0; i < results.length; i++) {
          final result = results[i];
          final statusIdx = roundStatusStartIndex + i;
          allToolStatuses[statusIdx] = allToolStatuses[statusIdx].copyWith(
            isRunning: false,
            summary: result.displaySummary,
            outputText: result.outputText,
            sources: result.sources,
            isError: result.isError,
          );

          final toolCreatedAt = _nextTimestamp(history);
          final toolMessage = ChatMessage(
            id: _uuid.v4(),
            conversationId: conversation.id,
            role: MessageRole.tool,
            content: result.outputText,
            toolCallId: result.toolCallId,
            toolName: result.toolName,
            status: MessageStatus.complete,
            createdAt: toolCreatedAt,
          );
          await _messageRepository.saveMessage(toolMessage);
          history.add(toolMessage);
        }

        await _conversationRepository.touchConversation(
          conversation.id,
          history.last.createdAt,
        );

        if (cancelToken?.isCancelled ?? false) {
          yield* _persistAndEmitCancelled(
            conversation: conversation,
            endpoint: endpoint,
            modelId: modelId,
            history: history,
            thinkingText: '',
            thinkingDurationMs: 0,
            contentText: '',
            activeToolCalls: allToolStatuses,
            telemetry: telemetry,
            noticeMessage: noticeMessage,
          );
          return;
        }

        yield LlmTurnUpdate(
          thinkingText: thinkingText,
          thinkingDurationMs: thinkingDurationMs,
          isThinking: false,
          contentText: contentText,
          activeToolCalls: List<ToolCallStatus>.unmodifiable(allToolStatuses),
          telemetry: telemetry,
          noticeMessage: noticeMessage,
          isDone: false,
          persistedMessages: List<ChatMessage>.unmodifiable(history),
        );

        continue;
      }

      // Final assistant response for this turn.
      final finalCreatedAt = _nextTimestamp(history);
      final finalAssistantMessage = ChatMessage(
        id: _uuid.v4(),
        conversationId: conversation.id,
        role: MessageRole.assistant,
        content: contentText,
        thinkingContent: thinkingText.isEmpty ? null : thinkingText,
        thinkingDurationMs: thinkingText.isEmpty ? null : thinkingDurationMs,
        endpointId: endpoint.id,
        modelId: modelId,
        completionTokens: telemetry.completionTokens,
        promptTokens: telemetry.promptTokens,
        generationDurationMs: telemetry.durationMs,
        tokensPerSecond: telemetry.tokensPerSecond,
        tokensEstimated: telemetry.isEstimated,
        status: MessageStatus.complete,
        createdAt: finalCreatedAt,
      );

      await _messageRepository.saveMessage(finalAssistantMessage);
      history.add(finalAssistantMessage);
      await _conversationRepository.touchConversation(
        conversation.id,
        finalCreatedAt,
      );

      yield LlmTurnUpdate(
        thinkingText: thinkingText,
        thinkingDurationMs: thinkingDurationMs,
        isThinking: false,
        contentText: contentText,
        activeToolCalls: List<ToolCallStatus>.unmodifiable(allToolStatuses),
        telemetry: telemetry,
        noticeMessage: noticeMessage,
        isDone: true,
        persistedMessages: List<ChatMessage>.unmodifiable(history),
      );
      return;
    }
  }

  Stream<LlmTurnUpdate> _persistAndEmitCancelled({
    required Conversation conversation,
    required EndpointConfig endpoint,
    required String modelId,
    required List<ChatMessage> history,
    required String thinkingText,
    required int thinkingDurationMs,
    required String contentText,
    required List<ToolCallStatus> activeToolCalls,
    required TokenTelemetry telemetry,
    required String? noticeMessage,
  }) async* {
    final createdAt = _nextTimestamp(history);
    final cancelledMessage = ChatMessage(
      id: _uuid.v4(),
      conversationId: conversation.id,
      role: MessageRole.assistant,
      content: contentText,
      thinkingContent: thinkingText.isEmpty ? null : thinkingText,
      thinkingDurationMs: thinkingText.isEmpty ? null : thinkingDurationMs,
      endpointId: endpoint.id,
      modelId: modelId,
      completionTokens: telemetry.completionTokens > 0
          ? telemetry.completionTokens
          : null,
      promptTokens: telemetry.promptTokens,
      generationDurationMs: telemetry.durationMs > 0
          ? telemetry.durationMs
          : null,
      tokensPerSecond: telemetry.tokensPerSecond > 0
          ? telemetry.tokensPerSecond
          : null,
      tokensEstimated: telemetry.isEstimated,
      status: MessageStatus.cancelled,
      createdAt: createdAt,
    );

    await _messageRepository.saveMessage(cancelledMessage);
    history.add(cancelledMessage);
    await _conversationRepository.touchConversation(conversation.id, createdAt);

    yield LlmTurnUpdate(
      thinkingText: thinkingText,
      thinkingDurationMs: thinkingDurationMs,
      isThinking: false,
      contentText: contentText,
      activeToolCalls: List<ToolCallStatus>.unmodifiable(activeToolCalls),
      telemetry: telemetry,
      noticeMessage: noticeMessage,
      isDone: true,
      persistedMessages: List<ChatMessage>.unmodifiable(history),
    );
  }

  Stream<LlmTurnUpdate> _persistAndEmitError({
    required Conversation conversation,
    required EndpointConfig endpoint,
    required String modelId,
    required List<ChatMessage> history,
    required String thinkingText,
    required int thinkingDurationMs,
    required String contentText,
    required List<ToolCallStatus> activeToolCalls,
    required TokenTelemetry telemetry,
    required String? noticeMessage,
    required String errorMessage,
  }) async* {
    final createdAt = _nextTimestamp(history);
    final errorMsg = ChatMessage(
      id: _uuid.v4(),
      conversationId: conversation.id,
      role: MessageRole.assistant,
      content: contentText,
      thinkingContent: thinkingText.isEmpty ? null : thinkingText,
      thinkingDurationMs: thinkingText.isEmpty ? null : thinkingDurationMs,
      endpointId: endpoint.id,
      modelId: modelId,
      completionTokens: telemetry.completionTokens > 0
          ? telemetry.completionTokens
          : null,
      promptTokens: telemetry.promptTokens,
      generationDurationMs: telemetry.durationMs > 0
          ? telemetry.durationMs
          : null,
      tokensPerSecond: telemetry.tokensPerSecond > 0
          ? telemetry.tokensPerSecond
          : null,
      tokensEstimated: telemetry.isEstimated,
      status: MessageStatus.error,
      errorMessage: errorMessage,
      createdAt: createdAt,
    );

    await _messageRepository.saveMessage(errorMsg);
    history.add(errorMsg);
    await _conversationRepository.touchConversation(conversation.id, createdAt);

    yield LlmTurnUpdate(
      thinkingText: thinkingText,
      thinkingDurationMs: thinkingDurationMs,
      isThinking: false,
      contentText: contentText,
      activeToolCalls: List<ToolCallStatus>.unmodifiable(activeToolCalls),
      telemetry: telemetry,
      noticeMessage: noticeMessage,
      isDone: true,
      errorMessage: errorMessage,
      persistedMessages: List<ChatMessage>.unmodifiable(history),
    );
  }

  Future<ToolExecutionResult> _safeExecuteTool(
    ToolCallRecord call,
    AppSettings settings,
  ) async {
    try {
      return await _toolRegistry.executeToolCall(call, settings: settings);
    } catch (error) {
      return ToolExecutionResult(
        toolCallId: call.id,
        toolName: call.name,
        outputText: 'Tool "${call.name}" failed: $error',
        displaySummary: 'Failed: ${call.name}',
        isError: true,
      );
    }
  }

  Future<void> _persistToolsUnsupported(String endpointId) async {
    try {
      await _endpointRepository.updateEndpointCapabilities(
        endpointId,
        supportsTools: false,
      );
    } catch (_) {
      // Best-effort capability persistence.
    }
  }

  DateTime _nextTimestamp(List<ChatMessage> history) {
    final now = _now().toUtc();
    if (history.isEmpty) return now;
    final last = history.last.createdAt.toUtc();
    if (!now.isAfter(last)) {
      return last.add(const Duration(milliseconds: 1));
    }
    return now;
  }

  static void _appendFlushedEvents(
    List<LlmStreamEvent> flushed, {
    required StringBuffer thinkingBuffer,
    required StringBuffer contentBuffer,
    required TokenSpeedTracker speedTracker,
  }) {
    for (final item in flushed) {
      if (item is ThinkingDeltaEvent) {
        thinkingBuffer.write(item.delta);
        speedTracker.recordText(item.delta);
      } else if (item is ContentDeltaEvent) {
        contentBuffer.write(item.delta);
        speedTracker.recordText(item.delta);
      }
    }
  }

  Future<String?> _resolveEffectiveSystemPrompt(
    Conversation conversation,
    AppSettings settings,
  ) async {
    final basePrompt = _resolveSystemPrompt(conversation, settings);
    final memoryRepository = _memoryRepository;
    if (!settings.memoryEnabled || memoryRepository == null) {
      return basePrompt;
    }

    String memory;
    try {
      memory = (await memoryRepository.readMemory()).trim();
    } catch (_) {
      return basePrompt;
    }

    if (memory.isEmpty) {
      return basePrompt;
    }

    final memoryBlock =
        'The following notes contain remembered facts about the user from past '
        'conversations. Use them naturally when relevant without unnecessarily '
        'announcing or referencing that you have memory.\n'
        '<user_memory>\n'
        '$memory\n'
        '</user_memory>';

    if (basePrompt == null || basePrompt.isEmpty) {
      return memoryBlock;
    }
    return '$basePrompt\n\n$memoryBlock';
  }

  static String? _resolveSystemPrompt(
    Conversation conversation,
    AppSettings settings,
  ) {
    final convoPrompt = conversation.systemPrompt?.trim();
    if (convoPrompt != null && convoPrompt.isNotEmpty) {
      return convoPrompt;
    }
    final defaultPrompt = settings.defaultSystemPrompt.trim();
    if (defaultPrompt.isNotEmpty) {
      return defaultPrompt;
    }
    return null;
  }

  static bool _shouldAutoTitle(String currentTitle) {
    final normalized = currentTitle.trim().toLowerCase();
    return normalized.isEmpty ||
        normalized == 'new chat' ||
        normalized == 'new conversation' ||
        normalized == 'untitled';
  }
}
