import 'dart:async';

import 'package:chinwag/app/app.dart';
import 'package:chinwag/app/providers.dart';
import 'package:chinwag/core/interfaces/interfaces.dart';
import 'package:chinwag/core/models/models.dart';
import 'package:chinwag/features/chat/widgets/message_bubble.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

// ---------------------------------------------------------------------------
// In-memory fakes for all core interfaces
// ---------------------------------------------------------------------------

class FakeEndpointRepository implements EndpointRepository {
  FakeEndpointRepository({
    List<EndpointConfig>? initialEndpoints,
    List<ModelEntry>? initialModels,
  }) {
    if (initialEndpoints != null) {
      for (final ep in initialEndpoints) {
        _endpoints[ep.id] = ep;
      }
    }
    if (initialModels != null) {
      for (final m in initialModels) {
        _models[m.id] = m;
      }
    }
  }

  final Map<String, EndpointConfig> _endpoints = <String, EndpointConfig>{};
  final Map<String, ModelEntry> _models = <String, ModelEntry>{};

  @override
  Future<List<EndpointConfig>> listEndpoints() async {
    final list = _endpoints.values.toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return list;
  }

  @override
  Future<EndpointConfig?> getEndpoint(String id) async => _endpoints[id];

  @override
  Future<EndpointConfig?> getDefaultEndpoint() async {
    for (final ep in _endpoints.values) {
      if (ep.isDefault) return ep;
    }
    return _endpoints.values.isNotEmpty ? _endpoints.values.first : null;
  }

  @override
  Future<void> saveEndpoint(EndpointConfig endpoint) async {
    if (endpoint.isDefault) {
      for (final key in _endpoints.keys.toList()) {
        _endpoints[key] = _endpoints[key]!.copyWith(isDefault: false);
      }
    }
    _endpoints[endpoint.id] = endpoint;
  }

  @override
  Future<void> setDefaultEndpoint(String id) async {
    for (final key in _endpoints.keys.toList()) {
      _endpoints[key] = _endpoints[key]!.copyWith(isDefault: key == id);
    }
  }

  @override
  Future<void> updateEndpointCapabilities(
    String id, {
    bool? supportsStreamOptions,
    bool? supportsTools,
  }) async {
    final existing = _endpoints[id];
    if (existing == null) return;
    _endpoints[id] = existing.copyWith(
      supportsStreamOptions: supportsStreamOptions,
      supportsTools: supportsTools,
    );
  }

  @override
  Future<void> deleteEndpoint(String id) async {
    _endpoints.remove(id);
    _models.removeWhere((_, m) => m.endpointId == id);
  }

  @override
  Future<List<ModelEntry>> listModels(String endpointId) async {
    return _models.values.where((m) => m.endpointId == endpointId).toList();
  }

  @override
  Future<Map<String, List<ModelEntry>>> listAllModelsGrouped() async {
    final grouped = <String, List<ModelEntry>>{};
    for (final ep in _endpoints.values) {
      grouped[ep.id] = <ModelEntry>[];
    }
    for (final model in _models.values) {
      grouped.putIfAbsent(model.endpointId, () => <ModelEntry>[]).add(model);
    }
    return grouped;
  }

  @override
  Future<void> addModel(ModelEntry model) async {
    final duplicate = _models.values.any(
      (m) => m.endpointId == model.endpointId && m.modelId == model.modelId,
    );
    if (!duplicate) {
      _models[model.id] = model;
    }
  }

  @override
  Future<void> replaceFetchedModels(
    String endpointId,
    List<ModelEntry> fetchedModels,
  ) async {
    _models.removeWhere((_, m) => m.endpointId == endpointId && !m.isManual);
    final manualIds = _models.values
        .where((m) => m.endpointId == endpointId && m.isManual)
        .map((m) => m.modelId)
        .toSet();
    for (final model in fetchedModels) {
      if (!manualIds.contains(model.modelId)) {
        _models[model.id] = model;
      }
    }
  }

  @override
  Future<void> deleteModel(String id) async {
    _models.remove(id);
  }
}

class FakeConversationRepository implements ConversationRepository {
  FakeConversationRepository([List<Conversation>? initial]) {
    if (initial != null) {
      for (final c in initial) {
        _conversations[c.id] = c;
      }
    }
  }

  final Map<String, Conversation> _conversations = <String, Conversation>{};

  @override
  Future<List<Conversation>> listConversations({String? searchQuery}) async {
    final query = searchQuery?.trim().toLowerCase() ?? '';
    final list = _conversations.values.where((c) {
      if (query.isEmpty) return true;
      return c.title.toLowerCase().contains(query);
    }).toList()..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  @override
  Future<Conversation?> getConversation(String id) async => _conversations[id];

  @override
  Future<void> saveConversation(Conversation conversation) async {
    _conversations[conversation.id] = conversation;
  }

  @override
  Future<void> updateConversationModel(
    String id, {
    required String? endpointId,
    required String? modelId,
  }) async {
    final c = _conversations[id];
    if (c == null) return;
    _conversations[id] = c.copyWith(endpointId: endpointId, modelId: modelId);
  }

  @override
  Future<void> updateConversationToolsEnabled(String id, bool enabled) async {
    final c = _conversations[id];
    if (c == null) return;
    _conversations[id] = c.copyWith(toolsEnabled: enabled);
  }

  @override
  Future<void> updateConversationTitle(String id, String title) async {
    final c = _conversations[id];
    if (c == null) return;
    _conversations[id] = c.copyWith(title: title);
  }

  @override
  Future<void> updateFollowUps(
    String conversationId,
    List<String> suggestions,
  ) async {
    final c = _conversations[conversationId];
    if (c == null) return;
    _conversations[conversationId] = c.copyWith(
      followUpSuggestions: List<String>.unmodifiable(
        suggestions.map((s) => s.trim()).where((s) => s.isNotEmpty),
      ),
    );
  }

  @override
  Future<void> touchConversation(String id, DateTime updatedAt) async {
    final c = _conversations[id];
    if (c == null) return;
    _conversations[id] = c.copyWith(updatedAt: updatedAt);
  }

  @override
  Future<void> deleteConversation(String id) async {
    _conversations.remove(id);
  }
}

class FakeMessageRepository implements MessageRepository {
  final Map<String, List<ChatMessage>> _byConv = <String, List<ChatMessage>>{};

  @override
  Future<List<ChatMessage>> listMessages(String conversationId) async {
    return List<ChatMessage>.of(
      _byConv[conversationId] ?? const <ChatMessage>[],
    );
  }

  @override
  Future<void> saveMessage(ChatMessage message) async {
    final list = _byConv.putIfAbsent(
      message.conversationId,
      () => <ChatMessage>[],
    );
    final idx = list.indexWhere((m) => m.id == message.id);
    if (idx >= 0) {
      list[idx] = message;
    } else {
      list.add(message);
    }
  }

  @override
  Future<void> deleteMessage(String id) async {
    for (final list in _byConv.values) {
      list.removeWhere((m) => m.id == id);
    }
  }

  @override
  Future<void> deleteMessagesFrom(
    String conversationId,
    DateTime timestamp,
  ) async {
    final list = _byConv[conversationId];
    if (list == null) return;
    list.removeWhere((m) => !m.createdAt.isBefore(timestamp));
  }

