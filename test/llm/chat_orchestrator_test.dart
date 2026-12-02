import 'dart:async';

import 'package:chinwag/core/interfaces/interfaces.dart';
import 'package:chinwag/core/models/models.dart';
import 'package:chinwag/features/llm/llm.dart';
import 'package:flutter_test/flutter_test.dart';

class _InMemoryEndpointRepo implements EndpointRepository {
  final Map<String, EndpointConfig> endpoints = <String, EndpointConfig>{};

  @override
  Future<void> saveEndpoint(EndpointConfig endpoint) async {
    endpoints[endpoint.id] = endpoint;
  }

  @override
  Future<EndpointConfig?> getEndpoint(String id) async => endpoints[id];

  @override
  Future<void> updateEndpointCapabilities(
    String id, {
    bool? supportsStreamOptions,
    bool? supportsTools,
  }) async {
    final existing = endpoints[id];
    if (existing == null) return;
    endpoints[id] = existing.copyWith(
      supportsStreamOptions:
          supportsStreamOptions ?? existing.supportsStreamOptions,
      supportsTools: supportsTools ?? existing.supportsTools,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _InMemoryConversationRepo implements ConversationRepository {
  final Map<String, Conversation> conversations = <String, Conversation>{};
  final List<({String conversationId, List<String> suggestions})>
  followUpUpdates = <({String conversationId, List<String> suggestions})>[];

  @override
  Future<void> saveConversation(Conversation conversation) async {
    conversations[conversation.id] = conversation;
  }

  @override
  Future<Conversation?> getConversation(String id) async => conversations[id];

  @override
  Future<void> updateConversationTitle(String id, String title) async {
    final existing = conversations[id];
    if (existing != null) {
      conversations[id] = existing.copyWith(title: title);
    }
  }

  @override
  Future<void> updateFollowUps(
    String conversationId,
    List<String> suggestions,
  ) async {
    followUpUpdates.add((
      conversationId: conversationId,
      suggestions: List<String>.of(suggestions),
    ));
    final existing = conversations[conversationId];
    if (existing != null) {
      conversations[conversationId] = existing.copyWith(
        followUpSuggestions: List<String>.unmodifiable(suggestions),
      );
    }
  }

  @override
  Future<void> touchConversation(String id, DateTime updatedAt) async {
    final existing = conversations[id];
    if (existing != null) {
      conversations[id] = existing.copyWith(updatedAt: updatedAt);
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _InMemoryMemoryRepo implements MemoryRepository {
  _InMemoryMemoryRepo([this.content = '']);

  String content;

  @override
  Future<String> readMemory() async => content;

  @override
  Future<String> writeMemory(String newContent, {int? maxChars}) async {
    var trimmed = newContent.trim();
    if (maxChars != null && trimmed.length > maxChars) {
      trimmed = trimmed.substring(0, maxChars).trimRight();
    }
    content = trimmed;
    return content;
  }

  @override
  Future<void> clearMemory() async {
    content = '';
  }

  @override
  Future<String> getMemoryFilePath() async => '/tmp/memory.md';
}

class _InMemoryMessageRepo implements MessageRepository {
  final List<ChatMessage> messages = <ChatMessage>[];

  @override
  Future<List<ChatMessage>> listMessages(String conversationId) async {
    final filtered =
        messages.where((m) => m.conversationId == conversationId).toList()
          ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return filtered;
  }

  @override
  Future<void> saveMessage(ChatMessage message) async {
    final idx = messages.indexWhere((m) => m.id == message.id);
    if (idx >= 0) {
      messages[idx] = message;
    } else {
      messages.add(message);
    }
  }

  @override
  Future<void> deleteMessage(String id) async {
    messages.removeWhere((m) => m.id == id);
  }

  @override
  Future<void> deleteMessagesFrom(
    String conversationId,
    DateTime timestamp,
  ) async {
    final cutoff = timestamp.toUtc().millisecondsSinceEpoch;
    messages.removeWhere(
      (m) =>
          m.conversationId == conversationId &&
          m.createdAt.toUtc().millisecondsSinceEpoch >= cutoff,
    );
  }

  @override
  Future<List<String>> listAttachmentPathsForConversation(
    String conversationId,
  ) async {
    return messages
        .where((m) => m.conversationId == conversationId)
        .expand((m) => m.attachments)
        .expand((a) => a.allLocalPaths)
        .toList();
  }
}

class _InMemorySettingsRepo implements SettingsRepository {
  AppSettings current = AppSettings.defaults;

  @override
  Future<AppSettings> loadSettings() async => current;

  @override
  Future<void> saveSettings(AppSettings settings) async {
    current = settings;
  }
}

class _FakeToolRegistry implements ToolRegistry {
  _FakeToolRegistry({required this.definitions, required this.handler});

  @override
  final List<ToolDefinition> definitions;

  final Future<ToolExecutionResult> Function(
    ToolCallRecord call,
    AppSettings settings,
  )
  handler;

  final List<ToolCallRecord> executedCalls = <ToolCallRecord>[];

  @override
  AgentTool? findTool(String name) => null;

  @override
  Future<ToolExecutionResult> executeToolCall(
    ToolCallRecord call, {
    required AppSettings settings,
  }) {
    executedCalls.add(call);
    return handler(call, settings);
  }
}

typedef _StreamHandler =
    Stream<LlmStreamEvent> Function({
      required EndpointConfig endpoint,
      required String modelId,
      required List<ChatMessage> messages,
      String? systemPrompt,
      required List<ToolDefinition> tools,
      required bool includeUsage,
      CancellationToken? cancelToken,
    });

class _FakeLlmClient implements LlmClient {
  _FakeLlmClient(this._handler);

  final _StreamHandler _handler;
  int callCount = 0;
  final List<List<ToolDefinition>> receivedToolsPerCall =
      <List<ToolDefinition>>[];
  final List<List<ChatMessage>> receivedHistoryPerCall = <List<ChatMessage>>[];
  final List<String?> receivedSystemPrompts = <String?>[];

  @override
  Future<List<RemoteModelInfo>> fetchModels(EndpointConfig endpoint) async =>
      const <RemoteModelInfo>[];

  @override
  Future<String> completeChat({
    required EndpointConfig endpoint,
    required String modelId,
    required List<Map<String, dynamic>> messages,
    double? temperature,
    int? maxTokens,
    CancellationToken? cancelToken,
  }) async => '';

  @override
  Stream<LlmStreamEvent> streamChatCompletion({
    required EndpointConfig endpoint,
    required String modelId,
    required List<ChatMessage> messages,
    String? systemPrompt,
    List<ToolDefinition> tools = const <ToolDefinition>[],
    bool includeUsage = true,
    CancellationToken? cancelToken,
  }) {
    callCount++;
    receivedToolsPerCall.add(tools);
    receivedHistoryPerCall.add(messages);
    receivedSystemPrompts.add(systemPrompt);
    return _handler(
      endpoint: endpoint,
      modelId: modelId,
      messages: messages,
      systemPrompt: systemPrompt,
      tools: tools,
      includeUsage: includeUsage,
      cancelToken: cancelToken,
    );
  }
}

void main() {
  late _InMemoryEndpointRepo endpointRepo;
  late _InMemoryConversationRepo convoRepo;
  late _InMemoryMessageRepo messageRepo;
  late _InMemorySettingsRepo settingsRepo;
  late EndpointConfig endpoint;
  late Conversation conversation;

  setUp(() async {
    final now = DateTime.utc(2026, 2, 1, 10, 0, 0);
    endpointRepo = _InMemoryEndpointRepo();
    convoRepo = _InMemoryConversationRepo();
    messageRepo = _InMemoryMessageRepo();
    settingsRepo = _InMemorySettingsRepo();

    endpoint = EndpointConfig(
      id: 'ep-1',
      name: 'Local Ollama',
      baseUrl: 'http://localhost:11434/v1',
      createdAt: now,
      updatedAt: now,
    );
    conversation = Conversation(
      id: 'c-1',
      title: 'New Chat',
      endpointId: endpoint.id,
      modelId: 'deepseek-r1',
      createdAt: now,
      updatedAt: now,
    );

    await endpointRepo.saveEndpoint(endpoint);
    await convoRepo.saveConversation(conversation);
  });

  group('ChatOrchestratorImpl', () {
    test(
      'persists user + attachments, auto-titles conversation, and saves final assistant telemetry',
      () async {
        var monoMs = 1000;
        final llmClient = _FakeLlmClient(({
          required endpoint,
          required modelId,
          required messages,
          systemPrompt,
          required tools,
          required includeUsage,
          cancelToken,
        }) async* {
          yield const ThinkingDeltaEvent('Planning answer...');
          monoMs += 400;
          yield const ContentDeltaEvent('Here is ');
          monoMs += 600;
          yield const ContentDeltaEvent('the answer.');
          yield const UsageEvent(promptTokens: 30, completionTokens: 50);
          yield const FinishEvent('stop');
        });

        final orchestrator = ChatOrchestratorImpl(
          llmClient: llmClient,
          conversationRepository: convoRepo,
          messageRepository: messageRepo,
          endpointRepository: endpointRepo,
          settingsRepository: settingsRepo,
          toolRegistry: _FakeToolRegistry(
            definitions: const <ToolDefinition>[],
            handler: (_, _) => throw UnimplementedError(),
          ),
          monotonicNowMs: () => monoMs,
        );

        final attachment = ChatAttachment(
          id: 'att-1',
          messageId: 'placeholder',
          type: AttachmentType.image,
          fileName: 'diagram.jpg',
          mimeType: 'image/jpeg',
          filePath: '/tmp/diagram.jpg',
          fileSizeBytes: 2048,
          createdAt: DateTime.utc(2026, 2, 1),
        );

        final updates = await orchestrator
            .sendUserMessage(
              conversation: conversation,
              endpoint: endpoint,
              modelId: 'deepseek-r1',
              text:
                  'Explain how quantum tunneling works in modern flash memory',
              attachments: <ChatAttachment>[attachment],
              toolsEnabled: true,
            )
            .toList();

        expect(updates.last.isDone, isTrue);
        expect(updates.last.thinkingText, 'Planning answer...');
        expect(updates.last.thinkingDurationMs, 400);
        expect(updates.last.contentText, 'Here is the answer.');
        expect(updates.last.telemetry.completionTokens, 50);
        expect(updates.last.telemetry.tokensPerSecond, closeTo(50.0, 0.01));
        expect(updates.last.telemetry.isEstimated, isFalse);

        // Auto-title was applied concisely.
        final updatedConvo = await convoRepo.getConversation(conversation.id);
        expect(updatedConvo!.title, isNot('New Chat'));
        expect(updatedConvo.title.length, lessThanOrEqualTo(48));
        expect(updatedConvo.title, startsWith('Explain how quantum'));

        // Messages persisted with bound attachment & telemetry.
        final persisted = await messageRepo.listMessages(conversation.id);
        expect(persisted, hasLength(2));
        expect(persisted[0].role, MessageRole.user);
        expect(persisted[0].attachments.single.messageId, persisted[0].id);

        final assistant = persisted[1];
        expect(assistant.role, MessageRole.assistant);
        expect(assistant.content, 'Here is the answer.');
        expect(assistant.thinkingContent, 'Planning answer...');
        expect(assistant.thinkingDurationMs, 400);
        expect(assistant.completionTokens, 50);
        expect(assistant.promptTokens, 30);
        expect(assistant.tokensPerSecond, closeTo(50.0, 0.01));
        expect(assistant.tokensEstimated, isFalse);
        expect(assistant.status, MessageStatus.complete);
      },
    );

    test(
      'executes multi-round tool calls in parallel and persists tool messages',
      () async {
        const searchTool = ToolDefinition(
          name: 'web_search',
          description: 'Search the web',
          parametersSchema: <String, Object?>{'type': 'object'},
        );
        const timeTool = ToolDefinition(
          name: 'get_current_time',
          description: 'Get time',
          parametersSchema: <String, Object?>{'type': 'object'},
        );

        final toolRegistry = _FakeToolRegistry(
          definitions: const <ToolDefinition>[searchTool, timeTool],
          handler: (call, settings) async {
            if (call.name == 'web_search') {
              return ToolExecutionResult(
                toolCallId: call.id,
                toolName: call.name,
                outputText: 'Flutter 3.47 released.',
                displaySummary: 'Found 1 result',
                sources: const <ToolSource>[
                  ToolSource(
                    title: 'Flutter Releases',
                    url: 'https://flutter.dev',
                  ),
                ],
              );
            }
            return ToolExecutionResult(
              toolCallId: call.id,
              toolName: call.name,
              outputText: '2026-12-02T10:00:00Z',
              displaySummary: '10:00 UTC',
            );
          },
        );

        var round = 0;
        final llmClient = _FakeLlmClient(({
          required endpoint,
          required modelId,
          required messages,
          systemPrompt,
          required tools,
          required includeUsage,
          cancelToken,
        }) async* {
          round++;
          if (round == 1) {
            yield const ToolCallDeltaEvent(
              index: 0,
              id: 'call_1',
              name: 'web_search',
              argumentsDelta: '{"query":"flutter"}',
            );
            yield const ToolCallDeltaEvent(
              index: 1,
              id: 'call_2',
              name: 'get_current_time',
              argumentsDelta: '{}',
            );
            yield const FinishEvent('tool_calls');
          } else {
            yield const ContentDeltaEvent(
              'Flutter 3.47 is current as of Dec 2.',
            );
            yield const FinishEvent('stop');
          }
        });

        final orchestrator = ChatOrchestratorImpl(
          llmClient: llmClient,
          conversationRepository: convoRepo,
          messageRepository: messageRepo,
          endpointRepository: endpointRepo,
          settingsRepository: settingsRepo,
          toolRegistry: toolRegistry,
        );

        final updates = await orchestrator
            .sendUserMessage(
              conversation: conversation,
              endpoint: endpoint,
              modelId: 'gpt-4o',
              text: 'What is the latest Flutter version today?',
              toolsEnabled: true,
            )
            .toList();

        expect(llmClient.callCount, 2);
        expect(toolRegistry.executedCalls, hasLength(2));

        // Verify UI saw running -> completed tool statuses with sources.
        final hadRunningStatus = updates.any(
          (u) => u.activeToolCalls.any((t) => t.isRunning),
        );
        expect(hadRunningStatus, isTrue);

        final finalUpdate = updates.last;
        expect(finalUpdate.isDone, isTrue);
        expect(finalUpdate.contentText, 'Flutter 3.47 is current as of Dec 2.');
        expect(finalUpdate.activeToolCalls, hasLength(2));
        expect(finalUpdate.activeToolCalls.every((t) => !t.isRunning), isTrue);
        expect(
          finalUpdate.activeToolCalls[0].sources.single.url,
          'https://flutter.dev',
        );

        // Persisted messages: user, assistant(tool_calls), tool1, tool2, final assistant.
        final persisted = await messageRepo.listMessages(conversation.id);
        expect(persisted.map((m) => m.role).toList(), const <MessageRole>[
          MessageRole.user,
          MessageRole.assistant,
          MessageRole.tool,
          MessageRole.tool,
          MessageRole.assistant,
        ]);
        expect(persisted[1].toolCalls, hasLength(2));
        expect(persisted[2].toolCallId, 'call_1');
        expect(persisted[3].toolCallId, 'call_2');
        expect(persisted[4].content, 'Flutter 3.47 is current as of Dec 2.');
      },
    );

    test(
      'caps tool calling at maxToolRounds (5) and omits tools on final round',
      () async {
        const dummyTool = ToolDefinition(
          name: 'loop_tool',
          description: 'Looping tool',
          parametersSchema: <String, Object?>{'type': 'object'},
        );

        final toolRegistry = _FakeToolRegistry(
          definitions: const <ToolDefinition>[dummyTool],
          handler: (call, _) async => ToolExecutionResult(
            toolCallId: call.id,
            toolName: call.name,
            outputText: 'result',
            displaySummary: 'ok',
          ),
        );

        final llmClient = _FakeLlmClient(({
          required endpoint,
          required modelId,
          required messages,
          systemPrompt,
          required tools,
          required includeUsage,
          cancelToken,
        }) async* {
          if (tools.isNotEmpty) {
            yield ToolCallDeltaEvent(
              index: 0,
              id: 'call_${messages.length}',
              name: 'loop_tool',
              argumentsDelta: '{}',
            );
            yield const FinishEvent('tool_calls');
          } else {
            yield const ContentDeltaEvent('Forced final summary.');
            yield const FinishEvent('stop');
          }
        });

        final orchestrator = ChatOrchestratorImpl(
          llmClient: llmClient,
          conversationRepository: convoRepo,
          messageRepository: messageRepo,
          endpointRepository: endpointRepo,
          settingsRepository: settingsRepo,
          toolRegistry: toolRegistry,
        );

        final updates = await orchestrator
            .sendUserMessage(
              conversation: conversation,
              endpoint: endpoint,
              modelId: 'm1',
              text: 'Keep searching',
              toolsEnabled: true,
            )
            .toList();

        // 5 tool rounds + 1 final no-tools round = 6 LLM calls.
        expect(llmClient.callCount, 6);
        expect(toolRegistry.executedCalls, hasLength(5));
        expect(llmClient.receivedToolsPerCall.last, isEmpty);
        expect(updates.last.isDone, isTrue);
        expect(updates.last.contentText, 'Forced final summary.');
      },
    );

    test(
      'falls back automatically without tools when endpoint rejects tools',
      () async {
        const searchTool = ToolDefinition(
          name: 'web_search',
          description: 'Search',
          parametersSchema: <String, Object?>{'type': 'object'},
        );

        final llmClient = _FakeLlmClient(({
          required endpoint,
          required modelId,
          required messages,
          systemPrompt,
          required tools,
          required includeUsage,
          cancelToken,
        }) async* {
          if (tools.isNotEmpty) {
            throw const LlmException(
              'Model does not support tools',
              statusCode: 400,
              isUnsupportedTools: true,
            );
          }
          yield const ContentDeltaEvent('Answered without tools.');
          yield const FinishEvent('stop');
        });

        final orchestrator = ChatOrchestratorImpl(
          llmClient: llmClient,
          conversationRepository: convoRepo,
          messageRepository: messageRepo,
          endpointRepository: endpointRepo,
          settingsRepository: settingsRepo,
          toolRegistry: _FakeToolRegistry(
            definitions: const <ToolDefinition>[searchTool],
            handler: (_, _) => throw UnimplementedError(),
          ),
        );

        final updates = await orchestrator
            .sendUserMessage(
              conversation: conversation,
              endpoint: endpoint,
              modelId: 'plain-model',
              text: 'Hello',
              toolsEnabled: true,
            )
            .toList();

        expect(llmClient.callCount, 2);
        expect(llmClient.receivedToolsPerCall[0], isNotEmpty);
        expect(llmClient.receivedToolsPerCall[1], isEmpty);
        expect(
          (await endpointRepo.getEndpoint(endpoint.id))!.supportsTools,
          isFalse,
        );
        expect(updates.last.isDone, isTrue);
        expect(updates.last.noticeMessage, isNotNull);
        expect(updates.last.contentText, 'Answered without tools.');
      },
    );

    test(
      'persists partial response with MessageStatus.cancelled on cancellation',
      () async {
        final cancelToken = CancellationToken();
        final llmClient = _FakeLlmClient(({
          required endpoint,
          required modelId,
          required messages,
          systemPrompt,
          required tools,
          required includeUsage,
          cancelToken,
        }) async* {
          yield const ThinkingDeltaEvent('Half thought');
          yield const ContentDeltaEvent('Partial answer');
          cancelToken?.cancel();
          throw const LlmException('Request cancelled.', isCancelled: true);
        });

        final orchestrator = ChatOrchestratorImpl(
          llmClient: llmClient,
          conversationRepository: convoRepo,
          messageRepository: messageRepo,
          endpointRepository: endpointRepo,
          settingsRepository: settingsRepo,
          toolRegistry: _FakeToolRegistry(
            definitions: const <ToolDefinition>[],
            handler: (_, _) => throw UnimplementedError(),
          ),
        );

        final updates = await orchestrator
            .sendUserMessage(
              conversation: conversation,
              endpoint: endpoint,
              modelId: 'm1',
              text: 'Tell me a long story',
              toolsEnabled: false,
              cancelToken: cancelToken,
            )
            .toList();

        expect(updates.last.isDone, isTrue);
        expect(updates.last.errorMessage, isNull);

        final persisted = await messageRepo.listMessages(conversation.id);
        expect(persisted, hasLength(2));
        expect(persisted.last.status, MessageStatus.cancelled);
        expect(persisted.last.content, 'Partial answer');
        expect(persisted.last.thinkingContent, 'Half thought');
      },
    );

    test(
      'regenerateLastAssistantMessage trims old assistant turn and streams replacement',
      () async {
        final t0 = DateTime.utc(2026, 2, 1, 10, 0, 0);
        await messageRepo.saveMessage(
          ChatMessage(
            id: 'u1',
            conversationId: conversation.id,
            role: MessageRole.user,
            content: 'Give me a haiku',
            createdAt: t0,
          ),
        );
        await messageRepo.saveMessage(
          ChatMessage(
            id: 'a1',
            conversationId: conversation.id,
            role: MessageRole.assistant,
            content: 'Old haiku',
            createdAt: t0.add(const Duration(seconds: 1)),
          ),
        );

        final llmClient = _FakeLlmClient(({
          required endpoint,
          required modelId,
          required messages,
          systemPrompt,
          required tools,
          required includeUsage,
          cancelToken,
        }) async* {
          yield const ContentDeltaEvent('Fresh autumn river');
          yield const FinishEvent('stop');
        });

        final orchestrator = ChatOrchestratorImpl(
          llmClient: llmClient,
          conversationRepository: convoRepo,
          messageRepository: messageRepo,
          endpointRepository: endpointRepo,
          settingsRepository: settingsRepo,
          toolRegistry: _FakeToolRegistry(
            definitions: const <ToolDefinition>[],
            handler: (_, _) => throw UnimplementedError(),
          ),
        );

        final updates = await orchestrator
            .regenerateLastAssistantMessage(
              conversation: conversation,
              endpoint: endpoint,
              modelId: 'm1',
              toolsEnabled: false,
            )
            .toList();

        expect(updates.last.isDone, isTrue);
        expect(updates.last.contentText, 'Fresh autumn river');

        final persisted = await messageRepo.listMessages(conversation.id);
        expect(persisted, hasLength(2));
        expect(persisted[0].id, 'u1');
        expect(persisted[1].content, 'Fresh autumn river');
        expect(persisted[1].id, isNot('a1'));
      },
    );

    test(
      'injects user memory into system prompt when enabled and skips when disabled',
      () async {
        final memoryRepo = _InMemoryMemoryRepo(
          '- User is a Flutter engineer named Barry\n- Prefers concise answers',
        );
        settingsRepo.current = AppSettings.defaults.copyWith(
          defaultSystemPrompt: 'Be helpful.',
          memoryEnabled: true,
        );

        final llmClient = _FakeLlmClient(({
          required endpoint,
          required modelId,
          required messages,
          systemPrompt,
          required tools,
          required includeUsage,
          cancelToken,
        }) async* {
          yield const ContentDeltaEvent('OK');
          yield const FinishEvent('stop');
        });

        final orchestrator = ChatOrchestratorImpl(
          llmClient: llmClient,
          conversationRepository: convoRepo,
          messageRepository: messageRepo,
          endpointRepository: endpointRepo,
          settingsRepository: settingsRepo,
          toolRegistry: _FakeToolRegistry(
            definitions: const <ToolDefinition>[],
            handler: (_, _) => throw UnimplementedError(),
          ),
          memoryRepository: memoryRepo,
        );

        await orchestrator
            .sendUserMessage(
              conversation: conversation,
              endpoint: endpoint,
              modelId: 'm1',
              text: 'Hello',
              toolsEnabled: false,
            )
            .toList();

        final enabledPrompt = llmClient.receivedSystemPrompts.last;
        expect(enabledPrompt, isNotNull);
        expect(enabledPrompt, startsWith('Be helpful.\n\n'));
        expect(
          enabledPrompt,
          contains(
            '<user_memory>\n'
            '- User is a Flutter engineer named Barry\n'
            '- Prefers concise answers\n'
            '</user_memory>',
          ),
        );

        // Now disable memory and verify it is NOT injected.
        settingsRepo.current = settingsRepo.current.copyWith(
          memoryEnabled: false,
        );
        await orchestrator
            .sendUserMessage(
              conversation: conversation,
              endpoint: endpoint,
              modelId: 'm1',
              text: 'Second turn',
              toolsEnabled: false,
            )
            .toList();

        expect(llmClient.receivedSystemPrompts.last, 'Be helpful.');

        // Re-enable memory with empty default system prompt -> memory block alone.
        settingsRepo.current = settingsRepo.current.copyWith(
          memoryEnabled: true,
          defaultSystemPrompt: '',
        );
        await orchestrator
            .sendUserMessage(
              conversation: conversation,
              endpoint: endpoint,
              modelId: 'm1',
              text: 'Third turn',
              toolsEnabled: false,
            )
            .toList();

        final memoryOnlyPrompt = llmClient.receivedSystemPrompts.last;
        expect(memoryOnlyPrompt, isNotNull);
        expect(memoryOnlyPrompt, contains('<user_memory>'));
        expect(memoryOnlyPrompt, contains('Barry'));
      },
    );

    test(
      'clears stale follow-up suggestions on sendUserMessage and regenerate',
      () async {
        await convoRepo.saveConversation(
          conversation.copyWith(
            followUpSuggestions: const <String>[
              'Old follow-up 1?',
              'Old follow-up 2?',
              'Old follow-up 3?',
            ],
          ),
        );

        final llmClient = _FakeLlmClient(({
          required endpoint,
          required modelId,
          required messages,
          systemPrompt,
          required tools,
          required includeUsage,
          cancelToken,
        }) async* {
          yield const ContentDeltaEvent('Answer');
          yield const FinishEvent('stop');
        });

        final orchestrator = ChatOrchestratorImpl(
          llmClient: llmClient,
          conversationRepository: convoRepo,
          messageRepository: messageRepo,
          endpointRepository: endpointRepo,
          settingsRepository: settingsRepo,
          toolRegistry: _FakeToolRegistry(
            definitions: const <ToolDefinition>[],
            handler: (_, _) => throw UnimplementedError(),
          ),
        );

        await orchestrator
            .sendUserMessage(
              conversation: (await convoRepo.getConversation(conversation.id))!,
              endpoint: endpoint,
              modelId: 'm1',
              text: 'New question',
              toolsEnabled: false,
            )
            .toList();

        expect(
          (await convoRepo.getConversation(
            conversation.id,
          ))!.followUpSuggestions,
          isEmpty,
        );
        expect(convoRepo.followUpUpdates, hasLength(1));
        expect(convoRepo.followUpUpdates.single.suggestions, isEmpty);

        // Repopulate stale follow-ups and regenerate.
        await convoRepo.updateFollowUps(conversation.id, const <String>[
          'Stale follow-up?',
        ]);
        expect(
          (await convoRepo.getConversation(
            conversation.id,
          ))!.followUpSuggestions,
          hasLength(1),
        );

        await orchestrator
            .regenerateLastAssistantMessage(
              conversation: (await convoRepo.getConversation(conversation.id))!,
              endpoint: endpoint,
              modelId: 'm1',
              toolsEnabled: false,
            )
            .toList();

        expect(
          (await convoRepo.getConversation(
            conversation.id,
          ))!.followUpSuggestions,
          isEmpty,
        );
        expect(convoRepo.followUpUpdates.last.suggestions, isEmpty);
      },
    );
  });
}
