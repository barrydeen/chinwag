import 'package:flutter/foundation.dart';

const Object _unset = Object();

/// User-selectable color theme preference.
enum AppThemeMode {
  system('system'),
  light('light'),
  dark('dark');

  const AppThemeMode(this.dbValue);

  final String dbValue;

  static AppThemeMode fromDbValue(String value) {
    return AppThemeMode.values.firstWhere(
      (mode) => mode.dbValue == value,
      orElse: () => AppThemeMode.system,
    );
  }
}

/// Application settings stored in SQLite `app_settings`.
@immutable
class AppSettings {
  const AppSettings({
    this.themeMode = AppThemeMode.system,
    this.searxngBaseUrl = '',
    this.defaultToolsEnabled = true,
    this.imageMaxDimension = 1536,
    this.imageJpegQuality = 82,
    this.videoMaxFrames = 6,
    this.videoSendRawDefault = false,
    this.defaultSystemPrompt = '',
    this.auxEndpointId,
    this.auxModelId,
    this.memoryEnabled = true,
    this.memoryMaxChars = defaultMemoryMaxChars,
    this.followUpsEnabled = true,
  });

  static const AppSettings defaults = AppSettings();
  static const int minMemoryMaxChars = 200;
  static const int maxMemoryMaxChars = 50000;
  static const int defaultMemoryMaxChars = 2000;

  static int clampMemoryMaxChars(int value) {
    if (value < minMemoryMaxChars) return minMemoryMaxChars;
    if (value > maxMemoryMaxChars) return maxMemoryMaxChars;
    return value;
  }

  final AppThemeMode themeMode;

  /// Optional SearXNG instance URL (e.g. `https://search.example.com`).
  /// When empty, built-in DuckDuckGo HTML/Lite search is used.
  final String searxngBaseUrl;

  final bool defaultToolsEnabled;
  final int imageMaxDimension;
  final int imageJpegQuality;
  final int videoMaxFrames;
  final bool videoSendRawDefault;
  final String defaultSystemPrompt;

  /// Optional auxiliary endpoint ID used for chat titles, follow-ups, and memory.
  final String? auxEndpointId;

  /// Optional auxiliary model ID used with [auxEndpointId].
  final String? auxModelId;

  /// Whether selective local user memory is enabled.
  final bool memoryEnabled;

  /// Maximum character budget for the local user memory document (`200..50000`).
  final int memoryMaxChars;

  /// Whether 3 follow-up question suggestions are generated after each turn.
  final bool followUpsEnabled;

  /// Whether a dedicated auxiliary model is configured.
  bool get hasAuxModel {
    final ep = auxEndpointId?.trim();
    final model = auxModelId?.trim();
    return ep != null && ep.isNotEmpty && model != null && model.isNotEmpty;
  }