  @override
  Future<List<String>> listAttachmentPathsForConversation(
    String conversationId,
  ) async {
    final list = _byConv[conversationId] ?? const <ChatMessage>[];
    return list
        .expand((m) => m.attachments)
        .expand((a) => a.allLocalPaths)
        .toList();
  }
}

class FakeSettingsRepository implements SettingsRepository {
  FakeSettingsRepository([this._settings = AppSettings.defaults]);

  AppSettings _settings;

  AppSettings get current => _settings;

  @override
  Future<AppSettings> loadSettings() async => _settings;

  @override
  Future<void> saveSettings(AppSettings settings) async {
    _settings = settings;
  }
}

class FakeLlmClient implements LlmClient {
  FakeLlmClient({
    this.remoteModels = const <RemoteModelInfo>[],
    this.fetchError,
  });

  List<RemoteModelInfo> remoteModels;
  Object? fetchError;
  EndpointConfig? lastFetchedEndpoint;

  @override
  Future<List<RemoteModelInfo>> fetchModels(EndpointConfig endpoint) async {
    lastFetchedEndpoint = endpoint;
    if (fetchError != null) {
      throw fetchError!;
    }
    return remoteModels;
  }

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
    return const Stream<LlmStreamEvent>.empty();
  }

  @override
  Future<String> completeChat({
    required EndpointConfig endpoint,
    required String modelId,
    required List<Map<String, dynamic>> messages,
    double? temperature,
    int? maxTokens,
    CancellationToken? cancelToken,
  }) async {
    return '';
  }
}

class FakeMemoryRepository implements MemoryRepository {
  FakeMemoryRepository({
    String initialContent = '',
    this.filePath = '/mock/app_support/memory.md',
  }) : _content = initialContent;

  String _content;
  final String filePath;

  String get current => _content;

  @override
  Future<String> readMemory() async => _content;

  @override
  Future<String> writeMemory(String content, {int? maxChars}) async {
    var normalized = content.trim();
    if (maxChars != null && normalized.length > maxChars) {
      normalized = normalized.substring(0, maxChars).trimRight();
    }
    _content = normalized;
    return _content;
  }

  @override
  Future<void> clearMemory() async {
    _content = '';
  }

  @override
  Future<String> getMemoryFilePath() async => filePath;
}

class FakePostGenerationService implements PostGenerationService {
  FakePostGenerationService({
    this.nextTitle,
    this.nextFollowUps = const <String>[],
    this.nextMemoryResult = const MemoryUpdateResult(
      updated: false,
      memory: '',
    ),
    this.followUpsCompleter,
  });

  String? nextTitle;
  List<String> nextFollowUps;
  MemoryUpdateResult nextMemoryResult;
  Completer<List<String>>? followUpsCompleter;

  int generateTitleCalls = 0;
  int generateFollowUpsCalls = 0;
  int maybeUpdateMemoryCalls = 0;

  @override
  Future<String?> generateTitle({
    required EndpointConfig fallbackEndpoint,
    required String fallbackModelId,
    required String userPrompt,
    required String assistantResponse,
    CancellationToken? cancelToken,
  }) async {
    generateTitleCalls++;
    return nextTitle;
  }

  @override
  Future<List<String>> generateFollowUps({
    required EndpointConfig fallbackEndpoint,
    required String fallbackModelId,
    required List<ChatMessage> recentMessages,
    CancellationToken? cancelToken,
  }) async {
    generateFollowUpsCalls++;
    if (followUpsCompleter != null) {
      return followUpsCompleter!.future;
    }
    return nextFollowUps;
  }

  @override
  Future<MemoryUpdateResult> maybeUpdateMemory({
    required EndpointConfig fallbackEndpoint,
    required String fallbackModelId,
    required String userPrompt,
    required String assistantResponse,
    CancellationToken? cancelToken,
  }) async {
    maybeUpdateMemoryCalls++;
    return nextMemoryResult;
  }
}

class FakeToolRegistry implements ToolRegistry {
  @override
  List<ToolDefinition> get definitions => const <ToolDefinition>[];

  @override
  AgentTool? findTool(String name) => null;

  @override
  Future<ToolExecutionResult> executeToolCall(
    ToolCallRecord call, {
    required AppSettings settings,
  }) async {
    return ToolExecutionResult(
      toolCallId: call.id,
      toolName: call.name,
      outputText: '',
      displaySummary: 'Ran ${call.name}',
    );
  }
}

class FakeMediaProcessor implements MediaProcessor {
  @override
  Future<ChatAttachment> processImage({
    required String sourcePath,
    required String messageId,
    required AppSettings settings,
    String? originalFileName,
  }) async {
    return ChatAttachment(
      id: 'att-img-1',
      messageId: messageId,
      type: AttachmentType.image,
      fileName: originalFileName ?? 'photo.jpg',
      mimeType: 'image/jpeg',
      filePath: sourcePath,
      fileSizeBytes: 120000,
      createdAt: DateTime.utc(2026, 1, 1),
    );
  }

  @override
  Future<ChatAttachment> processPdf({
    required String sourcePath,
    required String messageId,
    String? originalFileName,
  }) async {
    return ChatAttachment(
      id: 'att-pdf-1',
      messageId: messageId,
      type: AttachmentType.pdf,
      fileName: originalFileName ?? 'quarterly_report.pdf',
      mimeType: 'application/pdf',
      filePath: sourcePath,
      fileSizeBytes: 245760,
      pageCount: 12,
      extractedText: 'Quarterly highlights extracted from PDF.',
      createdAt: DateTime.utc(2026, 1, 1),
    );
  }

  @override
  Future<ChatAttachment> processVideo({
    required String sourcePath,
    required String messageId,
    required AppSettings settings,
    String? originalFileName,
    bool? sendRawVideo,
  }) async {
    return ChatAttachment(
      id: 'att-vid-1',
      messageId: messageId,
      type: AttachmentType.video,
      fileName: originalFileName ?? 'demo_clip.mp4',
      mimeType: 'video/mp4',
      filePath: sourcePath,
      fileSizeBytes: 3145728,
      durationMs: 14000,
      framePaths: const <String>['/tmp/frame_1.jpg', '/tmp/frame_2.jpg'],
      sendRawVideo: sendRawVideo ?? settings.videoSendRawDefault,
      createdAt: DateTime.utc(2026, 1, 1),
    );
  }
}

class FakeMediaPicker implements MediaPickerAdapter {
  PickedMediaFile? nextImage;
  PickedMediaFile? nextVideo;
  PickedMediaFile? nextPdf;

  @override
  Future<PickedMediaFile?> pickImageFromGallery() async => nextImage;

  @override
  Future<PickedMediaFile?> pickImageFromCamera() async => nextImage;

  @override
  Future<PickedMediaFile?> pickVideo() async => nextVideo;

  @override
  Future<PickedMediaFile?> pickPdf() async => nextPdf;
}

