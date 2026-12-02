import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

import '../core/interfaces/interfaces.dart';
import '../core/models/models.dart';

const Object _unset = Object();
const Uuid _uuid = Uuid();

// ---------------------------------------------------------------------------
// Core dependency providers (overridden in main.dart & tests)
// ---------------------------------------------------------------------------

final endpointRepositoryProvider = Provider<EndpointRepository>(
  (ref) => throw UnimplementedError('Wired in main.dart'),
);

final conversationRepositoryProvider = Provider<ConversationRepository>(
  (ref) => throw UnimplementedError('Wired in main.dart'),
);

final messageRepositoryProvider = Provider<MessageRepository>(
  (ref) => throw UnimplementedError('Wired in main.dart'),
);

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => throw UnimplementedError('Wired in main.dart'),
);

final memoryRepositoryProvider = Provider<MemoryRepository>(
  (ref) => throw UnimplementedError('Wired in main.dart'),
);

final llmClientProvider = Provider<LlmClient>(
  (ref) => throw UnimplementedError('Wired in main.dart'),
);

final postGenerationServiceProvider = Provider<PostGenerationService>(
  (ref) => throw UnimplementedError('Wired in main.dart'),
);

final toolRegistryProvider = Provider<ToolRegistry>(
  (ref) => throw UnimplementedError('Wired in main.dart'),
);

final mediaProcessorProvider = Provider<MediaProcessor>(
  (ref) => throw UnimplementedError('Wired in main.dart'),
);

final chatOrchestratorProvider = Provider<ChatOrchestrator>(
  (ref) => throw UnimplementedError('Wired in main.dart'),
);

/// Optional local attachment storage for cleaning up files on chat deletion.
final attachmentStorageProvider = Provider<AttachmentStorage?>((ref) => null);

// ---------------------------------------------------------------------------
// Media picker adapter (overridable in widget tests)
// ---------------------------------------------------------------------------

@immutable
class PickedMediaFile {
  const PickedMediaFile({
    required this.path,
    this.name,
  });

  final String path;
  final String? name;
}

abstract interface class MediaPickerAdapter {
  Future<PickedMediaFile?> pickImageFromGallery();
  Future<PickedMediaFile?> pickImageFromCamera();
  Future<PickedMediaFile?> pickVideo();
  Future<PickedMediaFile?> pickPdf();
}

class PlatformMediaPickerAdapter implements MediaPickerAdapter {
  PlatformMediaPickerAdapter({ImagePicker? imagePicker})
      : _imagePicker = imagePicker ?? ImagePicker();

  final ImagePicker _imagePicker;

  @override
  Future<PickedMediaFile?> pickImageFromGallery() async {
    final file = await _imagePicker.pickImage(source: ImageSource.gallery);
    if (file == null) return null;
    return PickedMediaFile(path: file.path, name: file.name);
  }

  @override
  Future<PickedMediaFile?> pickImageFromCamera() async {
    final file = await _imagePicker.pickImage(source: ImageSource.camera);
    if (file == null) return null;
    return PickedMediaFile(path: file.path, name: file.name);
  }

  @override
  Future<PickedMediaFile?> pickVideo() async {
    final file = await _imagePicker.pickVideo(source: ImageSource.gallery);
    if (file == null) return null;
    return PickedMediaFile(path: file.path, name: file.name);
  }

  @override
  Future<PickedMediaFile?> pickPdf() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const <String>['pdf'],
    );
    if (files.isEmpty) return null;
    final first = files.first;
    final path = first.path;
    if (path == null || path.isEmpty) return null;
    return PickedMediaFile(path: path, name: first.name);
  }
}

final mediaPickerProvider = Provider<MediaPickerAdapter>(
  (ref) => PlatformMediaPickerAdapter(),
);

// ---------------------------------------------------------------------------
// App Settings
// ---------------------------------------------------------------------------

class SettingsNotifier extends AsyncNotifier<AppSettings> {
  @override
  Future<AppSettings> build() async {
    final repo = ref.watch(settingsRepositoryProvider);
    return repo.loadSettings();
  }

  Future<void> updateSettings(AppSettings updated) async {
    final repo = ref.read(settingsRepositoryProvider);
    state = AsyncData<AppSettings>(updated);
    await repo.saveSettings(updated);
  }

  Future<void> setThemeMode(AppThemeMode mode) async {
    final current = state.valueOrNull ?? AppSettings.defaults;
    await updateSettings(current.copyWith(themeMode: mode));
  }

  Future<void> setSearxngBaseUrl(String url) async {
    final current = state.valueOrNull ?? AppSettings.defaults;
    await updateSettings(current.copyWith(searxngBaseUrl: url.trim()));
  }

  Future<void> setDefaultToolsEnabled(bool enabled) async {
    final current = state.valueOrNull ?? AppSettings.defaults;
    await updateSettings(current.copyWith(defaultToolsEnabled: enabled));
  }

  Future<void> setVideoSendRawDefault(bool sendRaw) async {
    final current = state.valueOrNull ?? AppSettings.defaults;
    await updateSettings(current.copyWith(videoSendRawDefault: sendRaw));
  }

  Future<void> setDefaultSystemPrompt(String prompt) async {
    final current = state.valueOrNull ?? AppSettings.defaults;
    await updateSettings(current.copyWith(defaultSystemPrompt: prompt));
  }

