import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'attachment.dart';

const Object _unset = Object();

/// Role of a message in an OpenAI-compatible conversation.
enum MessageRole {
  system('system'),
  user('user'),
  assistant('assistant'),
  tool('tool');

  const MessageRole(this.dbValue);

  final String dbValue;

  static MessageRole fromDbValue(String value) {
    return MessageRole.values.firstWhere(
      (role) => role.dbValue == value,
      orElse: () => MessageRole.user,
    );
  }
}

/// Lifecycle status of a persisted message.
enum MessageStatus {
  streaming('streaming'),
  complete('complete'),
  cancelled('cancelled'),
  error('error');

  const MessageStatus(this.dbValue);

  final String dbValue;

  static MessageStatus fromDbValue(String value) {
    return MessageStatus.values.firstWhere(
      (status) => status.dbValue == value,
      orElse: () => MessageStatus.complete,
    );
  }
}

/// A single OpenAI function tool call emitted by an assistant message.
@immutable
class ToolCallRecord {
  const ToolCallRecord({
    required this.id,
    required this.name,
    required this.argumentsJson,
  });

  final String id;
  final String name;
  final String argumentsJson;

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'id': id,
      'name': name,
      'arguments': argumentsJson,
    };
  }

  /// OpenAI Chat Completions wire representation.
  Map<String, Object?> toOpenAiJson() {
    return <String, Object?>{
      'id': id,
      'type': 'function',
      'function': <String, Object?>{
        'name': name,
        'arguments': argumentsJson,
      },
    };
  }

  factory ToolCallRecord.fromJson(Map<String, dynamic> json) {
    final functionObj = json['function'];
    if (functionObj is Map<String, dynamic>) {
      return ToolCallRecord(
        id: (json['id'] as String?) ?? '',
        name: (functionObj['name'] as String?) ?? '',
        argumentsJson: (functionObj['arguments'] as String?) ?? '{}',
      );
    }
    return ToolCallRecord(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      argumentsJson: (json['arguments'] as String?) ?? '{}',
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is ToolCallRecord &&
            other.id == id &&
            other.name == name &&
            other.argumentsJson == argumentsJson;
  }

  @override
  int get hashCode => Object.hash(id, name, argumentsJson);
}

