import 'dart:convert';

import 'package:flutter/foundation.dart';

const Object _unset = Object();

/// Metadata for a local chat conversation.
@immutable
class Conversation {
  const Conversation({
    required this.id,
    required this.title,
    this.endpointId,
    this.modelId,
    this.systemPrompt,
    this.toolsEnabled = true,
    this.followUpSuggestions = const <String>[],
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final String? endpointId;
  final String? modelId;
  final String? systemPrompt;
  final bool toolsEnabled;
  final List<String> followUpSuggestions;
  final DateTime createdAt;
  final DateTime updatedAt;

  Conversation copyWith({
    String? id,
    String? title,
    Object? endpointId = _unset,
    Object? modelId = _unset,
    Object? systemPrompt = _unset,
    bool? toolsEnabled,
    List<String>? followUpSuggestions,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Conversation(
      id: id ?? this.id,
      title: title ?? this.title,
      endpointId: identical(endpointId, _unset)
          ? this.endpointId
          : endpointId as String?,
      modelId: identical(modelId, _unset) ? this.modelId : modelId as String?,
      systemPrompt: identical(systemPrompt, _unset)
          ? this.systemPrompt
          : systemPrompt as String?,
      toolsEnabled: toolsEnabled ?? this.toolsEnabled,
      followUpSuggestions: followUpSuggestions ?? this.followUpSuggestions,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toMap() {
    return <String, Object?>{
      'id': id,
      'title': title,
      'endpoint_id': endpointId,
      'model_id': modelId,
      'system_prompt': systemPrompt,
      'tools_enabled': toolsEnabled ? 1 : 0,
      'follow_ups_json':
          followUpSuggestions.isEmpty ? null : jsonEncode(followUpSuggestions),
      'created_at': createdAt.toUtc().millisecondsSinceEpoch,
      'updated_at': updatedAt.toUtc().millisecondsSinceEpoch,
    };
  }

  factory Conversation.fromMap(Map<String, Object?> map) {
    final followUpsJson = map['follow_ups_json'] as String?;
    var parsedFollowUps = const <String>[];
    if (followUpsJson != null && followUpsJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(followUpsJson);
        if (decoded is List) {
          parsedFollowUps = List<String>.unmodifiable(
            decoded
                .whereType<String>()
                .map((s) => s.trim())
                .where((s) => s.isNotEmpty),
          );
        }
      } catch (_) {
        // Ignore malformed JSON and fall back to an empty suggestion list.
      }
    }

    return Conversation(
      id: map['id']! as String,
      title: map['title']! as String,
      endpointId: map['endpoint_id'] as String?,
      modelId: map['model_id'] as String?,
      systemPrompt: map['system_prompt'] as String?,
      toolsEnabled: (map['tools_enabled'] as int? ?? 1) != 0,
      followUpSuggestions: parsedFollowUps,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        map['created_at']! as int,
        isUtc: true,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        map['updated_at']! as int,
        isUtc: true,
      ),
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is Conversation &&
            other.id == id &&
            other.title == title &&
            other.endpointId == endpointId &&
            other.modelId == modelId &&
            other.systemPrompt == systemPrompt &&
            other.toolsEnabled == toolsEnabled &&
            listEquals(other.followUpSuggestions, followUpSuggestions) &&
            other.createdAt == createdAt &&
            other.updatedAt == updatedAt;
  }

  @override
  int get hashCode => Object.hash(
        id,
        title,
        endpointId,
        modelId,
        systemPrompt,
        toolsEnabled,
        Object.hashAll(followUpSuggestions),
        createdAt,
        updatedAt,
      );
}