  Future<void> setAuxModel({
    required String endpointId,
    required String modelId,
  }) async {
    final current = state.valueOrNull ?? AppSettings.defaults;
    await updateSettings(
      current.copyWith(auxEndpointId: endpointId, auxModelId: modelId),
    );
  }

  Future<void> clearAuxModel() async {
    final current = state.valueOrNull ?? AppSettings.defaults;
    await updateSettings(current.copyWith(clearAuxModel: true));
  }

  Future<void> setFollowUpsEnabled(bool enabled) async {
    final current = state.valueOrNull ?? AppSettings.defaults;
    await updateSettings(current.copyWith(followUpsEnabled: enabled));
  }

  Future<void> setMemoryEnabled(bool enabled) async {
    final current = state.valueOrNull ?? AppSettings.defaults;
    await updateSettings(current.copyWith(memoryEnabled: enabled));
  }

  Future<void> setMemoryMaxChars(int maxChars) async {
    final current = state.valueOrNull ?? AppSettings.defaults;
    await updateSettings(
      current.copyWith(
        memoryMaxChars: AppSettings.clampMemoryMaxChars(maxChars),
      ),
    );
  }
}

final settingsProvider =
    AsyncNotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);

// ---------------------------------------------------------------------------
// Local User Memory
// ---------------------------------------------------------------------------

@immutable
class MemoryState {
  const MemoryState({
    this.content = '',
    this.filePath = '',
    this.isLoading = false,
  });

  final String content;
  final String filePath;
  final bool isLoading;

  int get charCount => content.length;

  MemoryState copyWith({
    String? content,
    String? filePath,
    bool? isLoading,
  }) {
    return MemoryState(
      content: content ?? this.content,
      filePath: filePath ?? this.filePath,
      isLoading: isLoading ?? this.isLoading,
    );
  }
}

class MemoryNotifier extends AsyncNotifier<MemoryState> {
  @override
  Future<MemoryState> build() async {
    final repo = ref.watch(memoryRepositoryProvider);
    final results = await Future.wait<String>(<Future<String>>[
      repo.readMemory(),
      repo.getMemoryFilePath(),
    ]);
    return MemoryState(
      content: results[0],
      filePath: results[1],
      isLoading: false,
    );
  }

  Future<void> load() async {
    final current = state.valueOrNull ?? const MemoryState();
    state = AsyncData<MemoryState>(current.copyWith(isLoading: true));
    final repo = ref.read(memoryRepositoryProvider);
    final results = await Future.wait<String>(<Future<String>>[
      repo.readMemory(),
      repo.getMemoryFilePath(),
    ]);
    state = AsyncData<MemoryState>(
      MemoryState(
        content: results[0],
        filePath: results[1],
        isLoading: false,
      ),
    );
  }

  Future<String> save(String content, {int? maxChars}) async {
    final current = state.valueOrNull ?? const MemoryState();
    state = AsyncData<MemoryState>(current.copyWith(isLoading: true));
    final repo = ref.read(memoryRepositoryProvider);
    final saved = await repo.writeMemory(content, maxChars: maxChars);
    final filePath = current.filePath.isNotEmpty
        ? current.filePath
        : await repo.getMemoryFilePath();
    state = AsyncData<MemoryState>(
      MemoryState(
        content: saved,
        filePath: filePath,
        isLoading: false,
      ),
    );
    return saved;
  }

  Future<void> clear() async {
    final current = state.valueOrNull ?? const MemoryState();
    state = AsyncData<MemoryState>(current.copyWith(isLoading: true));
    final repo = ref.read(memoryRepositoryProvider);
    await repo.clearMemory();
    final filePath = current.filePath.isNotEmpty
        ? current.filePath
        : await repo.getMemoryFilePath();
    state = AsyncData<MemoryState>(
      MemoryState(
        content: '',
        filePath: filePath,
        isLoading: false,
      ),
    );
  }
}

final memoryProvider =
    AsyncNotifierProvider<MemoryNotifier, MemoryState>(MemoryNotifier.new);

// ---------------------------------------------------------------------------
// Endpoints & Models
// ---------------------------------------------------------------------------

@immutable
class EndpointsState {
  const EndpointsState({
    this.endpoints = const <EndpointConfig>[],
    this.modelsByEndpoint = const <String, List<ModelEntry>>{},
  });

  final List<EndpointConfig> endpoints;
  final Map<String, List<ModelEntry>> modelsByEndpoint;

  EndpointConfig? get defaultEndpoint {
    for (final endpoint in endpoints) {
      if (endpoint.isDefault) return endpoint;
    }
    return endpoints.isNotEmpty ? endpoints.first : null;
  }

  EndpointConfig? endpointById(String? id) {
    if (id == null) return null;
    for (final endpoint in endpoints) {
      if (endpoint.id == id) return endpoint;
    }
    return null;
  }

  List<ModelEntry> modelsFor(String endpointId) {
    return modelsByEndpoint[endpointId] ?? const <ModelEntry>[];
  }

  ModelEntry? findModel(String? endpointId, String? modelId) {
    if (endpointId == null || modelId == null) return null;
    for (final entry in modelsFor(endpointId)) {
      if (entry.modelId == modelId) return entry;
    }
    return null;
  }

  ModelEntry? firstModelFor(String endpointId) {
    final models = modelsFor(endpointId);
    return models.isNotEmpty ? models.first : null;
  }
}

