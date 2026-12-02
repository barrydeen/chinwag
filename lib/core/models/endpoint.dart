import 'package:flutter/foundation.dart';

const Object _unset = Object();

/// Configuration for a custom OpenAI-compatible API endpoint.
@immutable
class EndpointConfig {
  const EndpointConfig({
    required this.id,
    required this.name,
    required this.baseUrl,
    this.apiKey,
    this.isDefault = false,
    this.supportsStreamOptions,
    this.supportsTools,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String baseUrl;
  final String? apiKey;
  final bool isDefault;

  /// Cached endpoint capability: `null` = unknown, `true` = supported,
  /// `false` = server rejected `stream_options`.
  final bool? supportsStreamOptions;

  /// Cached endpoint capability: `null` = unknown, `true` = supported,
  /// `false` = server rejected `tools`.
  final bool? supportsTools;

  final DateTime createdAt;
  final DateTime updatedAt;

  /// Returns [baseUrl] trimmed and without any trailing slashes.
  String get normalizedBaseUrl {
    var trimmed = baseUrl.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  /// Whether a non-empty API key is configured for this endpoint.
  bool get hasApiKey => apiKey != null && apiKey!.trim().isNotEmpty;

  EndpointConfig copyWith({
    String? id,
    String? name,
    String? baseUrl,
    Object? apiKey = _unset,
    bool? isDefault,
    Object? supportsStreamOptions = _unset,
    Object? supportsTools = _unset,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return EndpointConfig(
      id: id ?? this.id,
      name: name ?? this.name,
      baseUrl: baseUrl ?? this.baseUrl,
      apiKey: identical(apiKey, _unset) ? this.apiKey : apiKey as String?,
      isDefault: isDefault ?? this.isDefault,
      supportsStreamOptions: identical(supportsStreamOptions, _unset)
          ? this.supportsStreamOptions
          : supportsStreamOptions as bool?,
      supportsTools: identical(supportsTools, _unset)
          ? this.supportsTools
          : supportsTools as bool?,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toMap() {
    return <String, Object?>{
      'id': id,
      'name': name,
      'base_url': normalizedBaseUrl,
      'api_key': apiKey,
      'is_default': isDefault ? 1 : 0,
      'supports_stream_options': supportsStreamOptions == null
          ? null
          : (supportsStreamOptions! ? 1 : 0),
      'supports_tools':
          supportsTools == null ? null : (supportsTools! ? 1 : 0),
      'created_at': createdAt.toUtc().millisecondsSinceEpoch,
      'updated_at': updatedAt.toUtc().millisecondsSinceEpoch,
    };
  }

  factory EndpointConfig.fromMap(Map<String, Object?> map) {
    final streamOptRaw = map['supports_stream_options'] as int?;
    final toolsRaw = map['supports_tools'] as int?;
    return EndpointConfig(
      id: map['id']! as String,
      name: map['name']! as String,
      baseUrl: map['base_url']! as String,
      apiKey: map['api_key'] as String?,
      isDefault: (map['is_default'] as int? ?? 0) != 0,
      supportsStreamOptions:
          streamOptRaw == null ? null : streamOptRaw != 0,
      supportsTools: toolsRaw == null ? null : toolsRaw != 0,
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
        other is EndpointConfig &&
            other.id == id &&
            other.name == name &&
            other.baseUrl == baseUrl &&
            other.apiKey == apiKey &&
            other.isDefault == isDefault &&
            other.supportsStreamOptions == supportsStreamOptions &&
            other.supportsTools == supportsTools &&
            other.createdAt == createdAt &&
            other.updatedAt == updatedAt;
  }

  @override
  int get hashCode => Object.hash(
        id,
        name,
        baseUrl,
        apiKey,
        isDefault,
        supportsStreamOptions,
        supportsTools,
        createdAt,
        updatedAt,
      );
}
