import '../models/models.dart';

/// Persistence contract for OpenAI-compatible endpoints and their models.
abstract interface class EndpointRepository {
  Future<List<EndpointConfig>> listEndpoints();

  Future<EndpointConfig?> getEndpoint(String id);

  Future<EndpointConfig?> getDefaultEndpoint();

  /// Inserts or updates [endpoint]. When `endpoint.isDefault == true`, clears
  /// the default flag on all other endpoints transactionally.
  Future<void> saveEndpoint(EndpointConfig endpoint);

  /// Marks the endpoint with [id] as the single default endpoint.
  Future<void> setDefaultEndpoint(String id);

  /// Updates cached server capability flags (`supportsStreamOptions`,
  /// `supportsTools`) without overwriting other endpoint fields.
  Future<void> updateEndpointCapabilities(
    String id, {
    bool? supportsStreamOptions,
    bool? supportsTools,
  });

  Future<void> deleteEndpoint(String id);

  Future<List<ModelEntry>> listModels(String endpointId);

  /// Returns all stored models grouped by `endpointId`.
  Future<Map<String, List<ModelEntry>>> listAllModelsGrouped();

  Future<void> addModel(ModelEntry model);

  /// Replaces auto-fetched (`isManual == false`) models for [endpointId] with
  /// [fetchedModels], preserving any manually added models and avoiding
  /// duplicate `modelId` entries.
  Future<void> replaceFetchedModels(
    String endpointId,
    List<ModelEntry> fetchedModels,
  );

  Future<void> deleteModel(String id);
}

/// Persistence contract for local chat conversations.
abstract interface class ConversationRepository {
  Future<List<Conversation>> listConversations({String? searchQuery});

  Future<Conversation?> getConversation(String id);

  Future<void> saveConversation(Conversation conversation);

  Future<void> updateConversationModel(
    String id, {
    required String? endpointId,
    required String? modelId,
  });

  Future<void> updateConversationToolsEnabled(String id, bool enabled);

  Future<void> updateConversationTitle(String id, String title);

  Future<void> updateFollowUps(String conversationId, List<String> suggestions);

  Future<void> touchConversation(String id, DateTime updatedAt);

  Future<void> deleteConversation(String id);
}

/// Persistence contract for the local user memory document.
abstract interface class MemoryRepository {
  Future<String> readMemory();

  /// Persists [content] (trimmed and capped to [maxChars] if provided),
  /// returning the normalized/capped text actually saved.
  Future<String> writeMemory(String content, {int? maxChars});

  Future<void> clearMemory();

  Future<String> getMemoryFilePath();
}

/// Persistence contract for chat messages and their attached local files metadata.
abstract interface class MessageRepository {
  /// Returns all messages in [conversationId] ordered by `created_at ASC`,
  /// with each message's [ChatMessage.attachments] populated.
  Future<List<ChatMessage>> listMessages(String conversationId);

  /// Upserts [message] and its [ChatMessage.attachments] in a single transaction.
  Future<void> saveMessage(ChatMessage message);

  Future<void> deleteMessage(String id);

  /// Deletes all messages in [conversationId] with `created_at >= timestamp`
  /// (inclusive) to support assistant response regeneration.
  Future<void> deleteMessagesFrom(String conversationId, DateTime timestamp);

  /// Returns all local filesystem paths referenced by attachments in [conversationId]
  /// so callers can clean up disk storage when deleting a chat.
  Future<List<String>> listAttachmentPathsForConversation(
    String conversationId,
  );
}

/// Persistence contract for key-value application settings in SQLite.
abstract interface class SettingsRepository {
  Future<AppSettings> loadSettings();

  Future<void> saveSettings(AppSettings settings);
}
