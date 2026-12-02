import 'dart:io';

import 'package:chinwag/core/interfaces/interfaces.dart';
import 'package:chinwag/core/models/models.dart';
import 'package:chinwag/features/media/media.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

class _FakeNativeMediaBridge implements NativeMediaBridge {
  PdfExtractionResult pdfResult = const PdfExtractionResult(
    text: 'Sample extracted PDF text from page 1.',
    pageCount: 2,
    truncated: false,
  );

  VideoExtractionResult Function(String outputDir)? videoResultBuilder;

  Object? pdfError;
  Object? videoError;

  String? lastPdfPath;
  String? lastVideoPath;
  int? lastVideoMaxFrames;

  @override
  Future<PdfExtractionResult> extractPdfText({
    required String filePath,
    int maxPages = 60,
    int maxChars = 60000,
  }) async {
    lastPdfPath = filePath;
    if (pdfError != null) throw pdfError!;
    return pdfResult;
  }

  @override
  Future<VideoExtractionResult> extractVideoFrames({
    required String filePath,
    required String outputDir,
    int maxFrames = 6,
    int maxDimension = 768,
    int jpegQuality = 78,
  }) async {
    lastVideoPath = filePath;
    lastVideoMaxFrames = maxFrames;
    if (videoError != null) throw videoError!;
    if (videoResultBuilder != null) {
      return videoResultBuilder!(outputDir);
    }
    final thumbPath = p.join(outputDir, 'thumbnail.jpg');
    final frame0 = p.join(outputDir, 'frame_00.jpg');
    final frame1 = p.join(outputDir, 'frame_01.jpg');
    await File(thumbPath).writeAsBytes(<int>[0xFF, 0xD8, 0xFF, 0xD9]);
    await File(frame0).writeAsBytes(<int>[0xFF, 0xD8, 0xFF, 0xD9]);
    await File(frame1).writeAsBytes(<int>[0xFF, 0xD8, 0xFF, 0xD9]);
    return VideoExtractionResult(
      durationMs: 12500,
      width: 1920,
      height: 1080,
      thumbnailPath: thumbPath,
      framePaths: <String>[frame0, frame1],
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempRoot;
  late Directory appDocsDir;
  late Directory sourceDir;
  late LocalAttachmentStorage storage;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('chinwag_media_test_');
    appDocsDir = await Directory(p.join(tempRoot.path, 'docs')).create();
    sourceDir = await Directory(p.join(tempRoot.path, 'src')).create();
    storage = LocalAttachmentStorage(
      baseDirectoryProvider: () async => appDocsDir,
    );
  });

