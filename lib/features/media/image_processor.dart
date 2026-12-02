import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../core/interfaces/interfaces.dart';
import '../../core/models/models.dart';
import 'method_channel_media_bridge.dart';

class _ProcessedImageBytes {
  const _ProcessedImageBytes({
    required this.mainJpegBytes,
    required this.thumbnailJpegBytes,
    required this.width,
    required this.height,
  });

  final Uint8List mainJpegBytes;
  final Uint8List thumbnailJpegBytes;
  final int width;
  final int height;
}

/// Processes picked images off the UI isolate using pure-Dart `package:image`:
/// bakes EXIF orientation, downscales long edge, encodes JPEG, and creates a
/// crisp 320px thumbnail.
class ImageProcessor {
  ImageProcessor({
    required this._storage,
    String Function()? idGenerator,
    DateTime Function()? nowProvider,
    this._thumbnailMaxDimension = defaultThumbnailMaxDimension,
    this._thumbnailJpegQuality = defaultThumbnailJpegQuality,
  }) : _idGenerator = idGenerator ?? const Uuid().v4,
       _nowProvider = nowProvider ?? _defaultUtcNow;

  static const int defaultThumbnailMaxDimension = 320;
  static const int defaultThumbnailJpegQuality = 78;

  final AttachmentStorage _storage;
  final String Function() _idGenerator;
  final DateTime Function() _nowProvider;
  final int _thumbnailMaxDimension;
  final int _thumbnailJpegQuality;

  static DateTime _defaultUtcNow() => DateTime.now().toUtc();

  Future<ChatAttachment> process({
    required String sourcePath,
    required String messageId,
    required AppSettings settings,
    String? originalFileName,
  }) async {
    final sourceFile = File(sourcePath);
    if (!await sourceFile.exists()) {
      throw MediaProcessingException('Image file does not exist: $sourcePath');
    }

    final rawBytes = await sourceFile.readAsBytes();
    final maxDim = settings.imageMaxDimension.clamp(256, 4096);
    final jpegQuality = settings.imageJpegQuality.clamp(30, 100);
    final thumbMaxDim = _thumbnailMaxDimension.clamp(64, 1024);
    final thumbQuality = _thumbnailJpegQuality.clamp(30, 100);

    final processed = await Isolate.run<_ProcessedImageBytes>(
      () => _processImageBytes(
        rawBytes: rawBytes,
        maxDimension: maxDim,
        jpegQuality: jpegQuality,
        thumbnailMaxDimension: thumbMaxDim,
        thumbnailJpegQuality: thumbQuality,
      ),
    );

    final attachmentId = _idGenerator();
    final attachmentDir = await _storage.createAttachmentDir(attachmentId);
    final mainPath = p.join(attachmentDir, 'image.jpg');
    final thumbPath = p.join(attachmentDir, 'thumbnail.jpg');

    try {
      await File(mainPath).writeAsBytes(processed.mainJpegBytes, flush: true);
      await File(
        thumbPath,
      ).writeAsBytes(processed.thumbnailJpegBytes, flush: true);
    } catch (e) {
      await _storage.deleteAttachmentDir(attachmentId);
      throw MediaProcessingException(
        'Failed to persist processed image: $e',
        e,
      );
    }

    final displayName = _normalizeJpegFileName(
      originalFileName ?? p.basename(sourcePath),
    );

    return ChatAttachment(
      id: attachmentId,
      messageId: messageId,
      type: AttachmentType.image,
      fileName: displayName,
      mimeType: 'image/jpeg',
      filePath: mainPath,
      fileSizeBytes: processed.mainJpegBytes.length,
      thumbnailPath: thumbPath,
      width: processed.width,
      height: processed.height,
      createdAt: _nowProvider(),
    );
  }

  static _ProcessedImageBytes _processImageBytes({
    required Uint8List rawBytes,
    required int maxDimension,
    required int jpegQuality,
    required int thumbnailMaxDimension,
    required int thumbnailJpegQuality,
  }) {
    final decoded = img.decodeImage(rawBytes);
    if (decoded == null) {
      throw const MediaProcessingException(
        'Could not decode image. The file may be corrupted or in an unsupported format.',
      );
    }

    final oriented = img.bakeOrientation(decoded);
    final mainImage = _resizeLongEdge(oriented, maxDimension);
    final mainJpeg = img.encodeJpg(mainImage, quality: jpegQuality);

    final thumbImage = _resizeLongEdge(mainImage, thumbnailMaxDimension);
    final thumbJpeg = img.encodeJpg(thumbImage, quality: thumbnailJpegQuality);

    return _ProcessedImageBytes(
      mainJpegBytes: mainJpeg,
      thumbnailJpegBytes: thumbJpeg,
      width: mainImage.width,
      height: mainImage.height,
    );
  }

  static img.Image _resizeLongEdge(img.Image source, int maxDimension) {
    final longest = math.max(source.width, source.height);
    if (longest <= maxDimension || longest <= 0) {
      return source;
    }
    if (source.width >= source.height) {
      return img.copyResize(
        source,
        width: maxDimension,
        interpolation: img.Interpolation.average,
      );
    }
    return img.copyResize(
      source,
      height: maxDimension,
      interpolation: img.Interpolation.average,
    );
  }

  static String _normalizeJpegFileName(String rawName) {
    final trimmed = p.basename(rawName.trim());
    if (trimmed.isEmpty) return 'image.jpg';
    final stem = p.basenameWithoutExtension(trimmed);
    if (stem.isEmpty) return 'image.jpg';
    return '$stem.jpg';
  }
}