class EndpointsNotifier extends AsyncNotifier<EndpointsState> {
  @override
  Future<EndpointsState> build() async {
    return _load();
  }

  Future<EndpointsState> _load() async {
    final repo = ref.read(endpointRepositoryProvider);
    final endpoints = await repo.listEndpoints();
    final grouped = await repo.listAllModelsGrouped();
    return EndpointsState(
      endpoints: List<EndpointConfig>.unmodifiable(endpoints),
      modelsByEndpoint: Map<String, List<ModelEntry>>.unmodifiable(
        grouped.map(
          (key, value) => MapEntry<String, List<ModelEntry>>(
            key,
            List<ModelEntry>.unmodifiable(value),
          ),
        ),
      ),
    );
  }

  Future<void> refresh() async {
    state = AsyncData<EndpointsState>(await _load());
  }

  Future<void> saveEndpointWithModels({
    required EndpointConfig endpoint,
    required List<ModelEntry> models,
    List<String> deletedModelIds = const <String>[],
  }) async {
    final repo = ref.read(endpointRepositoryProvider);
    await repo.saveEndpoint(endpoint);

    for (final removedId in deletedModelIds) {
      await repo.deleteModel(removedId);
    }

    final fetched = models.where((m) => !m.isManual).toList();
    final manual = models.where((m) => m.isManual).toList();

    await repo.replaceFetchedModels(endpoint.id, fetched);
    for (final model in manual) {
      await repo.addModel(model);
    }

    await refresh();
  }

  Future<void> deleteEndpoint(String id) async {
    final repo = ref.read(endpointRepositoryProvider);
    await repo.deleteEndpoint(id);
    await refresh();
  }

  Future<void> setDefaultEndpoint(String id) async {
    final repo = ref.read(endpointRepositoryProvider);
    await repo.setDefaultEndpoint(id);
    await refresh();
  }

  Future<List<RemoteModelInfo>> fetchRemoteModels(EndpointConfig endpoint) {
    return ref.read(llmClientProvider).fetchModels(endpoint);
  }
}

final endpointsStateProvider =
    AsyncNotifierProvider<EndpointsNotifier, EndpointsState>(
  EndpointsNotifier.new,
);

// ---------------------------------------------------------------------------
// Conversations list & local search
// ---------------------------------------------------------------------------

final conversationSearchQueryProvider = StateProvider<String>((ref) => '');

class ConversationsNotifier extends AsyncNotifier<List<Conversation>> {
  @override
  Future<List<Conversation>> build() async {
    final query = ref.watch(conversationSearchQueryProvider);
    final repo = ref.watch(conversationRepositoryProvider);
    final trimmed = query.trim();
    return repo.listConversations(
      searchQuery: trimmed.isEmpty ? null : trimmed,
    );
  }

  Future<void> refresh() async {
    final query = ref.read(conversationSearchQueryProvider).trim();
    final repo = ref.read(conversationRepositoryProvider);
    final items = await repo.listConversations(
      searchQuery: query.isEmpty ? null : query,
    );
    state = AsyncData<List<Conversation>>(items);
  }

  Future<void> renameConversation(String id, String title) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return;
    final repo = ref.read(conversationRepositoryProvider);
    await repo.updateConversationTitle(id, trimmed);
    await refresh();

    final activeChat = ref.read(activeChatProvider).valueOrNull;
    if (activeChat?.conversation?.id == id) {
      ref.read(activeChatProvider.notifier).syncConversationTitle(trimmed);
    }
  }

  Future<void> deleteConversation(String id) async {
    final convRepo = ref.read(conversationRepositoryProvider);
    await convRepo.deleteConversation(id);
    await refresh();

    final activeChat = ref.read(activeChatProvider).valueOrNull;
    if (activeChat?.conversation?.id == id) {
      await ref.read(activeChatProvider.notifier).startNewChat();
    }
  }
}

final conversationsProvider =
    AsyncNotifierProvider<ConversationsNotifier, List<Conversation>>(
  ConversationsNotifier.new,
);

// ---------------------------------------------------------------------------
// Active Chat State & Controller
// ---------------------------------------------------------------------------

@immutable
class ActiveChatState {
  const ActiveChatState({
    this.conversation,
    this.messages = const <ChatMessage>[],
    this.selectedEndpointId,
    this.selectedModelId,
    this.toolsEnabled = true,
    this.pendingAttachments = const <ChatAttachment>[],
    this.isProcessingAttachment = false,
    this.isStreaming = false,
    this.liveUpdate,
    this.errorBanner,
    this.noticeBanner,
    this.followUpSuggestions = const <String>[],
    this.isGeneratingFollowUps = false,
    this.memoryNotice,
  });

  final Conversation? conversation;
  final List<ChatMessage> messages;
  final String? selectedEndpointId;
  final String? selectedModelId;
  final bool toolsEnabled;
  final List<ChatAttachment> pendingAttachments;
  final bool isProcessingAttachment;
  final bool isStreaming;
  final LlmTurnUpdate? liveUpdate;
  final String? errorBanner;
  final String? noticeBanner;
  final List<String> followUpSuggestions;
  final bool isGeneratingFollowUps;
  final String? memoryNotice;