  AppSettings copyWith({
    AppThemeMode? themeMode,
    String? searxngBaseUrl,
    bool? defaultToolsEnabled,
    int? imageMaxDimension,
    int? imageJpegQuality,
    int? videoMaxFrames,
    bool? videoSendRawDefault,
    String? defaultSystemPrompt,
    Object? auxEndpointId = _unset,
    Object? auxModelId = _unset,
    bool clearAuxModel = false,
    bool? memoryEnabled,
    int? memoryMaxChars,
    bool? followUpsEnabled,
  }) {
    final resolvedAuxEndpointId = clearAuxModel
        ? null
        : (identical(auxEndpointId, _unset)
            ? this.auxEndpointId
            : auxEndpointId as String?);
    final resolvedAuxModelId = clearAuxModel
        ? null
        : (identical(auxModelId, _unset)
            ? this.auxModelId
            : auxModelId as String?);

    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      searxngBaseUrl: searxngBaseUrl ?? this.searxngBaseUrl,
      defaultToolsEnabled: defaultToolsEnabled ?? this.defaultToolsEnabled,
      imageMaxDimension: imageMaxDimension ?? this.imageMaxDimension,
      imageJpegQuality: imageJpegQuality ?? this.imageJpegQuality,
      videoMaxFrames: videoMaxFrames ?? this.videoMaxFrames,
      videoSendRawDefault: videoSendRawDefault ?? this.videoSendRawDefault,
      defaultSystemPrompt: defaultSystemPrompt ?? this.defaultSystemPrompt,
      auxEndpointId: resolvedAuxEndpointId,
      auxModelId: resolvedAuxModelId,
      memoryEnabled: memoryEnabled ?? this.memoryEnabled,
      memoryMaxChars: memoryMaxChars != null
          ? clampMemoryMaxChars(memoryMaxChars)
          : this.memoryMaxChars,
      followUpsEnabled: followUpsEnabled ?? this.followUpsEnabled,
    );
  }

  Map<String, String> toKeyValueMap() {
    return <String, String>{
      'theme_mode': themeMode.dbValue,
      'searxng_base_url': searxngBaseUrl.trim(),
      'default_tools_enabled': defaultToolsEnabled ? 'true' : 'false',
      'image_max_dimension': imageMaxDimension.toString(),
      'image_jpeg_quality': imageJpegQuality.toString(),
      'video_max_frames': videoMaxFrames.toString(),
      'video_send_raw_default': videoSendRawDefault ? 'true' : 'false',
      'default_system_prompt': defaultSystemPrompt,
      'aux_endpoint_id': auxEndpointId?.trim() ?? '',
      'aux_model_id': auxModelId?.trim() ?? '',
      'memory_enabled': memoryEnabled ? 'true' : 'false',
      'memory_max_chars': clampMemoryMaxChars(memoryMaxChars).toString(),
      'follow_ups_enabled': followUpsEnabled ? 'true' : 'false',
    };
  }

  factory AppSettings.fromKeyValueMap(Map<String, String> values) {
    String? nonEmptyOrNull(String? raw) {
      final trimmed = raw?.trim();
      if (trimmed == null || trimmed.isEmpty) {
        return null;
      }
      return trimmed;
    }

    return AppSettings(
      themeMode: AppThemeMode.fromDbValue(values['theme_mode'] ?? 'system'),
      searxngBaseUrl: values['searxng_base_url'] ?? '',
      defaultToolsEnabled:
          (values['default_tools_enabled'] ?? 'true') == 'true',
      imageMaxDimension:
          int.tryParse(values['image_max_dimension'] ?? '') ?? 1536,
      imageJpegQuality:
          int.tryParse(values['image_jpeg_quality'] ?? '') ?? 82,
      videoMaxFrames: int.tryParse(values['video_max_frames'] ?? '') ?? 6,
      videoSendRawDefault:
          (values['video_send_raw_default'] ?? 'false') == 'true',
      defaultSystemPrompt: values['default_system_prompt'] ?? '',
      auxEndpointId: nonEmptyOrNull(values['aux_endpoint_id']),
      auxModelId: nonEmptyOrNull(values['aux_model_id']),
      memoryEnabled: (values['memory_enabled'] ?? 'true') == 'true',
      memoryMaxChars: clampMemoryMaxChars(
        int.tryParse(values['memory_max_chars'] ?? '') ?? defaultMemoryMaxChars,
      ),
      followUpsEnabled: (values['follow_ups_enabled'] ?? 'true') == 'true',
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is AppSettings &&
            other.themeMode == themeMode &&
            other.searxngBaseUrl == searxngBaseUrl &&
            other.defaultToolsEnabled == defaultToolsEnabled &&
            other.imageMaxDimension == imageMaxDimension &&
            other.imageJpegQuality == imageJpegQuality &&
            other.videoMaxFrames == videoMaxFrames &&
            other.videoSendRawDefault == videoSendRawDefault &&
            other.defaultSystemPrompt == defaultSystemPrompt &&
            other.auxEndpointId == auxEndpointId &&
            other.auxModelId == auxModelId &&
            other.memoryEnabled == memoryEnabled &&
            other.memoryMaxChars == memoryMaxChars &&
            other.followUpsEnabled == followUpsEnabled;
  }

  @override
  int get hashCode => Object.hash(
        themeMode,
        searxngBaseUrl,
        defaultToolsEnabled,
        imageMaxDimension,
        imageJpegQuality,
        videoMaxFrames,
        videoSendRawDefault,
        defaultSystemPrompt,
        auxEndpointId,
        auxModelId,
        memoryEnabled,
        memoryMaxChars,
        followUpsEnabled,
      );
}
