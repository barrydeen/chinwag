import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../core/interfaces/interfaces.dart';
import '../../core/models/models.dart';
import 'method_channel_media_bridge.dart';

/// Copies picked videos into local attachment storage, extracts duration,
/// dimensions, thumbnail, and evenly-spaced JPEG keyframes via
/// [NativeMediaBridge], and enforces the 25MB raw-video payload guard.
class VideoProcessor {
  VideoProcessor({
    required this._storage,
    required this._nativeBridge,
    String Function()? idGenerator,
    DateTime Function()? nowProvider,
    this._maxFrameDimension = defaultMaxFrameDimension,
    this._frameJpegQuality = defaultFrameJpegQuality,
  }) : _idGenerator = idGenerator ?? const Uuid().v4,
       _nowProvider = nowProvider ?? _defaultUtcNow;

  /// Hard cap (25 MiB) for allowing raw base64 `video_url` uploads.
  static const int maxRawVideoBytes = 25 * 1024 * 1024;
  static const int defaultMaxFrameDimension = 768;
  static const int defaultFrameJpegQuality = 78;

  final AttachmentStorage _storage;
  final NativeMediaBridge _nativeBridge;
  final String Function() _idGenerator;
  final DateTime Function() _nowProvider;
  final int _maxFrameDimension;
  final int _frameJpegQuality;

  static DateTime _defaultUtcNow() => DateTime.now().toUtc();

  Future<ChatAttachment> process({
    required String sourcePath,
    required String messageId,
    required AppSettings settings,
    String? originalFileName,
    bool? sendRawVideo,
  }) async {
    final sourceFile = File(sourcePath);
    if (!await sourceFile.exists()) {
      throw MediaProcessingException('Video file does not exist: $sourcePath');
    }

    final displayName = _normalizeVideoFileName(
      originalFileName ?? p.basename(sourcePath),
    );
    final ext = _safeVideoExtension(displayName, sourcePath);
    final mimeType = mimeTypeForExtension(ext);
    final attachmentId = _idGenerator();

    try {
      final copiedPath = await _storage.copyFileToAttachmentDir(
        attachmentId,
        sourcePath,
        'video$ext',
      );
      final fileSizeBytes = await File(copiedPath).length();
      final outputDir = p.dirname(copiedPath);

      final maxFrames = settings.videoMaxFrames.clamp(1, 24);
      final extraction = await _nativeBridge.extractVideoFrames(
        filePath: copiedPath,
        outputDir: outputDir,
        maxFrames: maxFrames,
        maxDimension: _maxFrameDimension,
        jpegQuality: _frameJpegQuality,
      );

      final requestedRaw = sendRawVideo ?? settings.videoSendRawDefault;
      final allowRaw = requestedRaw && fileSizeBytes <= maxRawVideoBytes;

      return ChatAttachment(
        id: attachmentId,
        messageId: messageId,
        type: AttachmentType.video,
        fileName: displayName,
        mimeType: mimeType,
        filePath: copiedPath,
        fileSizeBytes: fileSizeBytes,
        thumbnailPath: extraction.thumbnailPath.isNotEmpty
            ? extraction.thumbnailPath
            : null,
        durationMs: extraction.durationMs,
        framePaths: List<String>.unmodifiable(extraction.framePaths),
        sendRawVideo: allowRaw,
        width: extraction.width > 0 ? extraction.width : null,
        height: extraction.height > 0 ? extraction.height : null,
        createdAt: _nowProvider(),
      );
    } catch (e) {
      await _storage.deleteAttachmentDir(attachmentId);
      if (e is MediaProcessingException) rethrow;
      throw MediaProcessingException('Failed to process video: $e', e);
    }
  }

  /// Resolves a standard MIME type from a video file extension.
  static String mimeTypeForExtension(String extension) {
    switch (extension.toLowerCase()) {
      case '.webm':
        return 'video/webm';
      case '.mov':
        return 'video/quicktime';
      case '.mkv':
        return 'video/x-matroska';
      case '.3gp':
        return 'video/3gpp';
      case '.avi':
        return 'video/x-msvideo';
      case '.mp4':
      case '.m4v':
      default:
        return 'video/mp4';
    }
  }

  static String _safeVideoExtension(String fileName, String sourcePath) {
    final extFromName = p.extension(fileName).toLowerCase();
    if (extFromName.isNotEmpty && extFromName.length <= 6) {
      return extFromName;
    }
    final extFromPath = p.extension(sourcePath).toLowerCase();
    if (extFromPath.isNotEmpty && extFromPath.length <= 6) {
      return extFromPath;
    }
    return '.mp4';
  }

  static String _normalizeVideoFileName(String rawName) {
    final trimmed = p.basename(rawName.trim());
    if (trimmed.isEmpty) return 'video.mp4';
    return trimmed;
  }
}