  ActiveChatState copyWith({
    Object? conversation = _unset,
    List<ChatMessage>? messages,
    Object? selectedEndpointId = _unset,
    Object? selectedModelId = _unset,
    bool? toolsEnabled,
    List<ChatAttachment>? pendingAttachments,
    bool? isProcessingAttachment,
    bool? isStreaming,
    Object? liveUpdate = _unset,
    Object? errorBanner = _unset,
    Object? noticeBanner = _unset,
    List<String>? followUpSuggestions,
    bool? isGeneratingFollowUps,
    Object? memoryNotice = _unset,
  }) {
    return ActiveChatState(
      conversation: identical(conversation, _unset)
          ? this.conversation
          : conversation as Conversation?,
      messages: messages ?? this.messages,
      selectedEndpointId: identical(selectedEndpointId, _unset)
          ? this.selectedEndpointId
          : selectedEndpointId as String?,
      selectedModelId: identical(selectedModelId, _unset)
          ? this.selectedModelId
          : selectedModelId as String?,
      toolsEnabled: toolsEnabled ?? this.toolsEnabled,
      pendingAttachments: pendingAttachments ?? this.pendingAttachments,
      isProcessingAttachment:
          isProcessingAttachment ?? this.isProcessingAttachment,
      isStreaming: isStreaming ?? this.isStreaming,
      liveUpdate: identical(liveUpdate, _unset)
          ? this.liveUpdate
          : liveUpdate as LlmTurnUpdate?,
      errorBanner: identical(errorBanner, _unset)
          ? this.errorBanner
          : errorBanner as String?,
      noticeBanner: identical(noticeBanner, _unset)
          ? this.noticeBanner
          : noticeBanner as String?,
      followUpSuggestions: followUpSuggestions ?? this.followUpSuggestions,
      isGeneratingFollowUps:
          isGeneratingFollowUps ?? this.isGeneratingFollowUps,
      memoryNotice: identical(memoryNotice, _unset)
          ? this.memoryNotice
          : memoryNotice as String?,
    );
  }
}

class ActiveChatNotifier extends AsyncNotifier<ActiveChatState> {
  StreamSubscription<LlmTurnUpdate>? _turnSubscription;
  CancellationToken? _cancelToken;
  CancellationToken? _postGenCancelToken;
  int _postGenEpoch = 0;

  @override
  Future<ActiveChatState> build() async {
    ref.onDispose(() {
      _cancelActiveStream();
      _cancelPostGeneration();
    });

    ref.listen<AsyncValue<EndpointsState>>(
      endpointsStateProvider,
      (previous, next) {
        final endpointsState = next.valueOrNull;
        final current = state.valueOrNull;
        if (endpointsState == null || current == null) return;
        _reconcileModelSelection(endpointsState, current);
      },
    );

    final settings = await ref.read(settingsProvider.future);
    final endpointsState = await ref.read(endpointsStateProvider.future);
    final defaultEndpoint = endpointsState.defaultEndpoint;
    final defaultModel = defaultEndpoint != null
        ? endpointsState.firstModelFor(defaultEndpoint.id)
        : null;

    return ActiveChatState(
      selectedEndpointId: defaultEndpoint?.id,
      selectedModelId: defaultModel?.modelId,
      toolsEnabled: settings.defaultToolsEnabled,
    );
  }

  void _reconcileModelSelection(
    EndpointsState endpointsState,
    ActiveChatState current,
  ) {
    final existingEndpoint =
        endpointsState.endpointById(current.selectedEndpointId);
    if (existingEndpoint != null) {
      final models = endpointsState.modelsFor(existingEndpoint.id);
      if (current.selectedModelId != null &&
          models.any((m) => m.modelId == current.selectedModelId)) {
        return;
      }
      if (models.isNotEmpty) {
        state = AsyncData<ActiveChatState>(
          current.copyWith(selectedModelId: models.first.modelId),
        );
      }
      return;
    }

    final fallbackEndpoint = endpointsState.defaultEndpoint;
    final fallbackModel = fallbackEndpoint != null
        ? endpointsState.firstModelFor(fallbackEndpoint.id)
        : null;
    state = AsyncData<ActiveChatState>(
      current.copyWith(
        selectedEndpointId: fallbackEndpoint?.id,
        selectedModelId: fallbackModel?.modelId,
      ),
    );
  }

  void _cancelActiveStream() {
    _cancelToken?.cancel();
    _cancelToken = null;
    final sub = _turnSubscription;
    _turnSubscription = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
  }

  void _cancelPostGeneration() {
    _postGenEpoch++;
    _postGenCancelToken?.cancel();
    _postGenCancelToken = null;
  }

  void syncConversationTitle(String title) {
    final current = state.valueOrNull;
    final conv = current?.conversation;
    if (current == null || conv == null) return;
    state = AsyncData<ActiveChatState>(
      current.copyWith(conversation: conv.copyWith(title: title)),
    );
  }

  Future<void> startNewChat() async {
    _cancelActiveStream();
    _cancelPostGeneration();
    final current = state.valueOrNull ?? const ActiveChatState();
    final settings =
        ref.read(settingsProvider).valueOrNull ?? AppSettings.defaults;
    final endpointsState =
        ref.read(endpointsStateProvider).valueOrNull ?? const EndpointsState();

    var endpointId = current.selectedEndpointId;
    var modelId = current.selectedModelId;

    if (endpointsState.endpointById(endpointId) == null) {
      final fallback = endpointsState.defaultEndpoint;
      endpointId = fallback?.id;
      modelId =
          fallback != null ? endpointsState.firstModelFor(fallback.id)?.modelId : null;
    } else if (endpointId != null &&
        endpointsState.findModel(endpointId, modelId) == null) {
      modelId = endpointsState.firstModelFor(endpointId)?.modelId;
    }

    state = AsyncData<ActiveChatState>(
      ActiveChatState(
        selectedEndpointId: endpointId,
        selectedModelId: modelId,
        toolsEnabled: settings.defaultToolsEnabled,
      ),
    );
  }

