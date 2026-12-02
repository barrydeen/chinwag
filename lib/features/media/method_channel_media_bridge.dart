import 'package:flutter/services.dart';

import '../../core/interfaces/interfaces.dart';

/// Exception thrown when local or native media processing fails.
class MediaProcessingException implements Exception {
  const MediaProcessingException(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() => 'MediaProcessingException: $message';
}

/// Flutter [MethodChannel] implementation of [NativeMediaBridge] communicating
/// with Android's `MediaBridge.kt` on channel `'app.media_bridge'`.
class MethodChannelMediaBridge implements NativeMediaBridge {
  MethodChannelMediaBridge({
    MethodChannel? channel,
  }) : _channel = channel ?? const MethodChannel(NativeMediaBridge.channelName);

  final MethodChannel _channel;

  @override
  Future<PdfExtractionResult> extractPdfText({
    required String filePath,
    int maxPages = 60,
    int maxChars = 60000,
  }) async {
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'extractPdfText',
        <String, Object?>{
          'filePath': filePath,
          'maxPages': maxPages,
          'maxChars': maxChars,
        },
      );
      if (result == null) {
        throw const MediaProcessingException(
          'Native PDF extraction returned an empty response.',
        );
      }

      final text = (result['text'] as String?) ?? '';
      final rawPageCount = result['pageCount'];
      final pageCount = rawPageCount is int
          ? rawPageCount
          : (rawPageCount is num ? rawPageCount.toInt() : 0);
      final truncated = result['truncated'] == true;

      return PdfExtractionResult(
        text: text,
        pageCount: pageCount,
        truncated: truncated,
      );
    } on MediaProcessingException {
      rethrow;
    } on PlatformException catch (e) {
      throw MediaProcessingException(
        e.message ?? 'Native PDF extraction failed (${e.code}).',
        e,
      );
    } on MissingPluginException catch (e) {
      throw MediaProcessingException(
        'PDF extraction is unavailable on this platform.',
        e,
      );
    }
  }

  @override
  Future<VideoExtractionResult> extractVideoFrames({
    required String filePath,
    required String outputDir,
    int maxFrames = 6,
    int maxDimension = 768,
    int jpegQuality = 78,
  }) async {
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'extractVideoFrames',
        <String, Object?>{
          'filePath': filePath,
          'outputDir': outputDir,
          'maxFrames': maxFrames,
          'maxDimension': maxDimension,
          'jpegQuality': jpegQuality,
        },
      );
      if (result == null) {
        throw const MediaProcessingException(
          'Native video frame extraction returned an empty response.',
        );
      }

      final durationMs = _asInt(result['durationMs']);
      final width = _asInt(result['width']);
      final height = _asInt(result['height']);
      final thumbnailPath = (result['thumbnailPath'] as String?) ?? '';
      final rawFrames = result['framePaths'];
      final framePaths = rawFrames is List
          ? List<String>.unmodifiable(rawFrames.whereType<String>())
          : const <String>[];

      return VideoExtractionResult(
        durationMs: durationMs,
        width: width,
        height: height,
        thumbnailPath: thumbnailPath,
        framePaths: framePaths,
      );
    } on MediaProcessingException {
      rethrow;
    } on PlatformException catch (e) {
      throw MediaProcessingException(
        e.message ?? 'Native video extraction failed (${e.code}).',
        e,
      );
    } on MissingPluginException catch (e) {
      throw MediaProcessingException(
        'Video frame extraction is unavailable on this platform.',
        e,
      );
    }
  }

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return 0;
  }
}