/// A persisted chat message with optional thinking trace, tool calls,
/// token-speed telemetry, and attachments.
@immutable
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.conversationId,
    required this.role,
    this.content = '',
    this.thinkingContent,
    this.thinkingDurationMs,
    this.toolCalls = const <ToolCallRecord>[],
    this.toolCallId,
    this.toolName,
    this.endpointId,
    this.modelId,
    this.completionTokens,
    this.promptTokens,
    this.generationDurationMs,
    this.tokensPerSecond,
    this.tokensEstimated = false,
    this.status = MessageStatus.complete,
    this.errorMessage,
    required this.createdAt,
    this.attachments = const <ChatAttachment>[],
  });

  final String id;
  final String conversationId;
  final MessageRole role;
  final String content;
  final String? thinkingContent;
  final int? thinkingDurationMs;
  final List<ToolCallRecord> toolCalls;
  final String? toolCallId;
  final String? toolName;
  final String? endpointId;
  final String? modelId;
  final int? completionTokens;
  final int? promptTokens;
  final int? generationDurationMs;
  final double? tokensPerSecond;
  final bool tokensEstimated;
  final MessageStatus status;
  final String? errorMessage;
  final DateTime createdAt;
  final List<ChatAttachment> attachments;

  ChatMessage copyWith({
    String? id,
    String? conversationId,
    MessageRole? role,
    String? content,
    Object? thinkingContent = _unset,
    Object? thinkingDurationMs = _unset,
    List<ToolCallRecord>? toolCalls,
    Object? toolCallId = _unset,
    Object? toolName = _unset,
    Object? endpointId = _unset,
    Object? modelId = _unset,
    Object? completionTokens = _unset,
    Object? promptTokens = _unset,
    Object? generationDurationMs = _unset,
    Object? tokensPerSecond = _unset,
    bool? tokensEstimated,
    MessageStatus? status,
    Object? errorMessage = _unset,
    DateTime? createdAt,
    List<ChatAttachment>? attachments,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      conversationId: conversationId ?? this.conversationId,
      role: role ?? this.role,
      content: content ?? this.content,
      thinkingContent: identical(thinkingContent, _unset)
          ? this.thinkingContent
          : thinkingContent as String?,
      thinkingDurationMs: identical(thinkingDurationMs, _unset)
          ? this.thinkingDurationMs
          : thinkingDurationMs as int?,
      toolCalls: toolCalls ?? this.toolCalls,
      toolCallId: identical(toolCallId, _unset)
          ? this.toolCallId
          : toolCallId as String?,
      toolName: identical(toolName, _unset)
          ? this.toolName
          : toolName as String?,
      endpointId: identical(endpointId, _unset)
          ? this.endpointId
          : endpointId as String?,
      modelId: identical(modelId, _unset) ? this.modelId : modelId as String?,
      completionTokens: identical(completionTokens, _unset)
          ? this.completionTokens
          : completionTokens as int?,
      promptTokens: identical(promptTokens, _unset)
          ? this.promptTokens
          : promptTokens as int?,
      generationDurationMs: identical(generationDurationMs, _unset)
          ? this.generationDurationMs
          : generationDurationMs as int?,
      tokensPerSecond: identical(tokensPerSecond, _unset)
          ? this.tokensPerSecond
          : tokensPerSecond as double?,
      tokensEstimated: tokensEstimated ?? this.tokensEstimated,
      status: status ?? this.status,
      errorMessage: identical(errorMessage, _unset)
          ? this.errorMessage
          : errorMessage as String?,
      createdAt: createdAt ?? this.createdAt,
      attachments: attachments ?? this.attachments,
    );
  }

  Map<String, Object?> toMap() {
    return <String, Object?>{
      'id': id,
      'conversation_id': conversationId,
      'role': role.dbValue,
      'content': content,
      'thinking_content': thinkingContent,
      'thinking_duration_ms': thinkingDurationMs,
      'tool_calls_json': toolCalls.isEmpty
          ? null
          : jsonEncode(toolCalls.map((c) => c.toJson()).toList()),
      'tool_call_id': toolCallId,
      'tool_name': toolName,
      'endpoint_id': endpointId,
      'model_id': modelId,
      'completion_tokens': completionTokens,
      'prompt_tokens': promptTokens,
      'generation_duration_ms': generationDurationMs,
      'tokens_per_second': tokensPerSecond,
      'tokens_estimated': tokensEstimated ? 1 : 0,
      'status': status.dbValue,
      'error_message': errorMessage,
      'created_at': createdAt.toUtc().millisecondsSinceEpoch,
    };
  }

  factory ChatMessage.fromMap(
    Map<String, Object?> map, {
    List<ChatAttachment> attachments = const <ChatAttachment>[],
  }) {
    final toolCallsJson = map['tool_calls_json'] as String?;
    var parsedToolCalls = const <ToolCallRecord>[];
    if (toolCallsJson != null && toolCallsJson.isNotEmpty) {
      final decoded = jsonDecode(toolCallsJson);
      if (decoded is List) {
        parsedToolCalls = List<ToolCallRecord>.unmodifiable(
          decoded
              .whereType<Map<String, dynamic>>()
              .map(ToolCallRecord.fromJson),
        );
      }
    }
    final tokPerSecRaw = map['tokens_per_second'];
    return ChatMessage(
      id: map['id']! as String,
      conversationId: map['conversation_id']! as String,
      role: MessageRole.fromDbValue(map['role']! as String),
      content: (map['content'] as String?) ?? '',
      thinkingContent: map['thinking_content'] as String?,
      thinkingDurationMs: map['thinking_duration_ms'] as int?,
      toolCalls: parsedToolCalls,
      toolCallId: map['tool_call_id'] as String?,
      toolName: map['tool_name'] as String?,
      endpointId: map['endpoint_id'] as String?,
      modelId: map['model_id'] as String?,
      completionTokens: map['completion_tokens'] as int?,
      promptTokens: map['prompt_tokens'] as int?,
      generationDurationMs: map['generation_duration_ms'] as int?,
      tokensPerSecond: tokPerSecRaw is num ? tokPerSecRaw.toDouble() : null,
      tokensEstimated: (map['tokens_estimated'] as int? ?? 0) != 0,
      status: MessageStatus.fromDbValue(
        (map['status'] as String?) ?? 'complete',
      ),
      errorMessage: map['error_message'] as String?,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        map['created_at']! as int,
        isUtc: true,
      ),
      attachments: List<ChatAttachment>.unmodifiable(attachments),
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is ChatMessage &&
            other.id == id &&
            other.conversationId == conversationId &&
            other.role == role &&
            other.content == content &&
            other.thinkingContent == thinkingContent &&
            other.thinkingDurationMs == thinkingDurationMs &&
            listEquals(other.toolCalls, toolCalls) &&
            other.toolCallId == toolCallId &&
            other.toolName == toolName &&
            other.endpointId == endpointId &&
            other.modelId == modelId &&
            other.completionTokens == completionTokens &&
            other.promptTokens == promptTokens &&
            other.generationDurationMs == generationDurationMs &&
            other.tokensPerSecond == tokensPerSecond &&
            other.tokensEstimated == tokensEstimated &&
            other.status == status &&
            other.errorMessage == errorMessage &&
            other.createdAt == createdAt &&
            listEquals(other.attachments, attachments);
  }

  @override
  int get hashCode => Object.hashAll(<Object?>[
        id,
        conversationId,
        role,
        content,
        thinkingContent,
        thinkingDurationMs,
        Object.hashAll(toolCalls),
        toolCallId,
        toolName,
        endpointId,
        modelId,
        completionTokens,
        promptTokens,
        generationDurationMs,
        tokensPerSecond,
        tokensEstimated,
        status,
        errorMessage,
        createdAt,
        Object.hashAll(attachments),
      ]);
}