  Future<void> openConversation(String conversationId) async {
    _cancelActiveStream();
    _cancelPostGeneration();
    final epoch = _postGenEpoch;
    final convRepo = ref.read(conversationRepositoryProvider);
    final msgRepo = ref.read(messageRepositoryProvider);
    final endpointsState =
        ref.read(endpointsStateProvider).valueOrNull ?? const EndpointsState();

    final conversation = await convRepo.getConversation(conversationId);
    if (conversation == null || _postGenEpoch != epoch) return;

    final messages = await msgRepo.listMessages(conversationId);
    if (_postGenEpoch != epoch) return;

    var endpointId = conversation.endpointId;
    var modelId = conversation.modelId;
    if (endpointsState.endpointById(endpointId) == null) {
      final fallback = endpointsState.defaultEndpoint;
      endpointId = fallback?.id;
      modelId =
          fallback != null ? endpointsState.firstModelFor(fallback.id)?.modelId : null;
    } else if (endpointId != null && modelId == null) {
      modelId = endpointsState.firstModelFor(endpointId)?.modelId;
    }

    state = AsyncData<ActiveChatState>(
      ActiveChatState(
        conversation: conversation,
        messages: List<ChatMessage>.unmodifiable(messages),
        selectedEndpointId: endpointId,
        selectedModelId: modelId,
        toolsEnabled: conversation.toolsEnabled,
        followUpSuggestions:
            List<String>.unmodifiable(conversation.followUpSuggestions),
      ),
    );
  }

  Future<void> selectModel(String endpointId, String modelId) async {
    final current = state.valueOrNull;
    if (current == null) return;

    final updatedConversation = current.conversation?.copyWith(
      endpointId: endpointId,
      modelId: modelId,
    );

    state = AsyncData<ActiveChatState>(
      current.copyWith(
        conversation: updatedConversation,
        selectedEndpointId: endpointId,
        selectedModelId: modelId,
        errorBanner: null,
      ),
    );

    if (updatedConversation != null) {
      await ref.read(conversationRepositoryProvider).updateConversationModel(
            updatedConversation.id,
            endpointId: endpointId,
            modelId: modelId,
          );
      await ref.read(conversationsProvider.notifier).refresh();
    }
  }

  Future<void> toggleToolsEnabled() async {
    final current = state.valueOrNull;
    if (current == null) return;

    final nextEnabled = !current.toolsEnabled;
    final updatedConversation = current.conversation?.copyWith(
      toolsEnabled: nextEnabled,
    );

    state = AsyncData<ActiveChatState>(
      current.copyWith(
        conversation: updatedConversation,
        toolsEnabled: nextEnabled,
      ),
    );

    if (updatedConversation != null) {
      await ref
          .read(conversationRepositoryProvider)
          .updateConversationToolsEnabled(
            updatedConversation.id,
            nextEnabled,
          );
    }
  }

  Future<void> attachImage(String sourcePath, {String? fileName}) async {
    await _attachWithProcessor(
      (processor, settings) => processor.processImage(
        sourcePath: sourcePath,
        messageId: _uuid.v4(),
        settings: settings,
        originalFileName: fileName,
      ),
    );
  }

  Future<void> attachPdf(String sourcePath, {String? fileName}) async {
    await _attachWithProcessor(
      (processor, settings) => processor.processPdf(
        sourcePath: sourcePath,
        messageId: _uuid.v4(),
        originalFileName: fileName,
      ),
    );
  }

  Future<void> attachVideo(String sourcePath, {String? fileName}) async {
    await _attachWithProcessor(
      (processor, settings) => processor.processVideo(
        sourcePath: sourcePath,
        messageId: _uuid.v4(),
        settings: settings,
        originalFileName: fileName,
        sendRawVideo: settings.videoSendRawDefault,
      ),
    );
  }

  Future<void> _attachWithProcessor(
    Future<ChatAttachment> Function(MediaProcessor processor, AppSettings settings)
        action,
  ) async {
    final current = state.valueOrNull;
    if (current == null) return;

    state = AsyncData<ActiveChatState>(
      current.copyWith(isProcessingAttachment: true, errorBanner: null),
    );

    try {
      final processor = ref.read(mediaProcessorProvider);
      final settings =
          ref.read(settingsProvider).valueOrNull ?? AppSettings.defaults;
      final attachment = await action(processor, settings);
      final latest = state.valueOrNull ?? current;
      state = AsyncData<ActiveChatState>(
        latest.copyWith(
          pendingAttachments: List<ChatAttachment>.unmodifiable(
            <ChatAttachment>[...latest.pendingAttachments, attachment],
          ),
          isProcessingAttachment: false,
        ),
      );
    } catch (error) {
      final latest = state.valueOrNull ?? current;
      state = AsyncData<ActiveChatState>(
        latest.copyWith(
          isProcessingAttachment: false,
          errorBanner: 'Could not attach file: $error',
        ),
      );
    }
  }

