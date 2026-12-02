import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../core/interfaces/interfaces.dart';
import '../../core/models/models.dart';
import 'method_channel_media_bridge.dart';

/// Copies picked PDFs into local attachment storage and extracts readable text
/// and page count via [NativeMediaBridge].
class PdfProcessor {
  PdfProcessor({
    required this._storage,
    required this._nativeBridge,
    String Function()? idGenerator,
    DateTime Function()? nowProvider,
    this._maxPages = defaultMaxPages,
    this._maxChars = defaultMaxChars,
  })  : _idGenerator = idGenerator ?? const Uuid().v4,
        _nowProvider = nowProvider ?? _defaultUtcNow;

  static const int defaultMaxPages = 60;
  static const int defaultMaxChars = 60000;

  final AttachmentStorage _storage;
  final NativeMediaBridge _nativeBridge;
  final String Function() _idGenerator;
  final DateTime Function() _nowProvider;
  final int _maxPages;
  final int _maxChars;

  static DateTime _defaultUtcNow() => DateTime.now().toUtc();

  Future<ChatAttachment> process({
    required String sourcePath,
    required String messageId,
    String? originalFileName,
  }) async {
    final sourceFile = File(sourcePath);
    if (!await sourceFile.exists()) {
      throw MediaProcessingException('PDF file does not exist: $sourcePath');
    }

    final attachmentId = _idGenerator();
    try {
      final copiedPath = await _storage.copyFileToAttachmentDir(
        attachmentId,
        sourcePath,
        'document.pdf',
      );
      final fileSizeBytes = await File(copiedPath).length();

      final extraction = await _nativeBridge.extractPdfText(
        filePath: copiedPath,
        maxPages: _maxPages,
        maxChars: _maxChars,
      );

      final extractedText = _formatExtractedText(extraction);
      final displayName = _normalizePdfFileName(
        originalFileName ?? p.basename(sourcePath),
      );

      return ChatAttachment(
        id: attachmentId,
        messageId: messageId,
        type: AttachmentType.pdf,
        fileName: displayName,
        mimeType: 'application/pdf',
        filePath: copiedPath,
        fileSizeBytes: fileSizeBytes,
        extractedText: extractedText,
        pageCount: extraction.pageCount,
        createdAt: _nowProvider(),
      );
    } catch (e) {
      await _storage.deleteAttachmentDir(attachmentId);
      if (e is MediaProcessingException) rethrow;
      throw MediaProcessingException('Failed to process PDF: $e', e);
    }
  }

  static String _formatExtractedText(PdfExtractionResult extraction) {
    final cleaned = extraction.text.trim();
    if (cleaned.isEmpty) {
      final pageInfo = extraction.pageCount > 0
          ? ' (${extraction.pageCount} page${extraction.pageCount == 1 ? '' : 's'})'
          : '';
      return '[No extractable text found in this PDF$pageInfo. '
          'It may be a scanned or image-only document.]';
    }
    if (extraction.truncated) {
      return '$cleaned\n\n[PDF text truncated to fit context limit '
          '(${extraction.pageCount} total pages).]';
    }
    return cleaned;
  }

  static String _normalizePdfFileName(String rawName) {
    final trimmed = p.basename(rawName.trim());
    if (trimmed.isEmpty) return 'document.pdf';
    return trimmed.toLowerCase().endsWith('.pdf') ? trimmed : '$trimmed.pdf';
  }
}
