import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../settings/endpoint_editor_screen.dart';
import '../settings/memory_editor_screen.dart';
import '../settings/settings_screen.dart';
import 'widgets/chat_composer.dart';
import 'widgets/chat_drawer.dart';
import 'widgets/follow_up_suggestions.dart';
import 'widgets/message_bubble.dart';
import 'widgets/model_switcher_sheet.dart';

/// Main chat workspace for Chinwag.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key});

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      final position = _scrollController.position;
      if (position.maxScrollExtent - position.pixels < 180) {
        _scrollController.animateTo(
          position.maxScrollExtent,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
    );
  }

  Future<void> _openMemoryEditor() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const MemoryEditorScreen()),
    );
  }

  Future<void> _openEndpointEditor({EndpointConfig? endpoint}) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => EndpointEditorScreen(endpoint: endpoint),
      ),
    );
  }

  Future<void> _openModelSwitcher(
    EndpointsState endpointsState,
    ActiveChatState chatState,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ModelSwitcherSheet(
        endpointsState: endpointsState,
        selectedEndpointId: chatState.selectedEndpointId,
        selectedModelId: chatState.selectedModelId,
        onSelect: (endpointId, modelId) {
          ref
              .read(activeChatProvider.notifier)
              .selectModel(endpointId, modelId);
        },
        onManageEndpoints: _openSettings,
        onEditEndpoint: (endpoint) => _openEndpointEditor(endpoint: endpoint),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chinwag;
    final endpointsAsync = ref.watch(endpointsStateProvider);
    final chatAsync = ref.watch(activeChatProvider);

    ref.listen<AsyncValue<ActiveChatState>>(activeChatProvider, (prev, next) {
      final prevState = prev?.valueOrNull;
      final prevLen = prevState?.messages.length ?? 0;
      final prevFollowUpLen = prevState?.followUpSuggestions.length ?? 0;
      final nextState = next.valueOrNull;
      if (nextState == null) return;
      if (nextState.messages.length > prevLen ||
          nextState.isStreaming ||
          nextState.followUpSuggestions.length > prevFollowUpLen) {
        _scrollToBottom();
      }
    });

    final endpointsState = endpointsAsync.valueOrNull ?? const EndpointsState();
    final chatState = chatAsync.valueOrNull ?? const ActiveChatState();

    final activeEndpoint = endpointsState.endpointById(
      chatState.selectedEndpointId,
    );
    final activeModelEntry = endpointsState.findModel(
      chatState.selectedEndpointId,
      chatState.selectedModelId,
    );

    final modelDisplayLabel =
        activeModelEntry?.displayName ??
        chatState.selectedModelId ??
        (endpointsState.endpoints.isEmpty ? 'No endpoint' : 'Select model');
    final endpointSubtitle = activeEndpoint?.name;

    final renderedItems = _buildRenderItems(
      chatState: chatState,
      endpointsState: endpointsState,
    );
    final showFollowUps =
        !chatState.isStreaming &&
        renderedItems.isNotEmpty &&
        renderedItems.last.role == MessageRole.assistant &&
        (chatState.followUpSuggestions.isNotEmpty ||
            chatState.isGeneratingFollowUps);

    return Scaffold(
      drawer: ChatDrawer(
        onNewChat: () => ref.read(activeChatProvider.notifier).startNewChat(),
        onOpenConversation: (id) =>
            ref.read(activeChatProvider.notifier).openConversation(id),
        onOpenSettings: _openSettings,
      ),
      appBar: AppBar(
        leading: Builder(
          builder: (scaffoldContext) => IconButton(
            key: const Key('drawer_menu_button'),
            icon: const Icon(Icons.menu_rounded, size: 21),
            tooltip: 'Open chats',
            onPressed: () => Scaffold.of(scaffoldContext).openDrawer(),
          ),
        ),
        title: _ModelSwitcherPill(
          modelLabel: modelDisplayLabel,
          endpointLabel: endpointSubtitle,
          onTap: () => _openModelSwitcher(endpointsState, chatState),
        ),
        actions: <Widget>[
          IconButton(
            key: const Key('new_chat_button'),
            icon: const Icon(Icons.add_rounded, size: 22),
            tooltip: 'New chat',
            onPressed: () =>
                ref.read(activeChatProvider.notifier).startNewChat(),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: <Widget>[
          if (chatState.noticeBanner != null)
            _StatusBanner(
              message: chatState.noticeBanner!,
              isError: false,
              onDismiss: () =>
                  ref.read(activeChatProvider.notifier).dismissNotice(),
            ),
          if (chatState.errorBanner != null)
            _StatusBanner(
              message: chatState.errorBanner!,
              isError: true,
              onDismiss: () =>
                  ref.read(activeChatProvider.notifier).dismissError(),
            ),
          Expanded(
            child: renderedItems.isEmpty
                ? _EmptyChatCanvas(
                    endpointsState: endpointsState,
                    activeEndpoint: activeEndpoint,
                    activeModelLabel: chatState.selectedModelId != null
                        ? modelDisplayLabel
                        : null,
                    onAddEndpoint: () => _openEndpointEditor(),
                    onEditEndpoint: (ep) => _openEndpointEditor(endpoint: ep),
                  )
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(18, 20, 18, 12),
                    itemCount: renderedItems.length + (showFollowUps ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (showFollowUps && index == renderedItems.length) {
                        return FollowUpSuggestions(
                          suggestions: chatState.followUpSuggestions,
                          isLoading: chatState.isGeneratingFollowUps,
                          onSelect: (question) => ref
                              .read(activeChatProvider.notifier)
                              .sendFollowUp(question),
                        );
                      }
                      final item = renderedItems[index];
                      final isLastAssistant =
                          !chatState.isStreaming &&
                          index == renderedItems.length - 1 &&
                          item.role == MessageRole.assistant &&
                          item.showFooter;
                      return MessageBubble(
                        role: item.role,
                        content: item.content,
                        thinkingContent: item.thinkingContent,
                        thinkingDurationMs: item.thinkingDurationMs,
                        isThinking: item.isThinking,
                        toolCalls: item.toolCalls,
                        attachments: item.attachments,
                        modelLabel: item.modelLabel,
                        tokensPerSecond: item.tokensPerSecond,
                        tokensEstimated: item.tokensEstimated,
                        isStreaming: item.isStreaming,
                        showFooter: item.showFooter,
                        compactSpacing: item.compactSpacing,
                        status: item.status,
                        errorMessage: item.errorMessage,
                        onRegenerate: isLastAssistant
                            ? () => ref
                                  .read(activeChatProvider.notifier)
                                  .regenerateLastResponse()
                            : null,
                      );
                    },
                  ),
          ),
          if (chatState.memoryNotice != null)
            _MemoryNoticePill(
              label: chatState.memoryNotice!,
              onOpenMemory: _openMemoryEditor,
              onDismiss: () =>
                  ref.read(activeChatProvider.notifier).dismissMemoryNotice(),
            ),
          Divider(height: 1, color: colors.hairline),
          ChatComposer(
            pendingAttachments: chatState.pendingAttachments,
            isProcessingAttachment: chatState.isProcessingAttachment,
            isStreaming: chatState.isStreaming,
            toolsEnabled: chatState.toolsEnabled,
            onSend: (text) =>
                ref.read(activeChatProvider.notifier).sendMessage(text),
            onStop: () => ref.read(activeChatProvider.notifier).stopStreaming(),
            onToggleTools: () =>
                ref.read(activeChatProvider.notifier).toggleToolsEnabled(),
            onAttachImage: (path, {fileName}) => ref
                .read(activeChatProvider.notifier)
                .attachImage(path, fileName: fileName),
            onAttachVideo: (path, {fileName}) => ref
                .read(activeChatProvider.notifier)
                .attachVideo(path, fileName: fileName),
            onAttachPdf: (path, {fileName}) => ref
                .read(activeChatProvider.notifier)
                .attachPdf(path, fileName: fileName),
            onRemoveAttachment: (id) => ref
                .read(activeChatProvider.notifier)
                .removePendingAttachment(id),
            onToggleRawVideo: (id) => ref
                .read(activeChatProvider.notifier)
                .togglePendingVideoRawMode(id),
          ),
        ],
      ),
    );
  }

  List<_RenderedMessage> _buildRenderItems({
    required ActiveChatState chatState,
    required EndpointsState endpointsState,
  }) {
    final messages = chatState.messages;
    final hasLiveUpdate = chatState.isStreaming && chatState.liveUpdate != null;
    final live = hasLiveUpdate ? chatState.liveUpdate! : null;

    final toolResultByCallId = <String, ChatMessage>{};
    for (final msg in messages) {
      if (msg.role == MessageRole.tool && msg.toolCallId != null) {
        toolResultByCallId[msg.toolCallId!] = msg;
      }
    }

    final liveToolStatusById = <String, ToolCallStatus>{};
    if (live != null) {
      for (final status in live.activeToolCalls) {
        liveToolStatusById[status.id] = status;
      }
    }

    final persistedToolCallIds = <String>{};
    ChatMessage? lastTurnAssistant;
    final items = <_RenderedMessage>[];
    for (var i = 0; i < messages.length; i++) {
      final msg = messages[i];
      if (msg.role == MessageRole.user) {
        lastTurnAssistant = null;
      }
      if (msg.role == MessageRole.system || msg.role == MessageRole.tool) {
        continue;
      }

      // Skip in-progress placeholder if live streaming bubble represents it.
      if (hasLiveUpdate &&
          i == messages.length - 1 &&
          msg.role == MessageRole.assistant &&
          msg.status == MessageStatus.streaming) {
        continue;
      }

      if (msg.role == MessageRole.assistant) {
        lastTurnAssistant = msg;
      }

      final toolStatuses = msg.toolCalls.map((call) {
        persistedToolCallIds.add(call.id);
        final liveStatus = liveToolStatusById[call.id];
        final resultMsg = toolResultByCallId[call.id];
        final output = resultMsg?.content ?? liveStatus?.outputText;
        final sources = (liveStatus != null && liveStatus.sources.isNotEmpty)
            ? liveStatus.sources
            : _extractSourcesFromToolOutput(output);
        final isCallRunning =
            resultMsg == null && (liveStatus?.isRunning ?? false);
        final isError = liveStatus?.isError ?? false;
        return ToolCallStatus(
          id: call.id,
          name: call.name,
          argumentsJson: call.argumentsJson,
          isRunning: isCallRunning,
          summary: (isCallRunning || isError) ? liveStatus?.summary : null,
          outputText: output,
          sources: sources,
          isError: isError,
        );
      }).toList();

      final isIntermediateAssistant =
          msg.role == MessageRole.assistant &&
          _isIntermediateAssistantMessage(
            messages: messages,
            index: i,
            hasLiveUpdate: hasLiveUpdate,
          );

      final modelEntry = endpointsState.findModel(msg.endpointId, msg.modelId);
      final modelLabel = modelEntry?.displayName ?? msg.modelId;

      items.add(
        _RenderedMessage(
          role: msg.role,
          content: msg.content,
          thinkingContent: msg.thinkingContent,
          thinkingDurationMs: msg.thinkingDurationMs,
          isThinking: false,
          toolCalls: toolStatuses,
          attachments: msg.attachments,
          modelLabel: isIntermediateAssistant ? null : modelLabel,
          tokensPerSecond: isIntermediateAssistant ? null : msg.tokensPerSecond,
          tokensEstimated: msg.tokensEstimated,
          isStreaming: false,
          showFooter: !isIntermediateAssistant,
          compactSpacing: isIntermediateAssistant,
          status: msg.status,
          errorMessage: msg.errorMessage,
        ),
      );
    }

    if (live != null) {
      final unpersistedLiveTools = live.activeToolCalls
          .where((t) => !persistedToolCallIds.contains(t.id))
          .toList();
      final anyToolRunning = live.activeToolCalls.any((t) => t.isRunning);
      final isWaitingOnPersistedTools =
          anyToolRunning && unpersistedLiveTools.isEmpty && !live.isThinking;

      if (!isWaitingOnPersistedTools) {
        final lastMsg = messages.isNotEmpty ? messages.last : null;
        final isStalePostToolSnapshot =
            lastMsg != null &&
            lastMsg.role == MessageRole.tool &&
            !live.isThinking &&
            unpersistedLiveTools.isEmpty &&
            lastTurnAssistant != null &&
            live.contentText == lastTurnAssistant.content &&
            (live.thinkingText.isEmpty ? null : live.thinkingText) ==
                lastTurnAssistant.thinkingContent &&
            live.telemetry.tokensPerSecond ==
                (lastTurnAssistant.tokensPerSecond ?? 0);

        if (isStalePostToolSnapshot) {
          items.add(
            const _RenderedMessage(
              role: MessageRole.assistant,
              content: '',
              isThinking: false,
              toolCalls: <ToolCallStatus>[],
              attachments: <ChatAttachment>[],
              tokensEstimated: false,
              isStreaming: true,
              showFooter: false,
              compactSpacing: false,
              status: MessageStatus.streaming,
            ),
          );
        } else {
          final liveModelEntry = endpointsState.findModel(
            chatState.selectedEndpointId,
            chatState.selectedModelId,
          );
          final hasLiveGeneration =
              live.isThinking ||
              live.thinkingText.trim().isNotEmpty ||
              live.contentText.trim().isNotEmpty;
          final showLiveFooter =
              hasLiveGeneration && (!anyToolRunning || live.isThinking);
          items.add(
            _RenderedMessage(
              role: MessageRole.assistant,
              content: live.contentText,
              thinkingContent: live.thinkingText,
              thinkingDurationMs: live.thinkingDurationMs,
              isThinking: live.isThinking,
              toolCalls: unpersistedLiveTools,
              attachments: const <ChatAttachment>[],
              modelLabel: showLiveFooter
                  ? (liveModelEntry?.displayName ?? chatState.selectedModelId)
                  : null,
              tokensPerSecond:
                  showLiveFooter && live.telemetry.tokensPerSecond > 0
                  ? live.telemetry.tokensPerSecond
                  : null,
              tokensEstimated: live.telemetry.isEstimated,
              isStreaming: true,
              showFooter: showLiveFooter,
              compactSpacing: false,
              status: MessageStatus.streaming,
            ),
          );
        }
      }
    }

    return items;
  }

  bool _isIntermediateAssistantMessage({
    required List<ChatMessage> messages,
    required int index,
    required bool hasLiveUpdate,
  }) {
    final msg = messages[index];
    if (msg.role != MessageRole.assistant) return false;

    var sawUserAfter = false;
    for (var j = index + 1; j < messages.length; j++) {
      final next = messages[j];
      if (next.role == MessageRole.user) {
        sawUserAfter = true;
        break;
      }
      if (next.role == MessageRole.tool || next.role == MessageRole.assistant) {
        return true;
      }
    }

    if (hasLiveUpdate && !sawUserAfter) {
      return true;
    }

    if (msg.toolCalls.isNotEmpty &&
        msg.content.trim().isEmpty &&
        msg.status == MessageStatus.complete) {
      return true;
    }

    return false;
  }

  List<ToolSource> _extractSourcesFromToolOutput(String? output) {
    if (output == null || output.trim().isEmpty) {
      return const <ToolSource>[];
    }

    try {
      final decoded = jsonDecode(output);
      if (decoded is Map<String, dynamic>) {
        final rawSources = decoded['sources'] ?? decoded['results'];
        if (rawSources is List) {
          return rawSources
              .whereType<Map<String, dynamic>>()
              .map(ToolSource.fromJson)
              .where((s) => s.url.isNotEmpty)
              .toList();
        }
      }
    } catch (_) {
      // Fallback to extracting plain URLs below.
    }

    final urlPattern = RegExp(r'https?://[^\s\)\]>"]+');
    final matches = urlPattern.allMatches(output);
    final seen = <String>{};
    final sources = <ToolSource>[];
    for (final match in matches) {
      final url = match.group(0);
      if (url != null && seen.add(url)) {
        final host = Uri.tryParse(url)?.host ?? url;
        sources.add(ToolSource(title: host, url: url));
      }
    }
    return sources;
  }
}

class _RenderedMessage {
  const _RenderedMessage({
    required this.role,
    required this.content,
    this.thinkingContent,
    this.thinkingDurationMs,
    required this.isThinking,
    required this.toolCalls,
    required this.attachments,
    this.modelLabel,
    this.tokensPerSecond,
    required this.tokensEstimated,
    required this.isStreaming,
    required this.showFooter,
    required this.compactSpacing,
    required this.status,
    this.errorMessage,
  });

  final MessageRole role;
  final String content;
  final String? thinkingContent;
  final int? thinkingDurationMs;
  final bool isThinking;
  final List<ToolCallStatus> toolCalls;
  final List<ChatAttachment> attachments;
  final String? modelLabel;
  final double? tokensPerSecond;
  final bool tokensEstimated;
  final bool isStreaming;
  final bool showFooter;
  final bool compactSpacing;
  final MessageStatus status;
  final String? errorMessage;
}

class _ModelSwitcherPill extends StatelessWidget {
  const _ModelSwitcherPill({
    required this.modelLabel,
    required this.endpointLabel,
    required this.onTap,
  });

  final String modelLabel;
  final String? endpointLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.chinwag;
    return Material(
      color: colors.surface,
      shape: StadiumBorder(
        side: BorderSide(color: colors.hairline, width: 0.75),
      ),
      child: InkWell(
        key: const Key('model_switcher_pill'),
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 185),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      modelLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        height: 1.15,
                        color: colors.ink,
                      ),
                    ),
                    if (endpointLabel != null &&
                        endpointLabel!.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 1),
                      Text(
                        endpointLabel!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          height: 1.1,
                          color: colors.inkMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 16,
                color: colors.inkMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyChatCanvas extends StatelessWidget {
  const _EmptyChatCanvas({
    required this.endpointsState,
    required this.activeEndpoint,
    required this.activeModelLabel,
    required this.onAddEndpoint,
    required this.onEditEndpoint,
  });

  final EndpointsState endpointsState;
  final EndpointConfig? activeEndpoint;
  final String? activeModelLabel;
  final VoidCallback onAddEndpoint;
  final ValueChanged<EndpointConfig> onEditEndpoint;

  @override
  Widget build(BuildContext context) {
    final colors = context.chinwag;
    final hasEndpoints = endpointsState.endpoints.isNotEmpty;
    final hasModel = activeModelLabel != null && activeModelLabel!.isNotEmpty;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              'Chinwag',
              style: TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.w400,
                letterSpacing: -0.8,
                color: colors.ink,
              ),
            ),
            if (!hasEndpoints) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                'Connect an OpenAI-compatible endpoint to begin.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5, color: colors.inkSecondary),
              ),
              const SizedBox(height: 18),
              OutlinedButton.icon(
                key: const Key('empty_add_endpoint_button'),
                onPressed: onAddEndpoint,
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('Add an endpoint'),
              ),
            ] else if (!hasModel && activeEndpoint != null) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                'Add or fetch models for ${activeEndpoint!.name}.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5, color: colors.inkSecondary),
              ),
              const SizedBox(height: 18),
              OutlinedButton.icon(
                onPressed: () => onEditEndpoint(activeEndpoint!),
                icon: const Icon(Icons.tune_rounded, size: 16),
                label: const Text('Configure models'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MemoryNoticePill extends StatelessWidget {
  const _MemoryNoticePill({
    required this.label,
    required this.onOpenMemory,
    required this.onDismiss,
  });

  final String label;
  final VoidCallback onOpenMemory;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = context.chinwag;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Material(
          color: colors.surfaceSubtle,
          shape: StadiumBorder(
            side: BorderSide(color: colors.hairline, width: 0.75),
          ),
          clipBehavior: Clip.antiAlias,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              InkWell(
                key: const Key('memory_updated_pill'),
                onTap: onOpenMemory,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(11, 5, 6, 5),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        Icons.bookmark_outline_rounded,
                        size: 13.5,
                        color: colors.inkSecondary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: colors.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              InkWell(
                key: const Key('dismiss_memory_notice_button'),
                onTap: onDismiss,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 5, 9, 5),
                  child: Icon(
                    Icons.close_rounded,
                    size: 13.5,
                    color: colors.inkMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    required this.message,
    required this.isError,
    required this.onDismiss,
  });

  final String message;
  final bool isError;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = context.chinwag;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: colors.surfaceSubtle,
        border: Border(
          bottom: BorderSide(
            color: isError ? colors.danger : colors.hairline,
            width: 0.75,
          ),
        ),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            isError ? Icons.error_outline_rounded : Icons.info_outline_rounded,
            size: 16,
            color: isError ? colors.danger : colors.inkSecondary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 12.5,
                color: isError ? colors.danger : colors.inkSecondary,
              ),
            ),
          ),
          IconButton(
            icon: Icon(Icons.close_rounded, size: 16, color: colors.inkMuted),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
            onPressed: onDismiss,
          ),
        ],
      ),
    );
  }
}