  void addPendingAttachment(ChatAttachment attachment) {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData<ActiveChatState>(
      current.copyWith(
        pendingAttachments: List<ChatAttachment>.unmodifiable(
          <ChatAttachment>[...current.pendingAttachments, attachment],
        ),
      ),
    );
  }

  void removePendingAttachment(String attachmentId) {
    final current = state.valueOrNull;
    if (current == null) return;
    final removed = current.pendingAttachments
        .where((item) => item.id == attachmentId)
        .toList();
    final next = current.pendingAttachments
        .where((item) => item.id != attachmentId)
        .toList();
    state = AsyncData<ActiveChatState>(
      current.copyWith(
        pendingAttachments: List<ChatAttachment>.unmodifiable(next),
      ),
    );

    if (removed.isNotEmpty) {
      final storage = ref.read(attachmentStorageProvider);
      if (storage != null) {
        final paths = removed.expand((item) => item.allLocalPaths).toList();
        if (paths.isNotEmpty) {
          unawaited(
            storage.deleteAttachmentFiles(paths).catchError((Object _) {}),
          );
        }
      }
    }
  }

  void togglePendingVideoRawMode(String attachmentId) {
    final current = state.valueOrNull;
    if (current == null) return;
    final next = current.pendingAttachments.map((item) {
      if (item.id == attachmentId && item.type == AttachmentType.video) {
        return item.copyWith(sendRawVideo: !item.sendRawVideo);
      }
      return item;
    }).toList();
    state = AsyncData<ActiveChatState>(
      current.copyWith(
        pendingAttachments: List<ChatAttachment>.unmodifiable(next),
      ),
    );
  }

  void dismissError() {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData<ActiveChatState>(current.copyWith(errorBanner: null));
  }

  void dismissNotice() {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData<ActiveChatState>(current.copyWith(noticeBanner: null));
  }

  void dismissMemoryNotice() {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData<ActiveChatState>(current.copyWith(memoryNotice: null));
  }

  Future<void> sendFollowUp(String question) async {
    final trimmed = question.trim();
    if (trimmed.isEmpty) return;
    await sendMessage(trimmed);
  }

  Future<void> sendMessage(String rawText) async {
    final current = state.valueOrNull;
    if (current == null || current.isStreaming) return;

    final trimmed = rawText.trim();
    final attachments = current.pendingAttachments;
    if (trimmed.isEmpty && attachments.isEmpty) return;

    final endpointsState =
        ref.read(endpointsStateProvider).valueOrNull ?? const EndpointsState();
    final endpoint = endpointsState.endpointById(current.selectedEndpointId);
    final modelId = current.selectedModelId;

    if (endpoint == null) {
      state = AsyncData<ActiveChatState>(
        current.copyWith(
          errorBanner: 'Add an endpoint in Settings before sending a message.',
        ),
      );
      return;
    }

    if (modelId == null || modelId.trim().isEmpty) {
      state = AsyncData<ActiveChatState>(
        current.copyWith(
          errorBanner: 'Select or add a model for "${endpoint.name}" first.',
        ),
      );
      return;
    }

    _cancelPostGeneration();

    final settings =
        ref.read(settingsProvider).valueOrNull ?? AppSettings.defaults;
    final now = DateTime.now().toUtc();
    var conversation = current.conversation;

    if (conversation == null) {
      final title = _deriveConversationTitle(trimmed, attachments);
      final sysPrompt = settings.defaultSystemPrompt.trim();
      conversation = Conversation(
        id: _uuid.v4(),
        title: title,
        endpointId: endpoint.id,
        modelId: modelId,
        systemPrompt: sysPrompt.isEmpty ? null : sysPrompt,
        toolsEnabled: current.toolsEnabled,
        createdAt: now,
        updatedAt: now,
      );
      await ref.read(conversationRepositoryProvider).saveConversation(
            conversation,
          );
      unawaited(ref.read(conversationsProvider.notifier).refresh());
    } else if (conversation.followUpSuggestions.isNotEmpty) {
      conversation = conversation.copyWith(
        followUpSuggestions: const <String>[],
      );
      unawaited(
        ref
            .read(conversationRepositoryProvider)
            .updateFollowUps(conversation.id, const <String>[])
            .catchError((Object _) {}),
      );
    }

    final optimisticUserMessage = ChatMessage(
      id: 'pending-${_uuid.v4()}',
      conversationId: conversation.id,
      role: MessageRole.user,
      content: trimmed,
      createdAt: now,
      attachments: attachments,
    );

    final optimisticMessages = List<ChatMessage>.unmodifiable(
      <ChatMessage>[...current.messages, optimisticUserMessage],
    );

    state = AsyncData<ActiveChatState>(
      current.copyWith(
        conversation: conversation,
        messages: optimisticMessages,
        pendingAttachments: const <ChatAttachment>[],
        isStreaming: true,
        liveUpdate: const LlmTurnUpdate(),
        errorBanner: null,
        noticeBanner: null,
        followUpSuggestions: const <String>[],
        isGeneratingFollowUps: false,
        memoryNotice: null,
      ),
    );

    final cancelToken = CancellationToken();
    _cancelToken = cancelToken;

    final stream = ref.read(chatOrchestratorProvider).sendUserMessage(
          conversation: conversation,
          endpoint: endpoint,
          modelId: modelId,
          text: trimmed,
          attachments: attachments,
          toolsEnabled: current.toolsEnabled,
          cancelToken: cancelToken,
        );

    _listenToTurnStream(conversation.id, endpoint, modelId, stream);
  }

