import '../../core/interfaces/interfaces.dart';
import '../../core/models/models.dart';
import 'image_processor.dart';
import 'local_attachment_storage.dart';
import 'method_channel_media_bridge.dart';
import 'pdf_processor.dart';
import 'video_processor.dart';

/// Concrete [MediaProcessor] dispatching image, PDF, and video processing to
/// dedicated processors backed by [AttachmentStorage] and [NativeMediaBridge].
class MediaProcessorImpl implements MediaProcessor {
  MediaProcessorImpl({
    AttachmentStorage? storage,
    NativeMediaBridge? nativeBridge,
    ImageProcessor? imageProcessor,
    PdfProcessor? pdfProcessor,
    VideoProcessor? videoProcessor,
  }) : _storage = storage ?? LocalAttachmentStorage(),
       _nativeBridge = nativeBridge ?? MethodChannelMediaBridge() {
    _imageProcessor = imageProcessor ?? ImageProcessor(storage: _storage);
    _pdfProcessor = pdfProcessor ??
        PdfProcessor(
          storage: _storage,
          nativeBridge: _nativeBridge,
        );
    _videoProcessor = videoProcessor ??
        VideoProcessor(
          storage: _storage,
          nativeBridge: _nativeBridge,
        );
  }

  final AttachmentStorage _storage;
  final NativeMediaBridge _nativeBridge;
  late final ImageProcessor _imageProcessor;
  late final PdfProcessor _pdfProcessor;
  late final VideoProcessor _videoProcessor;

  /// Dispatches processing by [AttachmentType].
  Future<ChatAttachment> process({
    required AttachmentType type,
    required String sourcePath,
    required String messageId,
    required AppSettings settings,
    String? originalFileName,
    bool? sendRawVideo,
  }) {
    switch (type) {
      case AttachmentType.image:
        return processImage(
          sourcePath: sourcePath,
          messageId: messageId,
          settings: settings,
          originalFileName: originalFileName,
        );
      case AttachmentType.pdf:
        return processPdf(
          sourcePath: sourcePath,
          messageId: messageId,
          originalFileName: originalFileName,
        );
      case AttachmentType.video:
        return processVideo(
          sourcePath: sourcePath,
          messageId: messageId,
          settings: settings,
          originalFileName: originalFileName,
          sendRawVideo: sendRawVideo,
        );
    }
  }

  @override
  Future<ChatAttachment> processImage({
    required String sourcePath,
    required String messageId,
    required AppSettings settings,
    String? originalFileName,
  }) {
    return _imageProcessor.process(
      sourcePath: sourcePath,
      messageId: messageId,
      settings: settings,
      originalFileName: originalFileName,
    );
  }

  @override
  Future<ChatAttachment> processPdf({
    required String sourcePath,
    required String messageId,
    String? originalFileName,
  }) {
    return _pdfProcessor.process(
      sourcePath: sourcePath,
      messageId: messageId,
      originalFileName: originalFileName,
    );
  }

  @override
  Future<ChatAttachment> processVideo({
    required String sourcePath,
    required String messageId,
    required AppSettings settings,
    String? originalFileName,
    bool? sendRawVideo,
  }) {
    return _videoProcessor.process(
      sourcePath: sourcePath,
      messageId: messageId,
      settings: settings,
      originalFileName: originalFileName,
      sendRawVideo: sendRawVideo,
    );
  }
}
