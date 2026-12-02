import 'package:flutter/foundation.dart';

/// A model associated with a specific [EndpointConfig].
@immutable
class ModelEntry {
  const ModelEntry({
    required this.id,
    required this.endpointId,
    required this.modelId,
    required this.displayName,
    this.isManual = false,
    required this.createdAt,
  });

  final String id;
  final String endpointId;

  /// Raw model identifier sent to the API (e.g. `deepseek-r1:14b`).
  final String modelId;

  /// Human-readable display label shown in the UI.
  final String displayName;

  /// `true` when added manually by the user; `false` when fetched from `GET /models`.
  final bool isManual;

  final DateTime createdAt;

  ModelEntry copyWith({
    String? id,
    String? endpointId,
    String? modelId,
    String? displayName,
    bool? isManual,
    DateTime? createdAt,
  }) {
    return ModelEntry(
      id: id ?? this.id,
      endpointId: endpointId ?? this.endpointId,
      modelId: modelId ?? this.modelId,
      displayName: displayName ?? this.displayName,
      isManual: isManual ?? this.isManual,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, Object?> toMap() {
    return <String, Object?>{
      'id': id,
      'endpoint_id': endpointId,
      'model_id': modelId,
      'display_name': displayName,
      'is_manual': isManual ? 1 : 0,
      'created_at': createdAt.toUtc().millisecondsSinceEpoch,
    };
  }

  factory ModelEntry.fromMap(Map<String, Object?> map) {
    return ModelEntry(
      id: map['id']! as String,
      endpointId: map['endpoint_id']! as String,
      modelId: map['model_id']! as String,
      displayName: map['display_name']! as String,
      isManual: (map['is_manual'] as int? ?? 0) != 0,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        map['created_at']! as int,
        isUtc: true,
      ),
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is ModelEntry &&
            other.id == id &&
            other.endpointId == endpointId &&
            other.modelId == modelId &&
            other.displayName == displayName &&
            other.isManual == isManual &&
            other.createdAt == createdAt;
  }

  @override
  int get hashCode =>
      Object.hash(id, endpointId, modelId, displayName, isManual, createdAt);
}