  Future<void> regenerateLastResponse() async {
    final current = state.valueOrNull;
    if (current == null || current.isStreaming) return;
    final conversation = current.conversation;
    if (conversation == null) return;

    final endpointsState =
        ref.read(endpointsStateProvider).valueOrNull ?? const EndpointsState();
    final endpoint = endpointsState.endpointById(current.selectedEndpointId);
    final modelId = current.selectedModelId;
    if (endpoint == null || modelId == null || modelId.trim().isEmpty) return;

    _cancelPostGeneration();

    final clearedConversation = conversation.followUpSuggestions.isNotEmpty
        ? conversation.copyWith(followUpSuggestions: const <String>[])
        : conversation;
    if (conversation.followUpSuggestions.isNotEmpty) {
      unawaited(
        ref
            .read(conversationRepositoryProvider)
            .updateFollowUps(conversation.id, const <String>[])
            .catchError((Object _) {}),
      );
    }

    state = AsyncData<ActiveChatState>(
      current.copyWith(
        conversation: clearedConversation,
        isStreaming: true,
        liveUpdate: const LlmTurnUpdate(),
        errorBanner: null,
        noticeBanner: null,
        followUpSuggestions: const <String>[],
        isGeneratingFollowUps: false,
        memoryNotice: null,
      ),
    );

    final cancelToken = CancellationToken();
    _cancelToken = cancelToken;

    final stream =
        ref.read(chatOrchestratorProvider).regenerateLastAssistantMessage(
              conversation: clearedConversation,
              endpoint: endpoint,
              modelId: modelId,
              toolsEnabled: current.toolsEnabled,
              cancelToken: cancelToken,
            );

    _listenToTurnStream(conversation.id, endpoint, modelId, stream);
  }

  void _listenToTurnStream(
    String conversationId,
    EndpointConfig endpoint,
    String modelId,
    Stream<LlmTurnUpdate> stream,
  ) {
    _turnSubscription?.cancel();
    _turnSubscription = stream.listen(
      (update) {
        final latest = state.valueOrNull;
        if (latest == null) return;

        final nextMessages = update.persistedMessages.isNotEmpty
            ? List<ChatMessage>.unmodifiable(update.persistedMessages)
            : latest.messages;

        if (update.isDone) {
          state = AsyncData<ActiveChatState>(
            latest.copyWith(
              messages: nextMessages,
              isStreaming: false,
              liveUpdate: null,
              noticeBanner: update.noticeMessage ?? latest.noticeBanner,
              errorBanner: update.errorMessage,
            ),
          );
          _cancelToken = null;
          _turnSubscription = null;
          unawaited(ref.read(conversationsProvider.notifier).refresh());
          unawaited(
            _handleTurnCompleted(
              conversationId: conversationId,
              endpoint: endpoint,
              modelId: modelId,
              persistedMessages: update.persistedMessages,
            ),
          );
          return;
        }

        state = AsyncData<ActiveChatState>(
          latest.copyWith(
            messages: nextMessages,
            isStreaming: true,
            liveUpdate: update,
            noticeBanner: update.noticeMessage ?? latest.noticeBanner,
            errorBanner: update.errorMessage ?? latest.errorBanner,
          ),
        );
      },
      onError: (Object error, StackTrace stackTrace) {
        final latest = state.valueOrNull;
        if (latest == null) return;
        state = AsyncData<ActiveChatState>(
          latest.copyWith(
            isStreaming: false,
            liveUpdate: null,
            errorBanner: error.toString(),
          ),
        );
        _cancelToken = null;
        _turnSubscription = null;
        unawaited(_reloadMessages(conversationId));
      },
      onDone: () {
        final latest = state.valueOrNull;
        if (latest != null && latest.isStreaming) {
          state = AsyncData<ActiveChatState>(
            latest.copyWith(
              isStreaming: false,
              liveUpdate: null,
            ),
          );
          unawaited(_reloadMessages(conversationId));
          unawaited(ref.read(conversationsProvider.notifier).refresh());
        }
        _cancelToken = null;
        _turnSubscription = null;
      },
    );
  }