class FakeChatOrchestrator implements ChatOrchestrator {
  StreamController<LlmTurnUpdate>? activeController;
  bool? lastToolsEnabled;
  String? lastModelId;
  String? lastEndpointId;
  String? lastText;
  List<ChatAttachment> lastAttachments = const <ChatAttachment>[];

  @override
  Stream<LlmTurnUpdate> sendUserMessage({
    required Conversation conversation,
    required EndpointConfig endpoint,
    required String modelId,
    required String text,
    List<ChatAttachment> attachments = const <ChatAttachment>[],
    required bool toolsEnabled,
    CancellationToken? cancelToken,
  }) {
    lastToolsEnabled = toolsEnabled;
    lastModelId = modelId;
    lastEndpointId = endpoint.id;
    lastText = text;
    lastAttachments = attachments;
    activeController = StreamController<LlmTurnUpdate>();
    return activeController!.stream;
  }

  @override
  Stream<LlmTurnUpdate> regenerateLastAssistantMessage({
    required Conversation conversation,
    required EndpointConfig endpoint,
    required String modelId,
    required bool toolsEnabled,
    CancellationToken? cancelToken,
  }) {
    activeController = StreamController<LlmTurnUpdate>();
    return activeController!.stream;
  }
}

// ---------------------------------------------------------------------------
// Test harness helper
// ---------------------------------------------------------------------------

Widget buildTestApp({
  required FakeEndpointRepository endpointRepo,
  required FakeConversationRepository conversationRepo,
  required FakeMessageRepository messageRepo,
  required FakeSettingsRepository settingsRepo,
  required FakeLlmClient llmClient,
  required FakeChatOrchestrator orchestrator,
  FakeMemoryRepository? memoryRepo,
  FakePostGenerationService? postGenService,
  FakeMediaProcessor? mediaProcessor,
  FakeMediaPicker? mediaPicker,
}) {
  return ProviderScope(
    overrides: <Override>[
      endpointRepositoryProvider.overrideWithValue(endpointRepo),
      conversationRepositoryProvider.overrideWithValue(conversationRepo),
      messageRepositoryProvider.overrideWithValue(messageRepo),
      settingsRepositoryProvider.overrideWithValue(settingsRepo),
      memoryRepositoryProvider.overrideWithValue(
        memoryRepo ?? FakeMemoryRepository(),
      ),
      llmClientProvider.overrideWithValue(llmClient),
      postGenerationServiceProvider.overrideWithValue(
        postGenService ?? FakePostGenerationService(),
      ),
      toolRegistryProvider.overrideWithValue(FakeToolRegistry()),
      mediaProcessorProvider.overrideWithValue(
        mediaProcessor ?? FakeMediaProcessor(),
      ),
      chatOrchestratorProvider.overrideWithValue(orchestrator),
      mediaPickerProvider.overrideWithValue(mediaPicker ?? FakeMediaPicker()),
    ],
    child: const ChinwagApp(),
  );
}

