import 'package:flutter/foundation.dart';

import '../models/models.dart';

/// Result returned by on-device PDF text extraction.
@immutable
class PdfExtractionResult {
  const PdfExtractionResult({
    required this.text,
    required this.pageCount,
    this.truncated = false,
  });

  final String text;
  final int pageCount;
  final bool truncated;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is PdfExtractionResult &&
            other.text == text &&
            other.pageCount == pageCount &&
            other.truncated == truncated;
  }

  @override
  int get hashCode => Object.hash(text, pageCount, truncated);
}

/// Result returned by on-device video thumbnail and keyframe extraction.
@immutable
class VideoExtractionResult {
  const VideoExtractionResult({
    required this.durationMs,
    required this.width,
    required this.height,
    required this.thumbnailPath,
    required this.framePaths,
  });

  final int durationMs;
  final int width;
  final int height;
  final String thumbnailPath;
  final List<String> framePaths;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is VideoExtractionResult &&
            other.durationMs == durationMs &&
            other.width == width &&
            other.height == height &&
            other.thumbnailPath == thumbnailPath &&
            listEquals(other.framePaths, framePaths);
  }

  @override
  int get hashCode => Object.hash(
        durationMs,
        width,
        height,
        thumbnailPath,
        Object.hashAll(framePaths),
      );
}

/// Platform channel abstraction for Android native PDF & video processing.
abstract interface class NativeMediaBridge {
  static const String channelName = 'app.media_bridge';

  Future<PdfExtractionResult> extractPdfText({
    required String filePath,
    int maxPages = 60,
    int maxChars = 60000,
  });

  Future<VideoExtractionResult> extractVideoFrames({
    required String filePath,
    required String outputDir,
    int maxFrames = 6,
    int maxDimension = 768,
    int jpegQuality = 78,
  });
}

/// Manages local on-device storage directories for chat attachments.
abstract interface class AttachmentStorage {
  Future<String> createAttachmentDir(String attachmentId);

  Future<String> copyFileToAttachmentDir(
    String attachmentId,
    String sourcePath,
    String targetFileName,
  );

  Future<void> deleteAttachmentDir(String attachmentId);

  Future<void> deleteAttachmentFiles(List<String> paths);
}

/// Processes picked images, PDFs, and videos into locally stored [ChatAttachment]s.
abstract interface class MediaProcessor {
  Future<ChatAttachment> processImage({
    required String sourcePath,
    required String messageId,
    required AppSettings settings,
    String? originalFileName,
  });

  Future<ChatAttachment> processPdf({
    required String sourcePath,
    required String messageId,
    String? originalFileName,
  });

  Future<ChatAttachment> processVideo({
    required String sourcePath,
    required String messageId,
    required AppSettings settings,
    String? originalFileName,
    bool? sendRawVideo,
  });
}