  Future<void> _handleTurnCompleted({
    required String conversationId,
    required EndpointConfig endpoint,
    required String modelId,
    required List<ChatMessage> persistedMessages,
  }) async {
    var messages = persistedMessages;
    if (messages.isEmpty) {
      await _reloadMessages(conversationId);
      final afterReload = state.valueOrNull;
      if (afterReload == null ||
          afterReload.conversation?.id != conversationId) {
        return;
      }
      messages = afterReload.messages;
    }

    ChatMessage? lastUser;
    ChatMessage? lastAssistant;
    var userMessageCount = 0;
    var lastUserIndex = -1;
    var lastAssistantIndex = -1;

    for (var i = 0; i < messages.length; i++) {
      final msg = messages[i];
      if (msg.role == MessageRole.user) {
        userMessageCount++;
        lastUser = msg;
        lastUserIndex = i;
      } else if (msg.role == MessageRole.assistant) {
        lastAssistant = msg;
        lastAssistantIndex = i;
      }
    }

    if (lastAssistant == null ||
        lastAssistantIndex < lastUserIndex ||
        lastAssistant.status != MessageStatus.complete ||
        lastAssistant.content.trim().isEmpty) {
      return;
    }

    final currentCheck = state.valueOrNull;
    if (currentCheck == null ||
        currentCheck.conversation?.id != conversationId ||
        currentCheck.isStreaming) {
      return;
    }

    _cancelPostGeneration();
    final epoch = _postGenEpoch;
    final postCancelToken = CancellationToken();
    _postGenCancelToken = postCancelToken;

    bool isStillActive() {
      if (postCancelToken.isCancelled || _postGenEpoch != epoch) {
        return false;
      }
      final cur = state.valueOrNull;
      return cur != null &&
          cur.conversation?.id == conversationId &&
          !cur.isStreaming;
    }

    final settings =
        ref.read(settingsProvider).valueOrNull ?? AppSettings.defaults;
    final postGenService = ref.read(postGenerationServiceProvider);
    final completedAssistant = lastAssistant;
    final completedUser = lastUser;

    // 1. Follow-up question suggestions.
    if (settings.followUpsEnabled) {
      if (isStillActive()) {
        final cur = state.valueOrNull;
        if (cur != null) {
          state = AsyncData<ActiveChatState>(
            cur.copyWith(isGeneratingFollowUps: true),
          );
        }
      }
      unawaited(() async {
        try {
          final suggestions = await postGenService.generateFollowUps(
            fallbackEndpoint: endpoint,
            fallbackModelId: modelId,
            recentMessages: messages,
            cancelToken: postCancelToken,
          );
          if (postCancelToken.isCancelled) return;
          final cleaned = List<String>.unmodifiable(
            suggestions
                .map((s) => s.trim())
                .where((s) => s.isNotEmpty)
                .take(3),
          );
          await ref
              .read(conversationRepositoryProvider)
              .updateFollowUps(conversationId, cleaned);
          if (!isStillActive()) return;
          final cur = state.valueOrNull;
          if (cur == null) return;
          state = AsyncData<ActiveChatState>(
            cur.copyWith(
              conversation: cur.conversation?.copyWith(
                followUpSuggestions: cleaned,
              ),
              followUpSuggestions: cleaned,
              isGeneratingFollowUps: false,
            ),
          );
        } catch (_) {
          if (!isStillActive()) return;
          final cur = state.valueOrNull;
          if (cur == null) return;
          state = AsyncData<ActiveChatState>(
            cur.copyWith(isGeneratingFollowUps: false),
          );
        }
      }());
    }

    // 2. Selective local user memory update.
    if (settings.memoryEnabled && completedUser != null) {
      unawaited(() async {
        try {
          final result = await postGenService.maybeUpdateMemory(
            fallbackEndpoint: endpoint,
            fallbackModelId: modelId,
            userPrompt: completedUser.content,
            assistantResponse: completedAssistant.content,
            cancelToken: postCancelToken,
          );
          if (postCancelToken.isCancelled) return;
          if (result.updated) {
            unawaited(ref.read(memoryProvider.notifier).load());
            if (isStillActive()) {
              final cur = state.valueOrNull;
              if (cur != null) {
                state = AsyncData<ActiveChatState>(
                  cur.copyWith(memoryNotice: 'Memory updated'),
                );
              }
            }
          }
        } catch (_) {
          // Non-blocking auxiliary task; fail silently.
        }
      }());
    }

    // 3. Smart AI chat title on the first completed exchange.
    if (userMessageCount == 1 && completedUser != null) {
      unawaited(() async {
        try {
          final title = await postGenService.generateTitle(
            fallbackEndpoint: endpoint,
            fallbackModelId: modelId,
            userPrompt: completedUser.content,
            assistantResponse: completedAssistant.content,
            cancelToken: postCancelToken,
          );
          if (postCancelToken.isCancelled) return;
          final trimmedTitle = title?.trim();
          if (trimmedTitle != null && trimmedTitle.isNotEmpty) {
            await ref
                .read(conversationsProvider.notifier)
                .renameConversation(conversationId, trimmedTitle);
          }
        } catch (_) {
          // Non-blocking auxiliary task; fail silently.
        }
      }());
    }
  }

  Future<void> _reloadMessages(String conversationId) async {
    final latest = state.valueOrNull;
    if (latest == null || latest.conversation?.id != conversationId) return;
    final persisted =
        await ref.read(messageRepositoryProvider).listMessages(conversationId);
    final current = state.valueOrNull;
    if (current == null || current.conversation?.id != conversationId) return;
    state = AsyncData<ActiveChatState>(
      current.copyWith(messages: List<ChatMessage>.unmodifiable(persisted)),
    );
  }

  void stopStreaming() {
    _cancelActiveStream();
    _cancelPostGeneration();
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData<ActiveChatState>(
      current.copyWith(
        isStreaming: false,
        liveUpdate: null,
        isGeneratingFollowUps: false,
      ),
    );
    final convId = current.conversation?.id;
    if (convId != null) {
      unawaited(_reloadMessages(convId));
    }
  }

  String _deriveConversationTitle(
    String text,
    List<ChatAttachment> attachments,
  ) {
    final cleaned = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isNotEmpty) {
      if (cleaned.length <= 48) return cleaned;
      return '${cleaned.substring(0, 48).trimRight()}…';
    }
    if (attachments.isNotEmpty) {
      return attachments.first.fileName;
    }
    return 'New chat';
  }
}

final activeChatProvider =
    AsyncNotifierProvider<ActiveChatNotifier, ActiveChatState>(
  ActiveChatNotifier.new,
);