void main() {
  final t0 = DateTime.utc(2026, 3, 1, 12, 0);

  testWidgets('empty state shows Chinwag wordmark and endpoint onboarding', (
    tester,
  ) async {
    final endpointRepo = FakeEndpointRepository();
    final convRepo = FakeConversationRepository();
    final msgRepo = FakeMessageRepository();
    final settingsRepo = FakeSettingsRepository();
    final llmClient = FakeLlmClient();
    final orchestrator = FakeChatOrchestrator();

    await tester.pumpWidget(
      buildTestApp(
        endpointRepo: endpointRepo,
        conversationRepo: convRepo,
        messageRepo: msgRepo,
        settingsRepo: settingsRepo,
        llmClient: llmClient,
        orchestrator: orchestrator,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Chinwag'), findsOneWidget);
    expect(find.text('Add an endpoint'), findsOneWidget);

    await tester.tap(find.byKey(const Key('empty_add_endpoint_button')));
    await tester.pumpAndSettle();

    expect(find.text('Add endpoint'), findsOneWidget);
    expect(find.byKey(const Key('endpoint_url_field')), findsOneWidget);
  });

  testWidgets('model switcher sheet switches endpoint and model inside chat', (
    tester,
  ) async {
    final ep1 = EndpointConfig(
      id: 'ep-1',
      name: 'Local Ollama',
      baseUrl: 'http://192.168.1.10:11434/v1',
      isDefault: true,
      createdAt: t0,
      updatedAt: t0,
    );
    final ep2 = EndpointConfig(
      id: 'ep-2',
      name: 'OpenAI',
      baseUrl: 'https://api.openai.com/v1',
      apiKey: 'sk-test',
      isDefault: false,
      createdAt: t0.add(const Duration(seconds: 1)),
      updatedAt: t0.add(const Duration(seconds: 1)),
    );
    final m1 = ModelEntry(
      id: 'm-1',
      endpointId: 'ep-1',
      modelId: 'deepseek-r1:14b',
      displayName: 'deepseek-r1:14b',
      createdAt: t0,
    );
    final m2 = ModelEntry(
      id: 'm-2',
      endpointId: 'ep-2',
      modelId: 'gpt-4.1-mini',
      displayName: 'GPT-4.1 Mini',
      createdAt: t0,
    );

    await tester.pumpWidget(
      buildTestApp(
        endpointRepo: FakeEndpointRepository(
          initialEndpoints: <EndpointConfig>[ep1, ep2],
          initialModels: <ModelEntry>[m1, m2],
        ),
        conversationRepo: FakeConversationRepository(),
        messageRepo: FakeMessageRepository(),
        settingsRepo: FakeSettingsRepository(),
        llmClient: FakeLlmClient(),
        orchestrator: FakeChatOrchestrator(),
      ),
    );
    await tester.pumpAndSettle();

    // Top pill displays default endpoint's first model.
    expect(find.text('deepseek-r1:14b'), findsOneWidget);
    expect(find.text('Local Ollama'), findsOneWidget);

    // Open in-chat ModelSwitcherSheet and switch to second endpoint's model.
    await tester.tap(find.byKey(const Key('model_switcher_pill')));
    await tester.pumpAndSettle();

    expect(find.text('Switch model'), findsOneWidget);
    expect(find.text('OpenAI'), findsOneWidget);
    expect(find.text('GPT-4.1 Mini'), findsOneWidget);

    await tester.tap(find.text('GPT-4.1 Mini'));
    await tester.pumpAndSettle();

    expect(find.text('GPT-4.1 Mini'), findsOneWidget);
    expect(find.text('OpenAI'), findsOneWidget);
  });

  testWidgets(
    'streaming message renders live ThinkingBlock, ToolCallCard, tok/s badge, and code block',
    (tester) async {
      final ep1 = EndpointConfig(
        id: 'ep-1',
        name: 'Local Ollama',
        baseUrl: 'http://192.168.1.10:11434/v1',
        isDefault: true,
        createdAt: t0,
        updatedAt: t0,
      );
      final m1 = ModelEntry(
        id: 'm-1',
        endpointId: 'ep-1',
        modelId: 'deepseek-r1:14b',
        displayName: 'deepseek-r1:14b',
        createdAt: t0,
      );
      final orchestrator = FakeChatOrchestrator();

      await tester.pumpWidget(
        buildTestApp(
          endpointRepo: FakeEndpointRepository(
            initialEndpoints: <EndpointConfig>[ep1],
            initialModels: <ModelEntry>[m1],
          ),
          conversationRepo: FakeConversationRepository(),
          messageRepo: FakeMessageRepository(),
          settingsRepo: FakeSettingsRepository(),
          llmClient: FakeLlmClient(),
          orchestrator: orchestrator,
        ),
      );
      await tester.pumpAndSettle();

      // Send a prompt.
      await tester.enterText(
        find.byKey(const Key('chat_input_field')),
        'Latest Flutter release?',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('send_or_stop_button')));
      await tester.pump();

      expect(orchestrator.lastText, 'Latest Flutter release?');
      expect(orchestrator.lastModelId, 'deepseek-r1:14b');

      // Emit live streaming snapshot: thinking + tool running + live estimated tok/s.
      orchestrator.activeController!.add(
        const LlmTurnUpdate(
          thinkingText: 'Checking current Flutter stable version.',
          thinkingDurationMs: 2400,
          isThinking: true,
          contentText: '',
          activeToolCalls: <ToolCallStatus>[
            ToolCallStatus(
              id: 'call-1',
              name: 'web_search',
              argumentsJson: '{"query":"Flutter stable release"}',
              isRunning: true,
              summary: 'Searching: Flutter stable release',
            ),
          ],
          telemetry: TokenTelemetry(
            completionTokens: 42,
            durationMs: 1000,
            tokensPerSecond: 42.8,
            isEstimated: true,
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Thinking… 2.4s'), findsOneWidget);
      expect(find.text('Searching: Flutter stable release'), findsOneWidget);
      expect(find.text('~42.8 tok/s'), findsOneWidget);

      // Emit completed tool call with source and final persisted messages.
      final userMsg = ChatMessage(
        id: 'msg-u1',
        conversationId: 'conv-1',
        role: MessageRole.user,
        content: 'Latest Flutter release?',
        createdAt: t0,
      );
      final assistantMsg = ChatMessage(
        id: 'msg-a1',
        conversationId: 'conv-1',
        role: MessageRole.assistant,
        content:
            'Here is a quick snippet:\n\n```dart\nvoid main() => print("hi");\n```',
        thinkingContent: 'Verified release notes carefully.',
        thinkingDurationMs: 2400,
        toolCalls: const <ToolCallRecord>[
          ToolCallRecord(
            id: 'call-1',
            name: 'web_search',
            argumentsJson: '{"query":"Flutter stable release"}',
          ),
        ],
        endpointId: 'ep-1',
        modelId: 'deepseek-r1:14b',
        tokensPerSecond: 42.8,
        tokensEstimated: false,
        status: MessageStatus.complete,
        createdAt: t0.add(const Duration(seconds: 2)),
      );
      final toolMsg = ChatMessage(
        id: 'msg-t1',
        conversationId: 'conv-1',
        role: MessageRole.tool,
        toolCallId: 'call-1',
        toolName: 'web_search',
        content:
            '{"sources":[{"title":"Flutter Docs","url":"https://docs.flutter.dev"}]}',
        createdAt: t0.add(const Duration(seconds: 1)),
      );

      orchestrator.activeController!.add(
        LlmTurnUpdate(
          isDone: true,
          persistedMessages: <ChatMessage>[userMsg, toolMsg, assistantMsg],
        ),
      );
      await orchestrator.activeController!.close();
      await tester.pumpAndSettle();

      // Collapsed thinking label + exact tok/s + language code header.
      expect(find.text('Thought for 2.4s'), findsOneWidget);
      expect(find.text('42.8 tok/s'), findsOneWidget);
      expect(find.text('dart'), findsOneWidget);
      expect(find.text('Copy'), findsOneWidget);

      // Tap ThinkingBlock to expand reasoning text.
      await tester.tap(find.text('Thought for 2.4s'));
      await tester.pumpAndSettle();
      expect(find.text('Verified release notes carefully.'), findsOneWidget);

      // Tap ToolCallCard to expand clickable source link.
      await tester.tap(find.text('Searched: Flutter stable release'));
      await tester.pumpAndSettle();
      expect(find.text('Flutter Docs'), findsOneWidget);
      expect(find.text('docs.flutter.dev'), findsOneWidget);
    },
  );

  testWidgets('composer attaches PDF/video previews and toggles web search', (
    tester,
  ) async {
    final ep1 = EndpointConfig(
      id: 'ep-1',
      name: 'Local Ollama',
      baseUrl: 'http://192.168.1.10:11434/v1',
      isDefault: true,
      createdAt: t0,
      updatedAt: t0,
    );
    final m1 = ModelEntry(
      id: 'm-1',
      endpointId: 'ep-1',
      modelId: 'llava:latest',
      displayName: 'llava:latest',
      createdAt: t0,
    );
    final picker = FakeMediaPicker()
      ..nextPdf = const PickedMediaFile(
        path: '/tmp/quarterly_report.pdf',
        name: 'quarterly_report.pdf',
      )
      ..nextVideo = const PickedMediaFile(
        path: '/tmp/demo_clip.mp4',
        name: 'demo_clip.mp4',
      );
    final orchestrator = FakeChatOrchestrator();

    await tester.pumpWidget(
      buildTestApp(
        endpointRepo: FakeEndpointRepository(
          initialEndpoints: <EndpointConfig>[ep1],
          initialModels: <ModelEntry>[m1],
        ),
        conversationRepo: FakeConversationRepository(),
        messageRepo: FakeMessageRepository(),
        settingsRepo: FakeSettingsRepository(),
        llmClient: FakeLlmClient(),
        orchestrator: orchestrator,
        mediaPicker: picker,
      ),
    );
    await tester.pumpAndSettle();

    // Attach PDF via bottom sheet.
    await tester.tap(find.byKey(const Key('attach_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('PDF Document'));
    await tester.pumpAndSettle();

    expect(find.text('quarterly_report.pdf'), findsOneWidget);
    expect(find.text('PDF · 12p'), findsOneWidget);

    // Attach Video via bottom sheet.
    await tester.tap(find.byKey(const Key('attach_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Video'));
    await tester.pumpAndSettle();

    expect(find.text('0:14'), findsOneWidget);
    expect(find.text('FRAMES'), findsOneWidget);

    // Toggle video mode pill from FRAMES to RAW.
    await tester.tap(find.text('FRAMES'));
    await tester.pumpAndSettle();
    expect(find.text('RAW'), findsOneWidget);

    // Toggle web search OFF and send.
    await tester.tap(find.byKey(const Key('web_search_toggle')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('send_or_stop_button')));
    await tester.pump();

    expect(orchestrator.lastToolsEnabled, isFalse);
    expect(orchestrator.lastAttachments.length, 2);
    expect(orchestrator.lastAttachments.last.sendRawVideo, isTrue);

    await orchestrator.activeController!.close();
  });

  testWidgets('drawer searches local chats and deletes a conversation', (
    tester,
  ) async {
    final convRepo = FakeConversationRepository(<Conversation>[
      Conversation(
        id: 'c-1',
        title: 'Sourdough bread recipe',
        createdAt: t0,
        updatedAt: t0.add(const Duration(minutes: 5)),
      ),
      Conversation(
        id: 'c-2',
        title: 'Rust async traits',
        createdAt: t0,
        updatedAt: t0.add(const Duration(minutes: 2)),
      ),
    ]);

    await tester.pumpWidget(
      buildTestApp(
        endpointRepo: FakeEndpointRepository(),
        conversationRepo: convRepo,
        messageRepo: FakeMessageRepository(),
        settingsRepo: FakeSettingsRepository(),
        llmClient: FakeLlmClient(),
        orchestrator: FakeChatOrchestrator(),
      ),
    );
    await tester.pumpAndSettle();

    // Open drawer.
    await tester.tap(find.byKey(const Key('drawer_menu_button')));
    await tester.pumpAndSettle();

    expect(find.text('Sourdough bread recipe'), findsOneWidget);
    expect(find.text('Rust async traits'), findsOneWidget);

    // Filter with local search box.
    await tester.enterText(
      find.byKey(const Key('drawer_search_field')),
      'Rust',
    );
    await tester.pumpAndSettle();

    expect(find.text('Rust async traits'), findsOneWidget);
    expect(find.text('Sourdough bread recipe'), findsNothing);

    // Delete the filtered conversation via its menu.
    await tester.tap(find.byKey(const Key('chat_menu_c-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(find.text('Rust async traits'), findsNothing);
    expect(find.text('No matching chats'), findsOneWidget);
  });

  testWidgets(
    'settings and endpoint editor support Fetch Models, manual add, save, and settings persistence',
    (tester) async {
      final endpointRepo = FakeEndpointRepository();
      final settingsRepo = FakeSettingsRepository();
      final llmClient = FakeLlmClient(
        remoteModels: const <RemoteModelInfo>[
          RemoteModelInfo(id: 'llama3.2:latest'),
          RemoteModelInfo(id: 'qwen2.5-vl:7b'),
        ],
      );

      await tester.pumpWidget(
        buildTestApp(
          endpointRepo: endpointRepo,
          conversationRepo: FakeConversationRepository(),
          messageRepo: FakeMessageRepository(),
          settingsRepo: settingsRepo,
          llmClient: llmClient,
          orchestrator: FakeChatOrchestrator(),
        ),
      );
      await tester.pumpAndSettle();

      // Open Settings via Drawer.
      await tester.tap(find.byKey(const Key('drawer_menu_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('drawer_settings_button')));
      await tester.pumpAndSettle();

      expect(find.text('Settings'), findsOneWidget);

      // Switch theme to Dark and video mode to Native raw video.
      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();
      expect(settingsRepo.current.themeMode, AppThemeMode.dark);

      await tester.scrollUntilVisible(
        find.text('Native raw video'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Native raw video'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Native raw video'));
      await tester.pumpAndSettle();
      expect(settingsRepo.current.videoSendRawDefault, isTrue);

      // Scroll back up and open Add Endpoint.
      await tester.scrollUntilVisible(
        find.byKey(const Key('settings_add_endpoint_button')),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('settings_add_endpoint_button')));
      await tester.pumpAndSettle();

      // Fill endpoint details.
      await tester.enterText(
        find.byKey(const Key('endpoint_name_field')),
        'Home Ollama',
      );
      await tester.enterText(
        find.byKey(const Key('endpoint_url_field')),
        'http://192.168.1.50:11434/v1',
      );

      // Fetch Models from fake client.
      await tester.scrollUntilVisible(
        find.byKey(const Key('fetch_models_button')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('fetch_models_button')));
      await tester.pumpAndSettle();

      expect(find.text('llama3.2:latest'), findsAtLeastNWidgets(1));
      expect(find.text('qwen2.5-vl:7b'), findsAtLeastNWidgets(1));

      // Also add a manual model.
      await tester.scrollUntilVisible(
        find.byKey(const Key('manual_model_id_field')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(
        find.byKey(const Key('manual_model_id_field')),
        'custom-finetune:8b',
      );
      await tester.tap(find.byKey(const Key('add_manual_model_button')));
      await tester.pumpAndSettle();

      expect(find.text('custom-finetune:8b'), findsOneWidget);

      // Save endpoint and verify it appears in Settings with 3 models and Default badge.
      await tester.tap(find.byKey(const Key('save_endpoint_button')));
      await tester.pumpAndSettle();

      expect(find.text('Home Ollama'), findsOneWidget);
      expect(find.text('Default'), findsOneWidget);
      expect(
        find.text('http://192.168.1.50:11434/v1 · 3 models'),
        findsOneWidget,
      );

      // Re-open endpoint editor and delete endpoint.
      await tester.tap(find.text('Home Ollama'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('delete_endpoint_button')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('delete_endpoint_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(find.text('Home Ollama'), findsNothing);
    },
  );

  testWidgets(
    'renders 3 follow-up suggestions after reply, sends tapped follow-up, updates title, and opens memory from pill',
    (tester) async {
      final ep1 = EndpointConfig(
        id: 'ep-1',
        name: 'Local Ollama',
        baseUrl: 'http://192.168.1.10:11434/v1',
        isDefault: true,
        createdAt: t0,
        updatedAt: t0,
      );
      final m1 = ModelEntry(
        id: 'm-1',
        endpointId: 'ep-1',
        modelId: 'qwen3:14b',
        displayName: 'qwen3:14b',
        createdAt: t0,
      );
      final convRepo = FakeConversationRepository();
      final msgRepo = FakeMessageRepository();
      final memoryRepo = FakeMemoryRepository(
        initialContent: '- Uses Linux daily',
      );
      final followUpsCompleter = Completer<List<String>>();
      final postGen = FakePostGenerationService(
        nextTitle: 'Flutter State Management Guide',
        followUpsCompleter: followUpsCompleter,
        nextMemoryResult: const MemoryUpdateResult(
          updated: true,
          memory: '- Uses Linux daily\n- Prefers Riverpod',
          reason: 'User stated state management preference',
        ),
      );
      final orchestrator = FakeChatOrchestrator();

      await tester.pumpWidget(
        buildTestApp(
          endpointRepo: FakeEndpointRepository(
            initialEndpoints: <EndpointConfig>[ep1],
            initialModels: <ModelEntry>[m1],
          ),
          conversationRepo: convRepo,
          messageRepo: msgRepo,
          settingsRepo: FakeSettingsRepository(),
          memoryRepo: memoryRepo,
          llmClient: FakeLlmClient(),
          postGenService: postGen,
          orchestrator: orchestrator,
        ),
      );
      await tester.pumpAndSettle();

      // Send first prompt.
      await tester.enterText(
        find.byKey(const Key('chat_input_field')),
        'How should I structure Riverpod providers in Flutter?',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('send_or_stop_button')));
      await tester.pump();

      final savedConvs = await convRepo.listConversations();
      expect(savedConvs, hasLength(1));
      final convId = savedConvs.first.id;

      final userMsg = ChatMessage(
        id: 'u-1',
        conversationId: convId,
        role: MessageRole.user,
        content: 'How should I structure Riverpod providers in Flutter?',
        createdAt: t0,
      );
      final assistantMsg = ChatMessage(
        id: 'a-1',
        conversationId: convId,
        role: MessageRole.assistant,
        content: 'Group providers by feature and keep repositories injectable.',
        endpointId: 'ep-1',
        modelId: 'qwen3:14b',
        status: MessageStatus.complete,
        createdAt: t0.add(const Duration(seconds: 2)),
      );

      orchestrator.activeController!.add(
        LlmTurnUpdate(
          isDone: true,
          persistedMessages: <ChatMessage>[userMsg, assistantMsg],
        ),
      );
      await orchestrator.activeController!.close();
      await tester.pump();
      await tester.pump();

      // While follow-ups are generating, quiet loading caption appears.
      expect(find.text('Suggesting follow-ups…'), findsOneWidget);
      // Memory updated pill appears and title was updated on first turn.
      expect(find.text('Memory updated'), findsOneWidget);
      expect(
        (await convRepo.getConversation(convId))!.title,
        'Flutter State Management Guide',
      );

      // Complete follow-up generation with 3 questions.
      followUpsCompleter.complete(const <String>[
        'How do I test AsyncNotifier cleanly?',
        'When should I use autoDispose?',
        'How do I handle provider overrides in main.dart?',
      ]);
      await tester.pumpAndSettle();

      expect(find.text('Suggesting follow-ups…'), findsNothing);
      expect(find.text('How do I test AsyncNotifier cleanly?'), findsOneWidget);
      expect(find.text('When should I use autoDispose?'), findsOneWidget);
      expect(
        find.text('How do I handle provider overrides in main.dart?'),
        findsOneWidget,
      );

      // Persisted on conversation in repository.
      final updatedConv = await convRepo.getConversation(convId);
      expect(updatedConv!.followUpSuggestions, hasLength(3));

      // Tapping Memory updated pill opens MemoryEditorScreen.
      await tester.tap(find.byKey(const Key('memory_updated_pill')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('memory_editor_field')), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Tapping the second follow-up sends it immediately and clears chips.
      postGen.followUpsCompleter = null;
      postGen.nextFollowUps = const <String>[];
      await tester.tap(find.byKey(const Key('follow_up_suggestion_1')));
      await tester.pump();

      expect(orchestrator.lastText, 'When should I use autoDispose?');
      expect(find.byKey(const Key('follow_up_suggestions_list')), findsNothing);
      expect(find.text('Memory updated'), findsNothing);

      await orchestrator.activeController!.close();
    },
  );

  testWidgets(
    'settings allows selecting an aux model and resetting to Same as chat model',
    (tester) async {
      final ep1 = EndpointConfig(
        id: 'ep-1',
        name: 'Local Ollama',
        baseUrl: 'http://192.168.1.10:11434/v1',
        isDefault: true,
        createdAt: t0,
        updatedAt: t0,
      );
      final ep2 = EndpointConfig(
        id: 'ep-2',
        name: 'OpenAI',
        baseUrl: 'https://api.openai.com/v1',
        isDefault: false,
        createdAt: t0.add(const Duration(seconds: 1)),
        updatedAt: t0.add(const Duration(seconds: 1)),
      );
      final m1 = ModelEntry(
        id: 'm-1',
        endpointId: 'ep-1',
        modelId: 'llama3.2:3b',
        displayName: 'llama3.2:3b',
        createdAt: t0,
      );
      final m2 = ModelEntry(
        id: 'm-2',
        endpointId: 'ep-2',
        modelId: 'gpt-4.1-mini',
        displayName: 'GPT-4.1 Mini',
        createdAt: t0,
      );
      final settingsRepo = FakeSettingsRepository();

      await tester.pumpWidget(
        buildTestApp(
          endpointRepo: FakeEndpointRepository(
            initialEndpoints: <EndpointConfig>[ep1, ep2],
            initialModels: <ModelEntry>[m1, m2],
          ),
          conversationRepo: FakeConversationRepository(),
          messageRepo: FakeMessageRepository(),
          settingsRepo: settingsRepo,
          llmClient: FakeLlmClient(),
          orchestrator: FakeChatOrchestrator(),
        ),
      );
      await tester.pumpAndSettle();

      // Open Settings via Drawer.
      await tester.tap(find.byKey(const Key('drawer_menu_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('drawer_settings_button')));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('aux_model_tile')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('Same as chat model'), findsOneWidget);

      // Pick GPT-4.1 Mini as aux model.
      await tester.tap(find.byKey(const Key('aux_model_tile')));
      await tester.pumpAndSettle();

      expect(find.text('Same as chat model (default)'), findsOneWidget);
      await tester.tap(
        find.byKey(const Key('aux_model_option_ep-2_gpt-4.1-mini')),
      );
      await tester.pumpAndSettle();

      expect(settingsRepo.current.auxEndpointId, 'ep-2');
      expect(settingsRepo.current.auxModelId, 'gpt-4.1-mini');
      expect(find.text('gpt-4.1-mini · OpenAI'), findsOneWidget);

      // Reset back to Same as chat model.
      await tester.tap(find.byKey(const Key('aux_model_tile')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('aux_model_same_as_chat')));
      await tester.pumpAndSettle();

      expect(settingsRepo.current.auxEndpointId, isNull);
      expect(settingsRepo.current.auxModelId, isNull);
      expect(settingsRepo.current.hasAuxModel, isFalse);
      expect(find.text('Same as chat model'), findsOneWidget);

      // Toggle follow-up questions switch off.
      await tester.scrollUntilVisible(
        find.byKey(const Key('follow_ups_switch')),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('follow_ups_switch')));
      await tester.pumpAndSettle();
      expect(settingsRepo.current.followUpsEnabled, isFalse);
    },
  );

  testWidgets(
    'memory settings support toggle, character cap update, editing/saving, and clearing memory',
    (tester) async {
      final settingsRepo = FakeSettingsRepository();
      final memoryRepo = FakeMemoryRepository(
        initialContent: '- Prefers dark mode',
        filePath: '/home/user/.local/share/chinwag/memory.md',
      );

      await tester.pumpWidget(
        buildTestApp(
          endpointRepo: FakeEndpointRepository(),
          conversationRepo: FakeConversationRepository(),
          messageRepo: FakeMessageRepository(),
          settingsRepo: settingsRepo,
          memoryRepo: memoryRepo,
          llmClient: FakeLlmClient(),
          orchestrator: FakeChatOrchestrator(),
        ),
      );
      await tester.pumpAndSettle();

      // Open Settings via Drawer.
      await tester.tap(find.byKey(const Key('drawer_menu_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('drawer_settings_button')));
      await tester.pumpAndSettle();

      // Scroll to Memory section and verify toggle.
      await tester.scrollUntilVisible(
        find.byKey(const Key('memory_enabled_switch')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(
        find.byKey(const Key('memory_enabled_switch')),
      );
      await tester.pumpAndSettle();

      // Toggle memory off then back on.
      await tester.tap(find.byKey(const Key('memory_enabled_switch')));
      await tester.pumpAndSettle();
      expect(settingsRepo.current.memoryEnabled, isFalse);

      await tester.tap(find.byKey(const Key('memory_enabled_switch')));
      await tester.pumpAndSettle();
      expect(settingsRepo.current.memoryEnabled, isTrue);

      // Scroll to cap & file tiles.
      await tester.scrollUntilVisible(
        find.byKey(const Key('memory_file_tile')),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.byKey(const Key('memory_cap_tile')));
      await tester.pumpAndSettle();

      // Live character usage and default cap rendered.
      expect(find.text('2,000 chars'), findsOneWidget);
      expect(find.text('19 / 2,000 chars'), findsOneWidget);

      // Update character cap via preset + custom input.
      await tester.tap(find.byKey(const Key('memory_cap_tile')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('memory_cap_preset_4000')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('memory_cap_input')), '500');
      await tester.pump();
      await tester.tap(find.byKey(const Key('memory_cap_save_button')));
      await tester.pumpAndSettle();

      expect(settingsRepo.current.memoryMaxChars, 500);
      expect(find.text('500 chars'), findsOneWidget);
      expect(find.text('19 / 500 chars'), findsOneWidget);

      // Open MemoryEditorScreen.
      await tester.ensureVisible(find.byKey(const Key('memory_file_tile')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('memory_file_tile')));
      await tester.pumpAndSettle();

      expect(find.text('19 / 500 chars'), findsOneWidget);
      expect(
        find.text('/home/user/.local/share/chinwag/memory.md'),
        findsOneWidget,
      );

      // Edit memory and save.
      const updatedText = '- Prefers dark mode\n- Primary language: Dart';
      await tester.enterText(
        find.byKey(const Key('memory_editor_field')),
        updatedText,
      );
      await tester.pump();
      expect(find.text('${updatedText.length} / 500 chars'), findsOneWidget);

      await tester.tap(find.byKey(const Key('memory_save_button')));
      await tester.pumpAndSettle();
      expect(memoryRepo.current, updatedText);

      // Clear memory with confirmation dialog.
      await tester.tap(find.byKey(const Key('memory_clear_button')));
      await tester.pumpAndSettle();
      expect(find.text('Clear memory?'), findsOneWidget);

      await tester.tap(find.byKey(const Key('confirm_clear_memory_button')));
      await tester.pumpAndSettle();

      expect(memoryRepo.current, isEmpty);
      expect(find.text('0 / 500 chars'), findsOneWidget);

      // Navigate back to Settings and confirm live counter reflects 0 chars.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('0 / 500 chars'), findsOneWidget);
    },
  );

  testWidgets(
    'multi-step tool-call turn hides model/tok-s footer on intermediate steps and shows it only on final generation',
    (tester) async {
      final ep1 = EndpointConfig(
        id: 'ep-1',
        name: 'Local Ollama',
        baseUrl: 'http://192.168.1.10:11434/v1',
        isDefault: true,
        createdAt: t0,
        updatedAt: t0,
      );
      final m1 = ModelEntry(
        id: 'm-1',
        endpointId: 'ep-1',
        modelId: 'qwen3:14b',
        displayName: 'Qwen3 14B',
        createdAt: t0,
      );
      final orchestrator = FakeChatOrchestrator();

      await tester.pumpWidget(
        buildTestApp(
          endpointRepo: FakeEndpointRepository(
            initialEndpoints: <EndpointConfig>[ep1],
            initialModels: <ModelEntry>[m1],
          ),
          conversationRepo: FakeConversationRepository(),
          messageRepo: FakeMessageRepository(),
          settingsRepo: FakeSettingsRepository(),
          llmClient: FakeLlmClient(),
          orchestrator: orchestrator,
        ),
      );
      await tester.pumpAndSettle();

      // Top bar pill shows model display name once initially.
      expect(find.text('Qwen3 14B'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('chat_input_field')),
        'Check Chinwag release notes and current time',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('send_or_stop_button')));
      await tester.pump();

      final userMsg = ChatMessage(
        id: 'msg-u1',
        conversationId: 'conv-1',
        role: MessageRole.user,
        content: 'Check Chinwag release notes and current time',
        createdAt: t0,
      );
      final step1Assistant = ChatMessage(
        id: 'msg-a1',
        conversationId: 'conv-1',
        role: MessageRole.assistant,
        content: 'Searching release notes first.',
        toolCalls: const <ToolCallRecord>[
          ToolCallRecord(
            id: 'call-1',
            name: 'web_search',
            argumentsJson: '{"query":"Chinwag release"}',
          ),
        ],
        endpointId: 'ep-1',
        modelId: 'qwen3:14b',
        tokensPerSecond: 14.5,
        tokensEstimated: false,
        status: MessageStatus.complete,
        createdAt: t0.add(const Duration(seconds: 1)),
      );

      // Phase 1 (live): intermediate tool step persisted, tool actively running.
      // Must NOT show premature model name or tok/s footer on the intermediate step.
      orchestrator.activeController!.add(
        LlmTurnUpdate(
          thinkingText: '',
          contentText: 'Searching release notes first.',
          isThinking: false,
          activeToolCalls: const <ToolCallStatus>[
            ToolCallStatus(
              id: 'call-1',
              name: 'web_search',
              argumentsJson: '{"query":"Chinwag release"}',
              isRunning: true,
              summary: 'Searching: Chinwag release',
            ),
          ],
          telemetry: const TokenTelemetry(
            completionTokens: 15,
            durationMs: 1000,
            tokensPerSecond: 14.5,
            isEstimated: true,
          ),
          persistedMessages: <ChatMessage>[userMsg, step1Assistant],
        ),
      );
      await tester.pump();

      expect(find.text('Searching: Chinwag release'), findsOneWidget);
      expect(find.textContaining('14.5 tok/s'), findsNothing);
      // Model name appears ONLY in the AppBar pill (not in a premature footer).
      expect(find.text('Qwen3 14B'), findsOneWidget);

      final tool1Msg = ChatMessage(
        id: 'msg-t1',
        conversationId: 'conv-1',
        role: MessageRole.tool,
        toolCallId: 'call-1',
        toolName: 'web_search',
        content:
            '{"sources":[{"title":"Chinwag Docs","url":"https://chinwag.dev/releases"}]}',
        createdAt: t0.add(const Duration(seconds: 2)),
      );

      // Phase 2 (live): tool finished, final generation streaming tokens.
      orchestrator.activeController!.add(
        LlmTurnUpdate(
          contentText: 'Chinwag is up to date',
          isThinking: false,
          activeToolCalls: const <ToolCallStatus>[
            ToolCallStatus(
              id: 'call-1',
              name: 'web_search',
              argumentsJson: '{"query":"Chinwag release"}',
              isRunning: false,
              summary: 'Searched: Chinwag release',
              outputText:
                  '{"sources":[{"title":"Chinwag Docs","url":"https://chinwag.dev/releases"}]}',
            ),
          ],
          telemetry: const TokenTelemetry(
            completionTokens: 51,
            durationMs: 1000,
            tokensPerSecond: 51.3,
            isEstimated: true,
          ),
          persistedMessages: <ChatMessage>[userMsg, step1Assistant, tool1Msg],
        ),
      );
      await tester.pump();

      // Tool card rendered once (not duplicated), intermediate tok/s still hidden,
      // final live streaming bubble shows live tok/s + model cleanly.
      expect(find.text('Searched: Chinwag release'), findsOneWidget);
      expect(find.textContaining('14.5 tok/s'), findsNothing);
      expect(find.text('~51.3 tok/s'), findsOneWidget);
      expect(find.text('Qwen3 14B'), findsNWidgets(2));

      // Phase 3 (completed): two intermediate tool steps + final assistant answer.
      final step2Assistant = ChatMessage(
        id: 'msg-a2',
        conversationId: 'conv-1',
        role: MessageRole.assistant,
        content: '',
        toolCalls: const <ToolCallRecord>[
          ToolCallRecord(
            id: 'call-2',
            name: 'get_current_time',
            argumentsJson: '{}',
          ),
        ],
        endpointId: 'ep-1',
        modelId: 'qwen3:14b',
        tokensPerSecond: 19.2,
        tokensEstimated: false,
        status: MessageStatus.complete,
        createdAt: t0.add(const Duration(seconds: 3)),
      );
      final tool2Msg = ChatMessage(
        id: 'msg-t2',
        conversationId: 'conv-1',
        role: MessageRole.tool,
        toolCallId: 'call-2',
        toolName: 'get_current_time',
        content: '{"iso":"2026-12-02T14:00:00Z"}',
        createdAt: t0.add(const Duration(seconds: 4)),
      );
      final finalAssistant = ChatMessage(
        id: 'msg-a3',
        conversationId: 'conv-1',
        role: MessageRole.assistant,
        content: 'Chinwag is up to date as of 2026-12-02.',
        endpointId: 'ep-1',
        modelId: 'qwen3:14b',
        tokensPerSecond: 48.6,
        tokensEstimated: false,
        status: MessageStatus.complete,
        createdAt: t0.add(const Duration(seconds: 5)),
      );

      orchestrator.activeController!.add(
        LlmTurnUpdate(
          isDone: true,
          persistedMessages: <ChatMessage>[
            userMsg,
            step1Assistant,
            tool1Msg,
            step2Assistant,
            tool2Msg,
            finalAssistant,
          ],
        ),
      );
      await orchestrator.activeController!.close();
      await tester.pumpAndSettle();

      // Both tool call cards and final answer are rendered.
      expect(find.text('Searched: Chinwag release'), findsOneWidget);
      expect(find.text('Checked time'), findsOneWidget);
      expect(
        find.text('Chinwag is up to date as of 2026-12-02.'),
        findsOneWidget,
      );

      // Intermediate steps' tok/s and duplicate model footers are NOT shown.
      expect(find.textContaining('14.5 tok/s'), findsNothing);
      expect(find.textContaining('19.2 tok/s'), findsNothing);
      expect(find.text('48.6 tok/s'), findsOneWidget);
      expect(find.textContaining('tok/s'), findsOneWidget);

      // Model display name appears ONLY in AppBar pill (1) + final assistant footer (1).
      expect(find.text('Qwen3 14B'), findsNWidgets(2));

      // Copy and Regenerate appear ONLY on the final assistant message.
      expect(find.byIcon(Icons.copy_rounded), findsOneWidget);
      expect(find.byIcon(Icons.refresh_rounded), findsOneWidget);

      // Intermediate assistant bubbles use compact spacing and suppress footer;
      // only the final assistant bubble shows the footer with full spacing.
      final assistantBubbles = tester
          .widgetList<MessageBubble>(find.byType(MessageBubble))
          .where((b) => b.role == MessageRole.assistant)
          .toList();
      expect(assistantBubbles, hasLength(3));
      expect(assistantBubbles[0].showFooter, isFalse);
      expect(assistantBubbles[0].compactSpacing, isTrue);
      expect(assistantBubbles[1].showFooter, isFalse);
      expect(assistantBubbles[1].compactSpacing, isTrue);
      expect(assistantBubbles[2].showFooter, isTrue);
      expect(assistantBubbles[2].compactSpacing, isFalse);
    },
  );

  testWidgets(
    'turn ending in error after a tool call hides intermediate footer and keeps terminal error and regenerate',
    (tester) async {
      final ep1 = EndpointConfig(
        id: 'ep-1',
        name: 'Local Ollama',
        baseUrl: 'http://192.168.1.10:11434/v1',
        isDefault: true,
        createdAt: t0,
        updatedAt: t0,
      );
      final m1 = ModelEntry(
        id: 'm-1',
        endpointId: 'ep-1',
        modelId: 'qwen3:14b',
        displayName: 'Qwen3 14B',
        createdAt: t0,
      );
      final orchestrator = FakeChatOrchestrator();

      await tester.pumpWidget(
        buildTestApp(
          endpointRepo: FakeEndpointRepository(
            initialEndpoints: <EndpointConfig>[ep1],
            initialModels: <ModelEntry>[m1],
          ),
          conversationRepo: FakeConversationRepository(),
          messageRepo: FakeMessageRepository(),
          settingsRepo: FakeSettingsRepository(),
          llmClient: FakeLlmClient(),
          orchestrator: orchestrator,
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('chat_input_field')),
        'Search something',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('send_or_stop_button')));
      await tester.pump();

      final userMsg = ChatMessage(
        id: 'u-err',
        conversationId: 'conv-err',
        role: MessageRole.user,
        content: 'Search something',
        createdAt: t0,
      );
      final intermediateMsg = ChatMessage(
        id: 'a-tool',
        conversationId: 'conv-err',
        role: MessageRole.assistant,
        content: '',
        toolCalls: const <ToolCallRecord>[
          ToolCallRecord(
            id: 'call-err',
            name: 'web_search',
            argumentsJson: '{"query":"something"}',
          ),
        ],
        endpointId: 'ep-1',
        modelId: 'qwen3:14b',
        tokensPerSecond: 11.1,
        status: MessageStatus.complete,
        createdAt: t0.add(const Duration(seconds: 1)),
      );
      final toolMsg = ChatMessage(
        id: 't-err',
        conversationId: 'conv-err',
        role: MessageRole.tool,
        toolCallId: 'call-err',
        toolName: 'web_search',
        content: '{"results":[]}',
        createdAt: t0.add(const Duration(seconds: 2)),
      );
      final errorAssistantMsg = ChatMessage(
        id: 'a-err',
        conversationId: 'conv-err',
        role: MessageRole.assistant,
        content: '',
        endpointId: 'ep-1',
        modelId: 'qwen3:14b',
        status: MessageStatus.error,
        errorMessage: 'Upstream connection reset',
        createdAt: t0.add(const Duration(seconds: 3)),
      );

      orchestrator.activeController!.add(
        LlmTurnUpdate(
          isDone: true,
          persistedMessages: <ChatMessage>[
            userMsg,
            intermediateMsg,
            toolMsg,
            errorAssistantMsg,
          ],
        ),
      );
      await orchestrator.activeController!.close();
      await tester.pumpAndSettle();

      expect(find.text('Searched: something'), findsOneWidget);
      expect(find.text('Upstream connection reset'), findsOneWidget);
      expect(find.textContaining('11.1 tok/s'), findsNothing);
      expect(find.text('Qwen3 14B'), findsNWidgets(2));
      expect(find.byIcon(Icons.refresh_rounded), findsOneWidget);
    },
  );
}