  tearDown(() async {
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  group('LocalAttachmentStorage', () {
    test(
      'creates sanitized attachment dir, copies file, and cleans up safely',
      () async {
        final srcFile = File(p.join(sourceDir.path, 'notes.txt'));
        await srcFile.writeAsString('hello chinwag');

        final copiedPath = await storage.copyFileToAttachmentDir(
          '../escape/att_01',
          srcFile.path,
          '../evil/document.pdf',
        );

        expect(p.isWithin(appDocsDir.path, copiedPath), isTrue);
        expect(await File(copiedPath).readAsString(), 'hello chinwag');

        await storage.deleteAttachmentFiles(<String>[copiedPath]);
        expect(await File(copiedPath).exists(), isFalse);
        expect(await Directory(p.dirname(copiedPath)).exists(), isFalse);
      },
    );
  });

  group('ImageProcessor', () {
    test(
      'downscales oversized PNG in Isolate.run, encodes JPEG and thumbnail',
      () async {
        final bigImage = img.Image(width: 2400, height: 1200);
        img.fill(bigImage, color: img.ColorRgb8(40, 120, 200));
        final sourcePath = p.join(sourceDir.path, 'landscape_photo.png');
        await File(sourcePath).writeAsBytes(img.encodePng(bigImage));

        final fixedNow = DateTime.utc(2026, 12, 2, 10, 0, 0);
        final processor = ImageProcessor(
          storage: storage,
          idGenerator: () => 'img-att-1',
          nowProvider: () => fixedNow,
        );

        final attachment = await processor.process(
          sourcePath: sourcePath,
          messageId: 'msg-1',
          settings: const AppSettings(
            imageMaxDimension: 1536,
            imageJpegQuality: 85,
          ),
        );

        expect(attachment.id, 'img-att-1');
        expect(attachment.messageId, 'msg-1');
        expect(attachment.type, AttachmentType.image);
        expect(attachment.mimeType, 'image/jpeg');
        expect(attachment.fileName, 'landscape_photo.jpg');
        expect(attachment.width, 1536);
        expect(attachment.height, 768);
        expect(attachment.createdAt, fixedNow);
        expect(await File(attachment.filePath).exists(), isTrue);
        expect(
          attachment.fileSizeBytes,
          await File(attachment.filePath).length(),
        );

        // Verify actual decoded JPEG dimensions and thumbnail dimensions.
        final decodedMain = img.decodeJpg(
          await File(attachment.filePath).readAsBytes(),
        );
        expect(decodedMain, isNotNull);
        expect(decodedMain!.width, 1536);
        expect(decodedMain.height, 768);

        expect(attachment.thumbnailPath, isNotNull);
        final decodedThumb = img.decodeJpg(
          await File(attachment.thumbnailPath!).readAsBytes(),
        );
        expect(decodedThumb, isNotNull);
        expect(decodedThumb!.width, 320);
        expect(decodedThumb.height, 160);
      },
    );

    test('bakes EXIF orientation and does not upscale small images', () async {
      final smallPortrait = img.Image(width: 120, height: 80);
      img.fill(smallPortrait, color: img.ColorRgb8(200, 80, 50));
      // EXIF orientation 6 = Rotate 90 CW -> baked dimensions become 80x120.
      smallPortrait.exif.imageIfd.orientation = 6;
      final sourcePath = p.join(sourceDir.path, 'rotated.jpg');
      await File(sourcePath).writeAsBytes(img.encodeJpg(smallPortrait));

      final processor = ImageProcessor(
        storage: storage,
        idGenerator: () => 'img-att-2',
      );

      final attachment = await processor.process(
        sourcePath: sourcePath,
        messageId: 'msg-2',
        settings: AppSettings.defaults,
      );

      expect(attachment.width, 80);
      expect(attachment.height, 120);
      expect(await File(attachment.filePath).exists(), isTrue);
    });

    test('throws MediaProcessingException for invalid image bytes', () async {
      final badPath = p.join(sourceDir.path, 'broken.png');
      await File(badPath).writeAsString('not an image');

      final processor = ImageProcessor(storage: storage);

      await expectLater(
        () => processor.process(
          sourcePath: badPath,
          messageId: 'msg-3',
          settings: AppSettings.defaults,
        ),
        throwsA(isA<MediaProcessingException>()),
      );
    });
  });

  group('PdfProcessor', () {
    test(
      'copies PDF locally and returns extracted text & page count',
      () async {
        final srcPdf = File(p.join(sourceDir.path, 'spec.pdf'));
        await srcPdf.writeAsBytes(<int>[
          0x25,
          0x50,
          0x44,
          0x46,
          0x2D,
          0x31,
          0x2E,
          0x34,
        ]);

        final fakeBridge = _FakeNativeMediaBridge()
          ..pdfResult = const PdfExtractionResult(
            text: 'Chinwag Specification Document',
            pageCount: 5,
            truncated: true,
          );

        final processor = PdfProcessor(
          storage: storage,
          nativeBridge: fakeBridge,
          idGenerator: () => 'pdf-att-1',
        );

        final attachment = await processor.process(
          sourcePath: srcPdf.path,
          messageId: 'msg-pdf-1',
        );

        expect(attachment.id, 'pdf-att-1');
        expect(attachment.type, AttachmentType.pdf);
        expect(attachment.mimeType, 'application/pdf');
        expect(attachment.fileName, 'spec.pdf');
        expect(attachment.pageCount, 5);
        expect(attachment.fileSizeBytes, 8);
        expect(
          attachment.extractedText,
          contains('Chinwag Specification Document'),
        );
        expect(attachment.extractedText, contains('truncated'));
        expect(fakeBridge.lastPdfPath, attachment.filePath);
        expect(await File(attachment.filePath).exists(), isTrue);
      },
    );

    test(
      'gracefully annotates scanned or empty PDFs with a clear note',
      () async {
        final srcPdf = File(p.join(sourceDir.path, 'scan.pdf'));
        await srcPdf.writeAsBytes(<int>[0x25, 0x50, 0x44, 0x46]);

        final fakeBridge = _FakeNativeMediaBridge()
          ..pdfResult = const PdfExtractionResult(
            text: '   \n  ',
            pageCount: 3,
            truncated: false,
          );

        final processor = PdfProcessor(
          storage: storage,
          nativeBridge: fakeBridge,
          idGenerator: () => 'pdf-att-empty',
        );

        final attachment = await processor.process(
          sourcePath: srcPdf.path,
          messageId: 'msg-pdf-2',
        );

        expect(attachment.pageCount, 3);
        expect(
          attachment.extractedText,
          contains('No extractable text found in this PDF (3 pages)'),
        );
        expect(attachment.extractedText, contains('scanned'));
      },
    );

    test('cleans up copied directory when native extraction throws', () async {
      final srcPdf = File(p.join(sourceDir.path, 'locked.pdf'));
      await srcPdf.writeAsBytes(<int>[0x25, 0x50, 0x44, 0x46]);

      final fakeBridge = _FakeNativeMediaBridge()
        ..pdfError = const MediaProcessingException('Encrypted PDF');

      final processor = PdfProcessor(
        storage: storage,
        nativeBridge: fakeBridge,
        idGenerator: () => 'pdf-att-fail',
      );

      await expectLater(
        () =>
            processor.process(sourcePath: srcPdf.path, messageId: 'msg-pdf-3'),
        throwsA(isA<MediaProcessingException>()),
      );

      final expectedDir = Directory(
        p.join(appDocsDir.path, 'attachments', 'pdf-att-fail'),
      );
      expect(await expectedDir.exists(), isFalse);
    });
  });

  group('VideoProcessor', () {
    test(
      'copies video, extracts thumbnail & keyframes, and allows raw when <= 25MB',
      () async {
        final srcVideo = File(p.join(sourceDir.path, 'clip.mp4'));
        await srcVideo.writeAsBytes(List<int>.filled(4096, 1));

        final fakeBridge = _FakeNativeMediaBridge();
        final processor = VideoProcessor(
          storage: storage,
          nativeBridge: fakeBridge,
          idGenerator: () => 'vid-att-1',
        );

        final attachment = await processor.process(
          sourcePath: srcVideo.path,
          messageId: 'msg-vid-1',
          settings: const AppSettings(videoMaxFrames: 6),
          sendRawVideo: true,
        );

        expect(attachment.id, 'vid-att-1');
        expect(attachment.type, AttachmentType.video);
        expect(attachment.mimeType, 'video/mp4');
        expect(attachment.fileName, 'clip.mp4');
        expect(attachment.fileSizeBytes, 4096);
        expect(attachment.durationMs, 12500);
        expect(attachment.width, 1920);
        expect(attachment.height, 1080);
        expect(attachment.thumbnailPath, isNotNull);
        expect(attachment.framePaths, hasLength(2));
        expect(attachment.sendRawVideo, isTrue);
        expect(fakeBridge.lastVideoMaxFrames, 6);
      },
    );

    test('enforces 25MB raw-video guard for oversized videos', () async {
      final largeVideo = File(p.join(sourceDir.path, 'huge.mov'));
      final raf = await largeVideo.open(mode: FileMode.write);
      await raf.truncate(VideoProcessor.maxRawVideoBytes + 1024);
      await raf.close();

      final fakeBridge = _FakeNativeMediaBridge();
      final processor = VideoProcessor(
        storage: storage,
        nativeBridge: fakeBridge,
        idGenerator: () => 'vid-att-large',
      );

      final attachment = await processor.process(
        sourcePath: largeVideo.path,
        messageId: 'msg-vid-2',
        settings: const AppSettings(videoSendRawDefault: true),
        sendRawVideo: true,
      );

      expect(attachment.mimeType, 'video/quicktime');
      expect(attachment.fileSizeBytes, VideoProcessor.maxRawVideoBytes + 1024);
      expect(attachment.sendRawVideo, isFalse);
    });
  });

  group('MediaProcessorImpl', () {
    test('dispatches image, pdf, and video processing cleanly', () async {
      final fakeBridge = _FakeNativeMediaBridge();
      final mediaProcessor = MediaProcessorImpl(
        storage: storage,
        nativeBridge: fakeBridge,
      );

      final tinyPng = File(p.join(sourceDir.path, 'tiny.png'));
      await tinyPng.writeAsBytes(
        img.encodePng(img.Image(width: 64, height: 64)),
      );

      final pdfFile = File(p.join(sourceDir.path, 'doc.pdf'));
      await pdfFile.writeAsBytes(<int>[0x25, 0x50, 0x44, 0x46]);

      final videoFile = File(p.join(sourceDir.path, 'demo.webm'));
      await videoFile.writeAsBytes(<int>[1, 2, 3, 4, 5, 6]);

      final imgAtt = await mediaProcessor.process(
        type: AttachmentType.image,
        sourcePath: tinyPng.path,
        messageId: 'm1',
        settings: AppSettings.defaults,
      );
      final pdfAtt = await mediaProcessor.process(
        type: AttachmentType.pdf,
        sourcePath: pdfFile.path,
        messageId: 'm1',
        settings: AppSettings.defaults,
      );
      final vidAtt = await mediaProcessor.process(
        type: AttachmentType.video,
        sourcePath: videoFile.path,
        messageId: 'm1',
        settings: AppSettings.defaults,
      );

      expect(imgAtt.type, AttachmentType.image);
      expect(pdfAtt.type, AttachmentType.pdf);
      expect(vidAtt.type, AttachmentType.video);
      expect(vidAtt.mimeType, 'video/webm');
    });
  });

  group('MethodChannelMediaBridge', () {
    const channel = MethodChannel(NativeMediaBridge.channelName);

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test(
      'invokes native methods with exact arguments and parses results',
      () async {
        final calls = <MethodCall>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              calls.add(call);
              if (call.method == 'extractPdfText') {
                return <String, Object?>{
                  'text': 'Hello PDF',
                  'pageCount': 4,
                  'truncated': false,
                };
              }
              if (call.method == 'extractVideoFrames') {
                return <String, Object?>{
                  'durationMs': 9000,
                  'width': 1280,
                  'height': 720,
                  'thumbnailPath': '/tmp/thumbnail.jpg',
                  'framePaths': <String>[
                    '/tmp/frame_00.jpg',
                    '/tmp/frame_01.jpg',
                  ],
                };
              }
              return null;
            });

        final bridge = MethodChannelMediaBridge();

        final pdf = await bridge.extractPdfText(
          filePath: '/data/doc.pdf',
          maxPages: 30,
          maxChars: 10000,
        );
        expect(pdf.text, 'Hello PDF');
        expect(pdf.pageCount, 4);
        expect(pdf.truncated, isFalse);

        final video = await bridge.extractVideoFrames(
          filePath: '/data/video.mp4',
          outputDir: '/data/out',
          maxFrames: 4,
          maxDimension: 512,
          jpegQuality: 75,
        );
        expect(video.durationMs, 9000);
        expect(video.width, 1280);
        expect(video.height, 720);
        expect(video.thumbnailPath, '/tmp/thumbnail.jpg');
        expect(video.framePaths, hasLength(2));

        expect(calls, hasLength(2));
        expect(calls[0].method, 'extractPdfText');
        expect(calls[1].method, 'extractVideoFrames');
      },
    );

    test('wraps PlatformException into MediaProcessingException', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            throw PlatformException(
              code: 'PDF_EXTRACT_ERROR',
              message: 'Corrupt PDF header',
            );
          });

      final bridge = MethodChannelMediaBridge();

      await expectLater(
        () => bridge.extractPdfText(filePath: '/bad.pdf'),
        throwsA(
          isA<MediaProcessingException>().having(
            (e) => e.message,
            'message',
            contains('Corrupt PDF header'),
          ),
        ),
      );
    });
  });
}
