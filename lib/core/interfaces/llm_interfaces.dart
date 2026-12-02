import 'package:flutter/foundation.dart';

import '../models/models.dart';

/// Cooperative cancellation token for aborting in-flight HTTP streams and tool loops.
class CancellationToken {
  bool _isCancelled = false;
  final List<void Function()> _listeners = <void Function()>[];

  bool get isCancelled => _isCancelled;

  void cancel() {
    if (_isCancelled) return;
    _isCancelled = true;
    final snapshot = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final listener in snapshot) {
      listener();
    }
  }

  void addListener(void Function() callback) {
    if (_isCancelled) {
      callback();
      return;
    }
    _listeners.add(callback);
  }

  void removeListener(void Function() callback) {
    _listeners.remove(callback);
  }
}

/// A model entry returned by an OpenAI-compatible `GET /models` endpoint.
@immutable
class RemoteModelInfo {
  const RemoteModelInfo({
    required this.id,
    this.ownedBy,
  });

  final String id;
  final String? ownedBy;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is RemoteModelInfo &&
            other.id == id &&
            other.ownedBy == ownedBy;
  }

  @override
  int get hashCode => Object.hash(id, ownedBy);
}

/// Structured exception raised by [LlmClient] for HTTP, network, or capability errors.
class LlmException implements Exception {
  const LlmException(
    this.message, {
    this.statusCode,
    this.responseBody,
    this.isUnsupportedTools = false,
    this.isUnsupportedStreamOptions = false,
    this.isCancelled = false,
  });

  final String message;
  final int? statusCode;
  final String? responseBody;
  final bool isUnsupportedTools;
  final bool isUnsupportedStreamOptions;
  final bool isCancelled;

  @override
  String toString() => statusCode != null
      ? 'LlmException($statusCode): $message'
      : 'LlmException: $message';
}

/// Low-level OpenAI-compatible HTTP/SSE client contract.
abstract interface class LlmClient {
  /// Fetches available model IDs from `GET <baseUrl>/models`.
  Future<List<RemoteModelInfo>> fetchModels(EndpointConfig endpoint);

  /// Streams chat completion deltas from `POST <baseUrl>/chat/completions`.
  Stream<LlmStreamEvent> streamChatCompletion({
    required EndpointConfig endpoint,
    required String modelId,
    required List<ChatMessage> messages,
    String? systemPrompt,
    List<ToolDefinition> tools = const <ToolDefinition>[],
    bool includeUsage = true,
    CancellationToken? cancelToken,
  });

  /// Executes a non-streaming chat completion request and returns the
  /// assistant's response content.
  Future<String> completeChat({
    required EndpointConfig endpoint,
    required String modelId,
    required List<Map<String, dynamic>> messages,
    double? temperature,
    int? maxTokens,
    CancellationToken? cancelToken,
  });
}

/// Service for post-generation auxiliary tasks (chat titles, follow-up
/// question suggestions, and selective user memory updates).
abstract interface class PostGenerationService {
  Future<String?> generateTitle({
    required EndpointConfig fallbackEndpoint,
    required String fallbackModelId,
    required String userPrompt,
    required String assistantResponse,
    CancellationToken? cancelToken,
  });

  Future<List<String>> generateFollowUps({
    required EndpointConfig fallbackEndpoint,
    required String fallbackModelId,
    required List<ChatMessage> recentMessages,
    CancellationToken? cancelToken,
  });

  Future<MemoryUpdateResult> maybeUpdateMemory({
    required EndpointConfig fallbackEndpoint,
    required String fallbackModelId,
    required String userPrompt,
    required String assistantResponse,
    CancellationToken? cancelToken,
  });
}

/// High-level chat turn coordinator managing persistence, streaming, thinking
/// extraction, telemetry, and multi-round client-side tool calling.
abstract interface class ChatOrchestrator {
  /// Persists the user message + attachments and streams assistant updates
  /// across any client-side tool-calling rounds until completion or cancellation.
  Stream<LlmTurnUpdate> sendUserMessage({
    required Conversation conversation,
    required EndpointConfig endpoint,
    required String modelId,
    required String text,
    List<ChatAttachment> attachments = const <ChatAttachment>[],
    required bool toolsEnabled,
    CancellationToken? cancelToken,
  });

  /// Removes the trailing assistant/tool turn(s) after the last user message
  /// and streams a fresh response.
  Stream<LlmTurnUpdate> regenerateLastAssistantMessage({
    required Conversation conversation,
    required EndpointConfig endpoint,
    required String modelId,
    required bool toolsEnabled,
    CancellationToken? cancelToken,
  });
}
