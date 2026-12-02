import 'package:flutter/foundation.dart';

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
  });

  static const AppSettings defaults = AppSettings();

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

  AppSettings copyWith({
    AppThemeMode? themeMode,
    String? searxngBaseUrl,
    bool? defaultToolsEnabled,
    int? imageMaxDimension,
    int? imageJpegQuality,
    int? videoMaxFrames,
    bool? videoSendRawDefault,
    String? defaultSystemPrompt,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      searxngBaseUrl: searxngBaseUrl ?? this.searxngBaseUrl,
      defaultToolsEnabled: defaultToolsEnabled ?? this.defaultToolsEnabled,
      imageMaxDimension: imageMaxDimension ?? this.imageMaxDimension,
      imageJpegQuality: imageJpegQuality ?? this.imageJpegQuality,
      videoMaxFrames: videoMaxFrames ?? this.videoMaxFrames,
      videoSendRawDefault: videoSendRawDefault ?? this.videoSendRawDefault,
      defaultSystemPrompt: defaultSystemPrompt ?? this.defaultSystemPrompt,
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
    };
  }

  factory AppSettings.fromKeyValueMap(Map<String, String> values) {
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
            other.defaultSystemPrompt == defaultSystemPrompt;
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
      );
}
