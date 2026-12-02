import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chinwag/app/app.dart';
import 'package:chinwag/app/providers.dart';
import 'package:chinwag/core/interfaces/interfaces.dart';
import 'package:chinwag/core/models/models.dart';
import 'package:chinwag/data/data.dart';
import 'package:chinwag/features/llm/llm.dart';
import 'package:chinwag/features/media/media.dart';
import 'package:chinwag/features/tools/tools.dart';
import 'package:chinwag/main.dart' show createAppOverrides;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// ---------------------------------------------------------------------------
// Helpers: SSE builders, fake NativeMediaBridge, fake MediaPickerAdapter
// ---------------------------------------------------------------------------

List<int> _utf8(String s) => utf8.encode(s);

String _sseChunk(Map<String, Object?> payload) =>
    'data: ${jsonEncode(payload)}\n\n';

http.StreamedResponse _sseResponse(
  List<String> frames, {
  int statusCode = 200,
}) {
  return http.StreamedResponse(
    Stream<List<int>>.fromIterable(frames.map(_utf8)),
    statusCode,
    headers: const <String, String>{'content-type': 'text/event-stream'},
  );
}

http.StreamedResponse _jsonCompletionResponse(
  String content, {
  int statusCode = 200,
}) {
  return http.StreamedResponse(
    Stream<List<int>>.value(
      _utf8(
        jsonEncode(<String, Object?>{
          'choices': <Object?>[
            <String, Object?>{
              'message': <String, Object?>{
                'role': 'assistant',
                'content': content,
              },
              'finish_reason': 'stop',
            },
          ],
        }),
      ),
    ),
    statusCode,
    headers: const <String, String>{'content-type': 'application/json'},
  );
}

class _FakeNativeMediaBridge implements NativeMediaBridge {
  int pdfCalls = 0;
  int videoCalls = 0;

  @override
  Future<PdfExtractionResult> extractPdfText({
    required String filePath,
    int maxPages = 60,
    int maxChars = 60000,
  }) async {
    pdfCalls++;
    return const PdfExtractionResult(
      text:
          'Chinwag quarterly architecture notes: local SQLite and SSE streaming.',
      pageCount: 4,
      truncated: false,
    );
  }

  @override
  Future<VideoExtractionResult> extractVideoFrames({
    required String filePath,
    required String outputDir,
    int maxFrames = 6,
    int maxDimension = 768,
    int jpegQuality = 78,
  }) async {
    videoCalls++;
    final dir = Directory(outputDir);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    // Generate real tiny JPEG bytes for thumbnail + 2 evenly-spaced keyframes.
    final frameImage = img.Image(width: 24, height: 16);
    img.fill(frameImage, color: img.ColorRgb8(40, 120, 200));
    final jpegBytes = img.encodeJpg(frameImage, quality: jpegQuality);

    final thumbPath = p.join(outputDir, 'thumbnail.jpg');
    final frame0Path = p.join(outputDir, 'frame_00.jpg');
    final frame1Path = p.join(outputDir, 'frame_01.jpg');

    await File(thumbPath).writeAsBytes(jpegBytes);
    await File(frame0Path).writeAsBytes(jpegBytes);
    await File(frame1Path).writeAsBytes(jpegBytes);

    return VideoExtractionResult(
      durationMs: 12000,
      width: 640,
      height: 360,
      thumbnailPath: thumbPath,
      framePaths: <String>[frame0Path, frame1Path],
    );
  }
}

class _ScriptedMediaPicker implements MediaPickerAdapter {
  PickedMediaFile? nextImage;
  PickedMediaFile? nextVideo;
  PickedMediaFile? nextPdf;

  @override
  Future<PickedMediaFile?> pickImageFromGallery() async => nextImage;

  @override
  Future<PickedMediaFile?> pickImageFromCamera() async => nextImage;

  @override
  Future<PickedMediaFile?> pickVideo() async => nextVideo;

  @override
  Future<PickedMediaFile?> pickPdf() async => nextPdf;
}

class _RealPipelineHarness {
  _RealPipelineHarness({
    required this.db,
    required this.tempDir,
    required this.storage,
    required this.nativeBridge,
    required this.mediaPicker,
    required this.endpointRepo,
    required this.conversationRepo,
    required this.messageRepo,
    required this.settingsRepo,
    required this.memoryRepo,
    required this.llmClient,
    required this.postGenerationService,
    required this.toolRegistry,
    required this.mediaProcessor,
    required this.orchestrator,
  });

  final AppDatabase db;
  final Directory tempDir;
  final LocalAttachmentStorage storage;
  final _FakeNativeMediaBridge nativeBridge;
  final _ScriptedMediaPicker mediaPicker;
  final SqliteEndpointRepository endpointRepo;
  final SqliteConversationRepository conversationRepo;
  final SqliteMessageRepository messageRepo;
  final SqliteSettingsRepository settingsRepo;
  final FileMemoryRepository memoryRepo;
  final OpenAiLlmClient llmClient;
  final PostGenerationServiceImpl postGenerationService;
  final DefaultToolRegistry toolRegistry;
  final MediaProcessorImpl mediaProcessor;
  final ChatOrchestratorImpl orchestrator;

  List<Override> buildOverrides() => <Override>[
    attachmentStorageProvider.overrideWithValue(storage),
    endpointRepositoryProvider.overrideWithValue(endpointRepo),
    conversationRepositoryProvider.overrideWithValue(conversationRepo),
    messageRepositoryProvider.overrideWithValue(messageRepo),
    settingsRepositoryProvider.overrideWithValue(settingsRepo),
    memoryRepositoryProvider.overrideWithValue(memoryRepo),
    llmClientProvider.overrideWithValue(llmClient),
    postGenerationServiceProvider.overrideWithValue(postGenerationService),
    toolRegistryProvider.overrideWithValue(toolRegistry),
    mediaProcessorProvider.overrideWithValue(mediaProcessor),
    chatOrchestratorProvider.overrideWithValue(orchestrator),
    mediaPickerProvider.overrideWithValue(mediaPicker),
  ];

  Future<void> dispose() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  }
}

Future<_RealPipelineHarness> _createRealHarness({
  required MockClient llmHttpClient,
  MockClient? toolsHttpClient,
  int Function()? monotonicNowMs,
}) async {
  final db = AppDatabase.inMemory(databaseFactory: databaseFactoryFfi);
  // Open eagerly inside runAsync so SQLite schema is ready before widget pump.
  await db.database;

  final tempDir = await Directory.systemTemp.createTemp('chinwag_e2e_');
  final storage = LocalAttachmentStorage(
    baseDirectoryProvider: () async => tempDir,
  );
  final nativeBridge = _FakeNativeMediaBridge();
  final mediaPicker = _ScriptedMediaPicker();

  final endpointRepo = SqliteEndpointRepository(db);
  final conversationRepo = SqliteConversationRepository(
    db,
    onDeleteAttachmentFiles: storage.deleteAttachmentFiles,
  );
  final messageRepo = SqliteMessageRepository(db);
  final settingsRepo = SqliteSettingsRepository(db);
  final memoryRepo = FileMemoryRepository(
    baseDirectoryProvider: () async => tempDir,
  );

  final llmClient = OpenAiLlmClient(
    httpClient: llmHttpClient,
    endpointRepository: endpointRepo,
  );

  final postGenerationService = PostGenerationServiceImpl(
    llmClient: llmClient,
    endpointRepository: endpointRepo,
    settingsRepository: settingsRepo,
    memoryRepository: memoryRepo,
  );

  final toolRegistry = DefaultToolRegistry(
    httpClient:
        toolsHttpClient ?? MockClient((_) async => http.Response('', 404)),
  );

  final mediaProcessor = MediaProcessorImpl(
    storage: storage,
    nativeBridge: nativeBridge,
  );

  var tickMs = 0;
  final clock =
      monotonicNowMs ??
      () {
        tickMs += 250;
        return tickMs;
      };

  final orchestrator = ChatOrchestratorImpl(
    llmClient: llmClient,
    conversationRepository: conversationRepo,
    messageRepository: messageRepo,
    endpointRepository: endpointRepo,
    settingsRepository: settingsRepo,
    toolRegistry: toolRegistry,
    memoryRepository: memoryRepo,
    monotonicNowMs: clock,
  );

  return _RealPipelineHarness(
    db: db,
    tempDir: tempDir,
    storage: storage,
    nativeBridge: nativeBridge,
    mediaPicker: mediaPicker,
    endpointRepo: endpointRepo,
    conversationRepo: conversationRepo,
    messageRepo: messageRepo,
    settingsRepo: settingsRepo,
    memoryRepo: memoryRepo,
    llmClient: llmClient,
    postGenerationService: postGenerationService,
    toolRegistry: toolRegistry,
    mediaProcessor: mediaProcessor,
    orchestrator: orchestrator,
  );
}

/// Pumps the widget tree while allowing real async I/O (SQLite FFI, Isolates,
/// HTTP mock streams) to settle cleanly inside `testWidgets`, waiting until any
/// indeterminate progress indicators finish before calling `pumpAndSettle`.
Future<void> _settleWithRealIo(
  WidgetTester tester, {
  int maxRounds = 120,
  Duration realWait = const Duration(milliseconds: 25),
}) async {
  var idleRounds = 0;
  for (var i = 0; i < maxRounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(realWait));
    await tester.pump(const Duration(milliseconds: 20));
    final busy = find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
    if (!busy) {
      idleRounds++;
      if (idleRounds >= 3) break;
    } else {
      idleRounds = 0;
    }
  }
  await tester.pumpAndSettle();
}

/// Polls real async I/O and pumps widget frames until [predicate] returns true.
Future<void> _waitUntil(
  WidgetTester tester,
  FutureOr<bool> Function() predicate, {
  int maxRounds = 120,
  Duration realWait = const Duration(milliseconds: 25),
}) async {
  for (var i = 0; i < maxRounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(realWait));
    await tester.pump(const Duration(milliseconds: 20));
    final met = (await tester.runAsync(() async => await predicate())) ?? false;
    if (met) return;
  }
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  testWidgets(
    'E2E 1: multiple endpoints with multiple models & switching models mid-chat',
    (tester) async {
      final recordedRequests =
          <({Uri uri, String? auth, Map<String, dynamic> body})>[];

      final llmMock = MockClient.streaming((request, bodyStream) async {
        final bodyText = await bodyStream.bytesToString();

        if (request.method == 'GET' && request.url.path.endsWith('/models')) {
          if (request.url.host == 'ollama.local') {
            return http.StreamedResponse(
              Stream<List<int>>.value(
                _utf8(
                  jsonEncode(<String, Object?>{
                    'data': <Object?>[
                      <String, Object?>{'id': 'qwen3:14b'},
                      <String, Object?>{'id': 'llama3.3:8b'},
                    ],
                  }),
                ),
              ),
              200,
              headers: const <String, String>{
                'content-type': 'application/json',
              },
            );
          }
          return http.StreamedResponse(
            Stream<List<int>>.value(
              _utf8(
                jsonEncode(<String, Object?>{
                  'data': <Object?>[
                    <String, Object?>{'id': 'gpt-4.1-mini'},
                    <String, Object?>{'id': 'o4-mini'},
                  ],
                }),
              ),
            ),
            200,
            headers: const <String, String>{'content-type': 'application/json'},
          );
        }

        final payload = jsonDecode(bodyText) as Map<String, dynamic>;
        if (payload['stream'] == false) {
          return _jsonCompletionResponse('');
        }
        recordedRequests.add((
          uri: request.url,
          auth: request.headers['Authorization'],
          body: payload,
        ));

        final requestedModel = payload['model'] as String;
        final reply = requestedModel == 'qwen3:14b'
            ? 'Answer from local qwen3.'
            : 'Follow-up from cloud gpt-4.1-mini.';

        return _sseResponse(<String>[
          _sseChunk(<String, Object?>{
            'choices': <Object?>[
              <String, Object?>{
                'delta': <String, Object?>{'content': reply},
              },
            ],
          }),
          _sseChunk(<String, Object?>{
            'choices': <Object?>[
              <String, Object?>{
                'delta': <String, Object?>{},
                'finish_reason': 'stop',
              },
            ],
            'usage': <String, Object?>{
              'prompt_tokens': 12,
              'completion_tokens': 18,
            },
          }),
          'data: [DONE]\n\n',
        ]);
      });

      final harness = (await tester.runAsync(
        () => _createRealHarness(llmHttpClient: llmMock),
      ))!;
      addTearDown(() async {
        await tester.runAsync(harness.dispose);
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: harness.buildOverrides(),
          child: const ChinwagApp(),
        ),
      );
      await _settleWithRealIo(tester);

      // 1. Add Endpoint 1 via empty-state onboarding button, Fetch Models + add manual model.
      expect(find.text('Chinwag'), findsOneWidget);
      await tester.tap(find.byKey(const Key('empty_add_endpoint_button')));
      await _settleWithRealIo(tester);

      await tester.enterText(
        find.byKey(const Key('endpoint_name_field')),
        'Local Ollama',
      );
      await tester.enterText(
        find.byKey(const Key('endpoint_url_field')),
        'http://ollama.local:11434/v1',
      );
      await tester.scrollUntilVisible(
        find.byKey(const Key('fetch_models_button')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('fetch_models_button')));
      await _settleWithRealIo(tester);

      expect(find.text('qwen3:14b'), findsAtLeastNWidgets(1));
      expect(find.text('llama3.3:8b'), findsAtLeastNWidgets(1));

      await tester.scrollUntilVisible(
        find.byKey(const Key('manual_model_id_field')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(
        find.byKey(const Key('manual_model_id_field')),
        'custom-coder:7b',
      );
      await tester.tap(find.byKey(const Key('add_manual_model_button')));
      await _settleWithRealIo(tester);

      await tester.tap(find.byKey(const Key('save_endpoint_button')));
      await _settleWithRealIo(tester);

      // 2. Add Endpoint 2 via Drawer -> Settings -> Add endpoint.
      await tester.tap(find.byKey(const Key('drawer_menu_button')));
      await _settleWithRealIo(tester);
      await tester.tap(find.byKey(const Key('drawer_settings_button')));
      await _settleWithRealIo(tester);
      await tester.tap(find.byKey(const Key('settings_add_endpoint_button')));
      await _settleWithRealIo(tester);

      await tester.enterText(
        find.byKey(const Key('endpoint_name_field')),
        'Cloud OpenAI',
      );
      await tester.enterText(
        find.byKey(const Key('endpoint_url_field')),
        'https://api.cloud.test/v1',
      );
      await tester.enterText(
        find.byKey(const Key('endpoint_api_key_field')),
        'sk-secret-key',
      );
      await tester.scrollUntilVisible(
        find.byKey(const Key('fetch_models_button')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('fetch_models_button')));
      await _settleWithRealIo(tester);

      await tester.tap(find.byKey(const Key('save_endpoint_button')));
      await _settleWithRealIo(tester);

      // Back to ChatScreen.
      await tester.pageBack();
      await _settleWithRealIo(tester);
      // Close drawer if open.
      if (find
          .byKey(const Key('drawer_settings_button'))
          .evaluate()
          .isNotEmpty) {
        await tester.tapAt(const Offset(750, 300));
        await _settleWithRealIo(tester);
      }

      // Verify SQLite persisted both endpoints and all 5 models (3 + 2).
      final persistedEndpoints = (await tester.runAsync(
        harness.endpointRepo.listEndpoints,
      ))!;
      expect(persistedEndpoints.length, 2);
      final grouped = (await tester.runAsync(
        harness.endpointRepo.listAllModelsGrouped,
      ))!;
      final ollamaEp = persistedEndpoints.firstWhere(
        (e) => e.name == 'Local Ollama',
      );
      final cloudEp = persistedEndpoints.firstWhere(
        (e) => e.name == 'Cloud OpenAI',
      );
      expect(grouped[ollamaEp.id]!.length, 3);
      expect(grouped[cloudEp.id]!.length, 2);

      // Select qwen3:14b explicitly via ModelSwitcherSheet and send Turn 1.
      await tester.tap(find.byKey(const Key('model_switcher_pill')));
      await _settleWithRealIo(tester);
      await tester.tap(find.text('qwen3:14b').last);
      await _settleWithRealIo(tester);

      await tester.enterText(
        find.byKey(const Key('chat_input_field')),
        'Turn one question',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('send_or_stop_button')));
      await _settleWithRealIo(tester);

      expect(find.text('Answer from local qwen3.'), findsOneWidget);
      expect(recordedRequests.length, 1);
      expect(recordedRequests[0].uri.host, 'ollama.local');
      expect(recordedRequests[0].auth, isNull);
      expect(recordedRequests[0].body['model'], 'qwen3:14b');

      // Switch endpoint + model mid-chat via ModelSwitcherSheet to Cloud OpenAI / gpt-4.1-mini.
      await tester.tap(find.byKey(const Key('model_switcher_pill')));
      await _settleWithRealIo(tester);
      await tester.tap(find.text('gpt-4.1-mini'));
      await _settleWithRealIo(tester);

      // Send Turn 2 in the SAME conversation.
      await tester.enterText(
        find.byKey(const Key('chat_input_field')),
        'Turn two follow-up',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('send_or_stop_button')));
      await _settleWithRealIo(tester);

      expect(find.text('Follow-up from cloud gpt-4.1-mini.'), findsOneWidget);
      expect(recordedRequests.length, 2);
      expect(recordedRequests[1].uri.host, 'api.cloud.test');
      expect(recordedRequests[1].auth, 'Bearer sk-secret-key');
      expect(recordedRequests[1].body['model'], 'gpt-4.1-mini');

      // Verify conversation history was sent on Turn 2 and SQLite persisted both models.
      final turn2Messages =
          recordedRequests[1].body['messages'] as List<dynamic>;
      expect(turn2Messages.length, 3); // user1, assistant1, user2

      final conversations = (await tester.runAsync(
        harness.conversationRepo.listConversations,
      ))!;
      expect(conversations.length, 1);
      expect(conversations.first.endpointId, cloudEp.id);
      expect(conversations.first.modelId, 'gpt-4.1-mini');

      final messages = (await tester.runAsync(
        () => harness.messageRepo.listMessages(conversations.first.id),
      ))!;
      expect(messages.length, 4);
      expect(messages[1].endpointId, ollamaEp.id);
      expect(messages[1].modelId, 'qwen3:14b');
      expect(messages[3].endpointId, cloudEp.id);
      expect(messages[3].modelId, 'gpt-4.1-mini');
    },
  );

  testWidgets(
    'E2E 2: split <think>...</think> AND reasoning_content + exact tok/sec persisted to SQLite',
    (tester) async {
      final t0 = DateTime.utc(2026, 4, 1, 10, 0);

      final llmMock = MockClient.streaming((request, bodyStream) async {
        final bodyText = await bodyStream.bytesToString();
        final payload = jsonDecode(bodyText) as Map<String, dynamic>;
        if (payload['stream'] == false) {
          return _jsonCompletionResponse('');
        }
        return _sseResponse(<String>[
          // Structured reasoning_content first.
          _sseChunk(<String, Object?>{
            'choices': <Object?>[
              <String, Object?>{
                'delta': <String, Object?>{
                  'reasoning_content': 'Structured reasoning step 1. ',
                },
              },
            ],
          }),
          // Inline <think> tag split across multiple chunks.
          _sseChunk(<String, Object?>{
            'choices': <Object?>[
              <String, Object?>{
                'delta': <String, Object?>{'content': '<th'},
              },
            ],
          }),
          _sseChunk(<String, Object?>{
            'choices': <Object?>[
              <String, Object?>{
                'delta': <String, Object?>{
                  'content': 'ink>Inline split thought.',
                },
              },
            ],
          }),
          _sseChunk(<String, Object?>{
            'choices': <Object?>[
              <String, Object?>{
                'delta': <String, Object?>{'content': '</thi'},
              },
            ],
          }),
          _sseChunk(<String, Object?>{
            'choices': <Object?>[
              <String, Object?>{
                'delta': <String, Object?>{
                  'content': 'nk>Visible final answer.',
                },
              },
            ],
          }),
          // Finish + exact completion usage chunk.
          _sseChunk(<String, Object?>{
            'choices': <Object?>[
              <String, Object?>{
                'delta': <String, Object?>{},
                'finish_reason': 'stop',
              },
            ],
            'usage': <String, Object?>{
              'prompt_tokens': 20,
              'completion_tokens': 50,
            },
          }),
          'data: [DONE]\n\n',
        ]);
      });

      final harness = (await tester.runAsync(
        () => _createRealHarness(llmHttpClient: llmMock),
      ))!;
      addTearDown(() async {
        await tester.runAsync(harness.dispose);
      });

      await tester.runAsync(() async {
        await harness.endpointRepo.saveEndpoint(
          EndpointConfig(
            id: 'ep-r1',
            name: 'Reasoning Host',
            baseUrl: 'http://reasoning.local:8000/v1',
            isDefault: true,
            createdAt: t0,
            updatedAt: t0,
          ),
        );
        await harness.endpointRepo.addModel(
          ModelEntry(
            id: 'm-r1',
            endpointId: 'ep-r1',
            modelId: 'deepseek-r1',
            displayName: 'DeepSeek R1',
            createdAt: t0,
          ),
        );
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: harness.buildOverrides(),
          child: const ChinwagApp(),
        ),
      );
      await _settleWithRealIo(tester);

      await tester.enterText(
        find.byKey(const Key('chat_input_field')),
        'Solve 6 * 7 carefully',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('send_or_stop_button')));
      await _settleWithRealIo(tester);

      // Visible content rendered; reasoning collapsed under "Thought for ...".
      expect(find.text('Visible final answer.'), findsOneWidget);
      final thoughtFinder = find.textContaining('Thought for');
      expect(thoughtFinder, findsOneWidget);

      // Tap ThinkingBlock to expand and verify BOTH structured + split inline thoughts.
      await tester.tap(thoughtFinder);
      await tester.pumpAndSettle();
      expect(
        find.text('Structured reasoning step 1. Inline split thought.'),
        findsOneWidget,
      );

      // Verify exact tok/s badge (no "~" estimated prefix) rendered in UI.
      expect(find.textContaining('tok/s'), findsOneWidget);
      expect(find.textContaining('~'), findsNothing);

      // Verify SQLite persistence of thinking, duration, usage, and tok/sec.
      final conversations = (await tester.runAsync(
        harness.conversationRepo.listConversations,
      ))!;
      expect(conversations.length, 1);
      final messages = (await tester.runAsync(
        () => harness.messageRepo.listMessages(conversations.first.id),
      ))!;
      expect(messages.length, 2);

      final assistant = messages[1];
      expect(assistant.role, MessageRole.assistant);
      expect(assistant.status, MessageStatus.complete);
      expect(assistant.content, 'Visible final answer.');
      expect(
        assistant.thinkingContent,
        'Structured reasoning step 1. Inline split thought.',
      );
      expect(assistant.thinkingDurationMs, isNotNull);
      expect(assistant.thinkingDurationMs!, greaterThan(0));
      expect(assistant.promptTokens, 20);
      expect(assistant.completionTokens, 50);
      expect(assistant.tokensEstimated, isFalse);
      expect(assistant.tokensPerSecond, isNotNull);
      expect(assistant.tokensPerSecond!, greaterThan(0));
    },
  );

  testWidgets(
    'E2E 3: full web_search tool-call round-trip via DuckDuckGo HTML uddg= unwrap',
    (tester) async {
      final t0 = DateTime.utc(2026, 4, 1, 11, 0);
      final llmPayloads = <Map<String, dynamic>>[];
      var ddgRequests = 0;

      final ddgMock = MockClient((request) async {
        ddgRequests++;
        expect(request.url.host, 'html.duckduckgo.com');
        expect(request.url.queryParameters['q'], 'Chinwag Flutter release');

        const ddgHtml = '''
<!doctype html>
<html>
  <body>
    <div class="result">
      <h2 class="result__title">
        <a class="result__a" href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fdocs.flutter.dev%2Frelease%2Fwhats-new&amp;rut=abc123">
          Flutter Release Notes
        </a>
      </h2>
      <a class="result__snippet">Official Flutter release documentation and SDK updates.</a>
    </div>
    <div class="result result--ad">
      <a class="result__a" href="https://duckduckgo.com/y.js?ad_provider=test">Sponsored Ad</a>
    </div>
  </body>
</html>
''';
        return http.Response(
          ddgHtml,
          200,
          headers: const <String, String>{
            'content-type': 'text/html; charset=utf-8',
          },
        );
      });

      final llmMock = MockClient.streaming((request, bodyStream) async {
        final bodyText = await bodyStream.bytesToString();
        final payload = jsonDecode(bodyText) as Map<String, dynamic>;
        if (payload['stream'] == false) {
          return _jsonCompletionResponse('');
        }
        llmPayloads.add(payload);

        if (llmPayloads.length == 1) {
          // Round 1: stream a split tool_call requesting web_search.
          return _sseResponse(<String>[
            _sseChunk(<String, Object?>{
              'choices': <Object?>[
                <String, Object?>{
                  'delta': <String, Object?>{
                    'tool_calls': <Object?>[
                      <String, Object?>{
                        'index': 0,
                        'id': 'call_search_1',
                        'type': 'function',
                        'function': <String, Object?>{
                          'name': 'web_search',
                          'arguments': '{"query":"Chinwag Flut',
                        },
                      },
                    ],
                  },
                },
              ],
            }),
            _sseChunk(<String, Object?>{
              'choices': <Object?>[
                <String, Object?>{
                  'delta': <String, Object?>{
                    'tool_calls': <Object?>[
                      <String, Object?>{
                        'index': 0,
                        'function': <String, Object?>{
                          'arguments': 'ter release"}',
                        },
                      },
                    ],
                  },
                },
              ],
            }),
            _sseChunk(<String, Object?>{
              'choices': <Object?>[
                <String, Object?>{
                  'delta': <String, Object?>{},
                  'finish_reason': 'tool_calls',
                },
              ],
            }),
            'data: [DONE]\n\n',
          ]);
        }

        // Round 2: final answer grounded in tool output.
        return _sseResponse(<String>[
          _sseChunk(<String, Object?>{
            'choices': <Object?>[
              <String, Object?>{
                'delta': <String, Object?>{
                  'content':
                      'According to Flutter Docs, see the release notes.',
                },
              },
            ],
          }),
          _sseChunk(<String, Object?>{
            'choices': <Object?>[
              <String, Object?>{
                'delta': <String, Object?>{},
                'finish_reason': 'stop',
              },
            ],
            'usage': <String, Object?>{
              'prompt_tokens': 80,
              'completion_tokens': 24,
            },
          }),
          'data: [DONE]\n\n',
        ]);
      });

      final harness = (await tester.runAsync(
        () => _createRealHarness(
          llmHttpClient: llmMock,
          toolsHttpClient: ddgMock,
        ),
      ))!;
      addTearDown(() async {
        await tester.runAsync(harness.dispose);
      });

      await tester.runAsync(() async {
        await harness.endpointRepo.saveEndpoint(
          EndpointConfig(
            id: 'ep-tools',
            name: 'Tool Endpoint',
            baseUrl: 'https://api.tools.test/v1',
            isDefault: true,
            createdAt: t0,
            updatedAt: t0,
          ),
        );
        await harness.endpointRepo.addModel(
          ModelEntry(
            id: 'm-tools',
            endpointId: 'ep-tools',
            modelId: 'tool-model',
            displayName: 'Tool Model',
            createdAt: t0,
          ),
        );
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: harness.buildOverrides(),
          child: const ChinwagApp(),
        ),
      );
      await _settleWithRealIo(tester);

      await tester.enterText(
        find.byKey(const Key('chat_input_field')),
        'Check the latest Flutter release notes',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('send_or_stop_button')));
      await _settleWithRealIo(tester);

      // Verify DuckDuckGo was queried once and LLM received 2 rounds.
      expect(ddgRequests, 1);
      expect(llmPayloads.length, 2);

      // Round 1 sent OpenAI tool definitions including web_search.
      final sentTools = llmPayloads[0]['tools'] as List<dynamic>;
      final toolNames = sentTools
          .map((t) => ((t as Map)['function'] as Map)['name'])
          .toList();
      expect(
        toolNames,
        containsAll(<String>[
          'web_search',
          'fetch_webpage',
          'get_current_time',
        ]),
      );

      // Round 2 included assistant tool_call and role: tool message with unwrapped URL.
      final round2Msgs = llmPayloads[1]['messages'] as List<dynamic>;
      final toolWireMsg = round2Msgs.cast<Map<String, dynamic>>().firstWhere(
        (m) => m['role'] == 'tool',
      );
      expect(toolWireMsg['tool_call_id'], 'call_search_1');
      expect(
        toolWireMsg['content'],
        contains('https://docs.flutter.dev/release/whats-new'),
      );
      expect(toolWireMsg['content'], isNot(contains('uddg=')));
      expect(toolWireMsg['content'], isNot(contains('Sponsored Ad')));

      // Verify UI displays both the ToolCallCard and the final answer, and renders
      // model name + tok/s ONLY on the final assistant generation (not on the
      // intermediate tool-call step).
      expect(find.text('Searched: Chinwag Flutter release'), findsOneWidget);
      expect(
        find.text('According to Flutter Docs, see the release notes.'),
        findsOneWidget,
      );
      expect(find.textContaining('tok/s'), findsOneWidget);
      expect(find.text('Tool Model'), findsNWidgets(2));

      // Expand ToolCallCard and confirm unwrapped domain source appears.
      await tester.tap(find.text('Searched: Chinwag Flutter release'));
      await tester.pumpAndSettle();
      expect(find.text('docs.flutter.dev'), findsAtLeastNWidgets(1));

      // Verify all 4 messages persisted cleanly in SQLite.
      final conversations = (await tester.runAsync(
        harness.conversationRepo.listConversations,
      ))!;
      final persisted = (await tester.runAsync(
        () => harness.messageRepo.listMessages(conversations.first.id),
      ))!;
      expect(persisted.length, 4);
      expect(persisted[0].role, MessageRole.user);
      expect(persisted[1].role, MessageRole.assistant);
      expect(persisted[1].toolCalls.single.name, 'web_search');
      expect(persisted[2].role, MessageRole.tool);
      expect(persisted[2].toolCallId, 'call_search_1');
      expect(
        persisted[2].content,
        contains('https://docs.flutter.dev/release/whats-new'),
      );
      expect(persisted[3].role, MessageRole.assistant);
      expect(
        persisted[3].content,
        'According to Flutter Docs, see the release notes.',
      );
    },
  );

  testWidgets(
    'E2E 4: image, PDF, and video processing + OpenAI multimodal payload + local file cleanup on delete',
    (tester) async {
      final t0 = DateTime.utc(2026, 4, 1, 12, 0);
      final capturedPayloads = <Map<String, dynamic>>[];

      final llmMock = MockClient.streaming((request, bodyStream) async {
        final bodyText = await bodyStream.bytesToString();
        final payload = jsonDecode(bodyText) as Map<String, dynamic>;
        if (payload['stream'] == false) {
          return _jsonCompletionResponse('');
        }
        capturedPayloads.add(payload);

        return _sseResponse(<String>[
          _sseChunk(<String, Object?>{
            'choices': <Object?>[
              <String, Object?>{
                'delta': <String, Object?>{
                  'content': 'Reviewed your image, PDF, and video attachments.',
                },
              },
            ],
          }),
          _sseChunk(<String, Object?>{
            'choices': <Object?>[
              <String, Object?>{
                'delta': <String, Object?>{},
                'finish_reason': 'stop',
              },
            ],
            'usage': <String, Object?>{
              'prompt_tokens': 120,
              'completion_tokens': 16,
            },
          }),
          'data: [DONE]\n\n',
        ]);
      });

      final harness = (await tester.runAsync(
        () => _createRealHarness(llmHttpClient: llmMock),
      ))!;
      addTearDown(() async {
        await tester.runAsync(harness.dispose);
      });

      // Create real source files on disk: tiny PNG via package:image, dummy PDF & MP4.
      late File sourcePng;
      late File sourcePdf;
      late File sourceMp4;
      await tester.runAsync(() async {
        final sourceDir = await Directory(
          p.join(harness.tempDir.path, 'picked_sources'),
        ).create(recursive: true);

        final sampleImg = img.Image(width: 64, height: 48);
        img.fill(sampleImg, color: img.ColorRgb8(210, 80, 50));
        sourcePng = File(p.join(sourceDir.path, 'sample_photo.png'));
        await sourcePng.writeAsBytes(img.encodePng(sampleImg));

        sourcePdf = File(p.join(sourceDir.path, 'architecture.pdf'));
        await sourcePdf.writeAsBytes(_utf8('%PDF-1.4\n%fake-pdf-bytes\n'));

        sourceMp4 = File(p.join(sourceDir.path, 'walkthrough.mp4'));
        await sourceMp4.writeAsBytes(List<int>.filled(2048, 0x2A));

        await harness.endpointRepo.saveEndpoint(
          EndpointConfig(
            id: 'ep-mm',
            name: 'Vision Endpoint',
            baseUrl: 'https://api.vision.test/v1',
            isDefault: true,
            createdAt: t0,
            updatedAt: t0,
          ),
        );
        await harness.endpointRepo.addModel(
          ModelEntry(
            id: 'm-mm',
            endpointId: 'ep-mm',
            modelId: 'vision-pro',
            displayName: 'Vision Pro',
            createdAt: t0,
          ),
        );
      });

      harness.mediaPicker
        ..nextImage = PickedMediaFile(
          path: sourcePng.path,
          name: 'sample_photo.png',
        )
        ..nextPdf = PickedMediaFile(
          path: sourcePdf.path,
          name: 'architecture.pdf',
        )
        ..nextVideo = PickedMediaFile(
          path: sourceMp4.path,
          name: 'walkthrough.mp4',
        );

      await tester.pumpWidget(
        ProviderScope(
          overrides: harness.buildOverrides(),
          child: const ChinwagApp(),
        ),
      );
      await _settleWithRealIo(tester);

      // Attach Image (processed by real ImageProcessor in Isolate.run!).
      await tester.tap(find.byKey(const Key('attach_button')));
      await _settleWithRealIo(tester);
      await tester.tap(find.text('Photo Library'));
      await _settleWithRealIo(tester);

      // Attach PDF (processed by real PdfProcessor + fake NativeMediaBridge).
      await tester.tap(find.byKey(const Key('attach_button')));
      await _settleWithRealIo(tester);
      await tester.tap(find.text('PDF Document'));
      await _settleWithRealIo(tester);

      // Attach Video (processed by real VideoProcessor + fake NativeMediaBridge).
      await tester.tap(find.byKey(const Key('attach_button')));
      await _settleWithRealIo(tester);
      await tester.tap(find.text('Video'));
      await _settleWithRealIo(tester);

      expect(harness.nativeBridge.pdfCalls, 1);
      expect(harness.nativeBridge.videoCalls, 1);
      expect(find.text('architecture.pdf'), findsOneWidget);
      expect(find.text('PDF · 4p'), findsOneWidget);
      expect(find.text('FRAMES'), findsOneWidget);

      // Send prompt with all 3 attachments.
      await tester.enterText(
        find.byKey(const Key('chat_input_field')),
        'Analyze all three files',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('send_or_stop_button')));
      await _settleWithRealIo(tester);

      expect(
        find.text('Reviewed your image, PDF, and video attachments.'),
        findsOneWidget,
      );
      expect(capturedPayloads.length, 1);

      // Verify OpenAI multimodal payload parts: text + image_url + PDF text + video keyframes.
      final wireMessages = capturedPayloads.first['messages'] as List<dynamic>;
      final userWire = wireMessages.first as Map<String, dynamic>;
      expect(userWire['role'], 'user');
      final parts = (userWire['content'] as List<dynamic>)
          .cast<Map<String, dynamic>>();

      // Part 0: prompt text.
      expect(parts[0]['type'], 'text');
      expect(parts[0]['text'], 'Analyze all three files');

      // Image part: base64 JPEG data URI produced by ImageProcessor.
      final imageParts = parts
          .where((part) => part['type'] == 'image_url')
          .toList();
      // 1 image attachment + 2 video keyframes = 3 image_url parts total!
      expect(imageParts.length, 3);
      for (final imgPart in imageParts) {
        final url = (imgPart['image_url'] as Map)['url'] as String;
        expect(url, startsWith('data:image/jpeg;base64,'));
        expect(url.length, greaterThan(40));
      }

      // PDF extracted text part.
      final pdfPart = parts.firstWhere(
        (part) =>
            part['type'] == 'text' &&
            (part['text'] as String).contains(
              '[Attached PDF: architecture.pdf, 4 pages]',
            ),
      );
      expect(
        pdfPart['text'],
        contains(
          'Chinwag quarterly architecture notes: local SQLite and SSE streaming.',
        ),
      );

      // Video keyframes header part.
      final videoHeaderPart = parts.firstWhere(
        (part) =>
            part['type'] == 'text' &&
            (part['text'] as String).contains(
              '[Attached video: walkthrough.mp4',
            ),
      );
      expect(videoHeaderPart['text'], contains('2 evenly-spaced keyframes'));

      // Also verify raw video OpenAI payload generation (`video_url` base64) directly.
      final conversations = (await tester.runAsync(
        harness.conversationRepo.listConversations,
      ))!;
      expect(conversations.length, 1);
      final conversationId = conversations.first.id;

      final persistedMessages = (await tester.runAsync(
        () => harness.messageRepo.listMessages(conversationId),
      ))!;
      final persistedUserMsg = persistedMessages.first;
      expect(persistedUserMsg.attachments.length, 3);

      final videoAttachment = persistedUserMsg.attachments.firstWhere(
        (a) => a.type == AttachmentType.video,
      );
      final rawPayload = await tester.runAsync(
        () => const OpenAiPayloadBuilder().buildMessages(<ChatMessage>[
          persistedUserMsg.copyWith(
            attachments: <ChatAttachment>[
              videoAttachment.copyWith(sendRawVideo: true),
            ],
          ),
        ]),
      );
      final rawParts = (rawPayload!.first['content'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final rawVideoPart = rawParts.firstWhere(
        (part) => part['type'] == 'video_url',
      );
      expect(
        (rawVideoPart['video_url'] as Map)['url'],
        startsWith('data:video/mp4;base64,'),
      );

      // Collect every local stored file path (processed image, thumb, PDF, video, video thumb, 2 keyframes).
      final storedPaths = (await tester.runAsync(
        () => harness.messageRepo.listAttachmentPathsForConversation(
          conversationId,
        ),
      ))!;
      expect(storedPaths.length, greaterThanOrEqualTo(6));
      for (final path in storedPaths) {
        final exists = (await tester.runAsync(() => File(path).exists()))!;
        expect(
          exists,
          isTrue,
          reason: 'Expected attachment file to exist: $path',
        );
      }

      // Delete the conversation via the Drawer UI and verify BOTH SQLite cascade
      // AND local attachment file cleanup!
      await tester.tap(find.byKey(const Key('drawer_menu_button')));
      await _settleWithRealIo(tester);
      await tester.tap(find.byKey(Key('chat_menu_$conversationId')));
      await _settleWithRealIo(tester);
      await tester.tap(find.text('Delete'));
      // Wait until PopupMenu dismissal + deleteConversation (incl. file cleanup)
      // + ConversationsNotifier.refresh() have all completed.
      for (var i = 0; i < 60; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump(const Duration(milliseconds: 20));
        if (find.text('No conversations yet').evaluate().isNotEmpty) {
          break;
        }
      }
      await tester.pumpAndSettle();
      expect(find.text('No conversations yet'), findsOneWidget);

      final remainingConvs = (await tester.runAsync(
        harness.conversationRepo.listConversations,
      ))!;
      expect(remainingConvs, isEmpty);

      final remainingMsgs = (await tester.runAsync(
        () => harness.messageRepo.listMessages(conversationId),
      ))!;
      expect(remainingMsgs, isEmpty);

      for (final path in storedPaths) {
        final stillExists = (await tester.runAsync(() => File(path).exists()))!;
        expect(
          stillExists,
          isFalse,
          reason:
              'Expected deleted conversation attachment file to be removed: $path',
        );
      }
    },
  );

  testWidgets(
    'E2E 5: Aux model receives title/follow-ups/memory, 3 follow-ups persist in SQLite, tap clears stale follow-ups and sends next turn',
    (tester) async {
      final t0 = DateTime.utc(2026, 4, 2, 10, 0);
      final primaryRequests =
          <({Uri uri, String? auth, Map<String, dynamic> body})>[];
      final auxTitleRequests =
          <({Uri uri, String? auth, Map<String, dynamic> body})>[];
      final auxFollowUpRequests =
          <({Uri uri, String? auth, Map<String, dynamic> body})>[];
      final auxMemoryRequests =
          <({Uri uri, String? auth, Map<String, dynamic> body})>[];
      final unexpectedNonStreamingToPrimary =
          <({Uri uri, Map<String, dynamic> body})>[];

      final turn2Gate = Completer<void>();
      var streamTurnCount = 0;
      var followUpCallCount = 0;

      final llmMock = MockClient.streaming((request, bodyStream) async {
        final bodyText = await bodyStream.bytesToString();
        final payload = jsonDecode(bodyText) as Map<String, dynamic>;
        final isStreaming = payload['stream'] == true;

        if (!isStreaming) {
          if (request.url.host != 'aux.fast.test') {
            unexpectedNonStreamingToPrimary.add((
              uri: request.url,
              body: payload,
            ));
          }

          final msgs = (payload['messages'] as List<dynamic>)
              .cast<Map<String, dynamic>>();
          final systemPrompt = msgs.isNotEmpty
              ? (msgs.first['content'] as String? ?? '')
              : '';

          if (systemPrompt.contains('3 to 6 word title')) {
            auxTitleRequests.add((
              uri: request.url,
              auth: request.headers['Authorization'],
              body: payload,
            ));
            return _jsonCompletionResponse(
              '<think>Picking a concise title</think>Dart Async Architecture',
            );
          }

          if (systemPrompt.contains('{"questions"')) {
            auxFollowUpRequests.add((
              uri: request.url,
              auth: request.headers['Authorization'],
              body: payload,
            ));
            followUpCallCount++;
            if (followUpCallCount == 1) {
              return _jsonCompletionResponse(
                jsonEncode(<String, Object?>{
                  'questions': <String>[
                    'How do Dart isolates communicate?',
                    'When should I use StreamController?',
                    'How does async* backpressure work?',
                  ],
                }),
              );
            }
            return _jsonCompletionResponse(
              jsonEncode(<String, Object?>{
                'questions': <String>[
                  'What is Isolate.run overhead?',
                  'Can isolates share TransferableTypedData?',
                  'How should I propagate isolate errors?',
                ],
              }),
            );
          }

          if (systemPrompt.contains('STRICT SELECTIVITY RULES')) {
            auxMemoryRequests.add((
              uri: request.url,
              auth: request.headers['Authorization'],
              body: payload,
            ));
            return _jsonCompletionResponse(
              jsonEncode(<String, Object?>{
                'should_update': false,
                'reason': 'Routine Dart programming question',
              }),
            );
          }

          return _jsonCompletionResponse('');
        }

        primaryRequests.add((
          uri: request.url,
          auth: request.headers['Authorization'],
          body: payload,
        ));
        streamTurnCount++;

        if (streamTurnCount == 2) {
          await turn2Gate.future;
        }

        final reply = streamTurnCount == 1
            ? 'Dart uses a single-threaded event loop with isolated workers.'
            : 'Isolates exchange messages over SendPort and ReceivePort.';

        return _sseResponse(<String>[
          _sseChunk(<String, Object?>{
            'choices': <Object?>[
              <String, Object?>{
                'delta': <String, Object?>{'content': reply},
              },
            ],
          }),
          _sseChunk(<String, Object?>{
            'choices': <Object?>[
              <String, Object?>{
                'delta': <String, Object?>{},
                'finish_reason': 'stop',
              },
            ],
            'usage': <String, Object?>{
              'prompt_tokens': 16,
              'completion_tokens': 14,
            },
          }),
          'data: [DONE]\n\n',
        ]);
      });

      final harness = (await tester.runAsync(
        () => _createRealHarness(llmHttpClient: llmMock),
      ))!;
      addTearDown(() async {
        if (!turn2Gate.isCompleted) {
          turn2Gate.complete();
        }
        await tester.runAsync(harness.dispose);
      });

      await tester.runAsync(() async {
        await harness.endpointRepo.saveEndpoint(
          EndpointConfig(
            id: 'ep-primary',
            name: 'Primary Cloud',
            baseUrl: 'https://primary.chat.test/v1',
            apiKey: 'sk-primary',
            isDefault: true,
            createdAt: t0,
            updatedAt: t0,
          ),
        );
        await harness.endpointRepo.addModel(
          ModelEntry(
            id: 'm-primary',
            endpointId: 'ep-primary',
            modelId: 'primary-chat-70b',
            displayName: 'Primary Chat 70B',
            createdAt: t0,
          ),
        );

        await harness.endpointRepo.saveEndpoint(
          EndpointConfig(
            id: 'ep-aux',
            name: 'Fast Aux Host',
            baseUrl: 'https://aux.fast.test/v1',
            apiKey: 'sk-aux',
            isDefault: false,
            createdAt: t0,
            updatedAt: t0,
          ),
        );
        await harness.endpointRepo.addModel(
          ModelEntry(
            id: 'm-aux',
            endpointId: 'ep-aux',
            modelId: 'aux-mini-3b',
            displayName: 'Aux Mini 3B',
            createdAt: t0,
          ),
        );

        await harness.settingsRepo.saveSettings(
          AppSettings.defaults.copyWith(
            auxEndpointId: 'ep-aux',
            auxModelId: 'aux-mini-3b',
            followUpsEnabled: true,
            memoryEnabled: true,
          ),
        );
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: harness.buildOverrides(),
          child: const ChinwagApp(),
        ),
      );
      await _settleWithRealIo(tester);

      // Send Turn 1 via UI.
      await tester.enterText(
        find.byKey(const Key('chat_input_field')),
        'Explain Dart concurrency briefly',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('send_or_stop_button')));

      // Wait for streaming answer + all 3 aux tasks (title, follow-ups, memory).
      await _waitUntil(tester, () async {
        if (auxTitleRequests.isEmpty ||
            auxFollowUpRequests.isEmpty ||
            auxMemoryRequests.isEmpty) {
          return false;
        }
        final convs = await harness.conversationRepo.listConversations();
        if (convs.isEmpty) return false;
        return convs.first.title == 'Dart Async Architecture' &&
            convs.first.followUpSuggestions.length == 3;
      });
      await _settleWithRealIo(tester);

      // Verify primary chat model handled streaming; Aux model handled title, follow-ups, memory.
      expect(primaryRequests.length, 1);
      expect(primaryRequests.first.uri.host, 'primary.chat.test');
      expect(primaryRequests.first.auth, 'Bearer sk-primary');
      expect(primaryRequests.first.body['model'], 'primary-chat-70b');

      expect(unexpectedNonStreamingToPrimary, isEmpty);
      expect(auxTitleRequests.length, 1);
      expect(auxTitleRequests.first.uri.host, 'aux.fast.test');
      expect(auxTitleRequests.first.auth, 'Bearer sk-aux');
      expect(auxTitleRequests.first.body['model'], 'aux-mini-3b');

      expect(auxFollowUpRequests.length, 1);
      expect(auxFollowUpRequests.first.uri.host, 'aux.fast.test');
      expect(auxFollowUpRequests.first.auth, 'Bearer sk-aux');
      expect(auxFollowUpRequests.first.body['model'], 'aux-mini-3b');

      expect(auxMemoryRequests.length, 1);
      expect(auxMemoryRequests.first.uri.host, 'aux.fast.test');
      expect(auxMemoryRequests.first.auth, 'Bearer sk-aux');
      expect(auxMemoryRequests.first.body['model'], 'aux-mini-3b');

      // Verify all 3 follow-up questions are rendered in the UI.
      expect(
        find.byKey(const Key('follow_up_suggestions_list')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('follow_up_suggestion_0')), findsOneWidget);
      expect(find.byKey(const Key('follow_up_suggestion_1')), findsOneWidget);
      expect(find.byKey(const Key('follow_up_suggestion_2')), findsOneWidget);
      expect(find.text('How do Dart isolates communicate?'), findsOneWidget);
      expect(find.text('When should I use StreamController?'), findsOneWidget);
      expect(find.text('How does async* backpressure work?'), findsOneWidget);

      // Verify SQLite persisted both the smart title AND conversations.follow_ups_json.
      final conversations = (await tester.runAsync(
        harness.conversationRepo.listConversations,
      ))!;
      expect(conversations.length, 1);
      final conversationId = conversations.first.id;
      expect(conversations.first.title, 'Dart Async Architecture');
      expect(conversations.first.followUpSuggestions, const <String>[
        'How do Dart isolates communicate?',
        'When should I use StreamController?',
        'How does async* backpressure work?',
      ]);

      final rawRows = (await tester.runAsync(() async {
        final rawDb = await harness.db.database;
        return rawDb.query(
          'conversations',
          columns: <String>['follow_ups_json'],
          where: 'id = ?',
          whereArgs: <Object>[conversationId],
        );
      }))!;
      expect(rawRows.length, 1);
      expect(
        jsonDecode(rawRows.first['follow_ups_json']! as String),
        const <String>[
          'How do Dart isolates communicate?',
          'When should I use StreamController?',
          'How does async* backpressure work?',
        ],
      );

      // Routine question must not create memory.md or show memory pill.
      final memoryPath = (await tester.runAsync(
        harness.memoryRepo.getMemoryFilePath,
      ))!;
      expect(
        (await tester.runAsync(() => File(memoryPath).exists()))!,
        isFalse,
      );
      expect(find.byKey(const Key('memory_updated_pill')), findsNothing);

      // Tap the first follow-up question: stale follow-ups clear immediately and
      // the question is sent as the next user message.
      await tester.tap(find.byKey(const Key('follow_up_suggestion_0')));
      await _waitUntil(tester, () async {
        final conv = await harness.conversationRepo.getConversation(
          conversationId,
        );
        return primaryRequests.length == 2 &&
            conv != null &&
            conv.followUpSuggestions.isEmpty;
      });

      // While Turn 2 is in flight, stale follow-ups are cleared in UI and SQLite.
      expect(find.byKey(const Key('follow_up_suggestions_list')), findsNothing);
      expect(find.text('When should I use StreamController?'), findsNothing);
      final midRows = (await tester.runAsync(() async {
        final rawDb = await harness.db.database;
        return rawDb.query(
          'conversations',
          columns: <String>['follow_ups_json'],
          where: 'id = ?',
          whereArgs: <Object>[conversationId],
        );
      }))!;
      expect(midRows.first['follow_ups_json'], isNull);

      // Verify Turn 2 sent the tapped follow-up text to the primary chat model.
      expect(primaryRequests[1].uri.host, 'primary.chat.test');
      expect(primaryRequests[1].body['model'], 'primary-chat-70b');
      final turn2WireMsgs =
          (primaryRequests[1].body['messages'] as List<dynamic>)
              .cast<Map<String, dynamic>>();
      expect(turn2WireMsgs.last['role'], 'user');
      expect(
        turn2WireMsgs.last['content'],
        'How do Dart isolates communicate?',
      );

      // Release Turn 2 stream and wait for the new follow-ups from Aux model.
      turn2Gate.complete();
      await _waitUntil(tester, () async {
        final conv = await harness.conversationRepo.getConversation(
          conversationId,
        );
        return auxFollowUpRequests.length == 2 &&
            auxMemoryRequests.length == 2 &&
            conv != null &&
            conv.followUpSuggestions.length == 3 &&
            conv.followUpSuggestions.first == 'What is Isolate.run overhead?';
      });
      await _settleWithRealIo(tester);

      expect(
        find.text('Isolates exchange messages over SendPort and ReceivePort.'),
        findsOneWidget,
      );
      expect(find.text('What is Isolate.run overhead?'), findsOneWidget);
      expect(
        find.text('Can isolates share TransferableTypedData?'),
        findsOneWidget,
      );
      expect(
        find.text('How should I propagate isolate errors?'),
        findsOneWidget,
      );
      expect(find.text('When should I use StreamController?'), findsNothing);

      // Title generation only runs on the first turn.
      expect(auxTitleRequests.length, 1);
      expect(unexpectedNonStreamingToPrimary, isEmpty);
    },
  );

  testWidgets(
    'E2E 6: selective character-capped memory.md, Memory updated pill, and <user_memory> injection on next turn',
    (tester) async {
      final t0 = DateTime.utc(2026, 4, 2, 11, 0);
      const memoryCap = 220;

      final primaryPayloads = <Map<String, dynamic>>[];
      final auxMemoryRequests =
          <({Uri uri, String? auth, Map<String, dynamic> body})>[];
      var streamTurn = 0;

      // Deliberately exceeds `memoryCap` (220 chars) so FileMemoryRepository must
      // enforce the character cap cleanly on a line boundary.
      const oversizedCandidateMemory =
          '- Name: Barry\n'
          '- Builds local-first Flutter apps on Linux\n'
          '- Prefers minimal monochrome UI with crisp typography\n'
          '- Uses custom OpenAI-compatible LAN servers for daily work\n'
          '- Extra verbose bullet that pushes this memory payload well past the two hundred twenty character budget limit.';
      expect(oversizedCandidateMemory.length, greaterThan(memoryCap));

      final llmMock = MockClient.streaming((request, bodyStream) async {
        final bodyText = await bodyStream.bytesToString();
        final payload = jsonDecode(bodyText) as Map<String, dynamic>;

        if (payload['stream'] == false) {
          final msgs = (payload['messages'] as List<dynamic>)
              .cast<Map<String, dynamic>>();
          final systemPrompt = msgs.isNotEmpty
              ? (msgs.first['content'] as String? ?? '')
              : '';
          final userContent = msgs.length > 1
              ? (msgs[1]['content'] as String? ?? '')
              : '';

          if (systemPrompt.contains('STRICT SELECTIVITY RULES')) {
            auxMemoryRequests.add((
              uri: request.url,
              auth: request.headers['Authorization'],
              body: payload,
            ));

            if (userContent.contains('my name is Barry')) {
              return _jsonCompletionResponse(
                jsonEncode(<String, Object?>{
                  'should_update': true,
                  'memory': oversizedCandidateMemory,
                  'reason': 'Durable user identity and UI preferences',
                }),
              );
            }
            return _jsonCompletionResponse(
              jsonEncode(<String, Object?>{
                'should_update': false,
                'reason': 'No new durable facts',
              }),
            );
          }

          if (systemPrompt.contains('{"questions"')) {
            return _jsonCompletionResponse(
              jsonEncode(<String, Object?>{'questions': const <String>[]}),
            );
          }

          if (systemPrompt.contains('3 to 6 word title')) {
            return _jsonCompletionResponse('Memory Integration Check');
          }

          return _jsonCompletionResponse('');
        }

        primaryPayloads.add(payload);
        streamTurn++;
        final reply = switch (streamTurn) {
          1 => 'Water boils at 100°C at standard atmospheric pressure.',
          2 => 'Got it — minimal monochrome Flutter on Linux.',
          _ =>
            'Keep settings grouped into quiet sections with hairline dividers.',
        };

        return _sseResponse(<String>[
          _sseChunk(<String, Object?>{
            'choices': <Object?>[
              <String, Object?>{
                'delta': <String, Object?>{'content': reply},
              },
            ],
          }),
          _sseChunk(<String, Object?>{
            'choices': <Object?>[
              <String, Object?>{
                'delta': <String, Object?>{},
                'finish_reason': 'stop',
              },
            ],
            'usage': <String, Object?>{
              'prompt_tokens': 18,
              'completion_tokens': 12,
            },
          }),
          'data: [DONE]\n\n',
        ]);
      });

      final harness = (await tester.runAsync(
        () => _createRealHarness(llmHttpClient: llmMock),
      ))!;
      addTearDown(() async {
        await tester.runAsync(harness.dispose);
      });

      await tester.runAsync(() async {
        await harness.endpointRepo.saveEndpoint(
          EndpointConfig(
            id: 'ep-primary',
            name: 'Primary Endpoint',
            baseUrl: 'https://primary.chat.test/v1',
            apiKey: 'sk-primary',
            isDefault: true,
            createdAt: t0,
            updatedAt: t0,
          ),
        );
        await harness.endpointRepo.addModel(
          ModelEntry(
            id: 'm-primary',
            endpointId: 'ep-primary',
            modelId: 'primary-chat-70b',
            displayName: 'Primary Chat 70B',
            createdAt: t0,
          ),
        );
        await harness.endpointRepo.saveEndpoint(
          EndpointConfig(
            id: 'ep-aux',
            name: 'Aux Endpoint',
            baseUrl: 'https://aux.fast.test/v1',
            apiKey: 'sk-aux',
            isDefault: false,
            createdAt: t0,
            updatedAt: t0,
          ),
        );
        await harness.endpointRepo.addModel(
          ModelEntry(
            id: 'm-aux',
            endpointId: 'ep-aux',
            modelId: 'aux-mini-3b',
            displayName: 'Aux Mini 3B',
            createdAt: t0,
          ),
        );

        await harness.settingsRepo.saveSettings(
          AppSettings.defaults.copyWith(
            defaultSystemPrompt: 'Be concise and direct.',
            auxEndpointId: 'ep-aux',
            auxModelId: 'aux-mini-3b',
            memoryEnabled: true,
            memoryMaxChars: memoryCap,
            followUpsEnabled: true,
          ),
        );
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: harness.buildOverrides(),
          child: const ChinwagApp(),
        ),
      );
      await _settleWithRealIo(tester);

      final memoryPath = (await tester.runAsync(
        harness.memoryRepo.getMemoryFilePath,
      ))!;

      // Turn 1: Routine trivia -> should_update: false -> memory.md NOT created.
      await tester.enterText(
        find.byKey(const Key('chat_input_field')),
        'What is the boiling point of water?',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('send_or_stop_button')));
      await _waitUntil(tester, () => auxMemoryRequests.length == 1);
      await _settleWithRealIo(tester);

      expect(
        (await tester.runAsync(() => File(memoryPath).exists()))!,
        isFalse,
      );
      expect((await tester.runAsync(harness.memoryRepo.readMemory))!, isEmpty);
      expect(find.byKey(const Key('memory_updated_pill')), findsNothing);
      expect(find.text('Memory updated'), findsNothing);

      final turn1System =
          (primaryPayloads[0]['messages'] as List<dynamic>)
                  .cast<Map<String, dynamic>>()
                  .firstWhere((m) => m['role'] == 'system')['content']
              as String;
      expect(turn1System, 'Be concise and direct.');
      expect(turn1System, isNot(contains('<user_memory>')));

      // Turn 2: Meaningful preference -> should_update: true -> capped memory.md + pill.
      await tester.enterText(
        find.byKey(const Key('chat_input_field')),
        'Remember that my name is Barry, I build Flutter apps on Linux, and I prefer minimal monochrome UIs.',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('send_or_stop_button')));
      await _waitUntil(
        tester,
        () =>
            auxMemoryRequests.length == 2 &&
            find.byKey(const Key('memory_updated_pill')).evaluate().isNotEmpty,
      );
      await _settleWithRealIo(tester);

      // Memory update ran on the Aux model.
      expect(auxMemoryRequests[1].uri.host, 'aux.fast.test');
      expect(auxMemoryRequests[1].auth, 'Bearer sk-aux');
      expect(auxMemoryRequests[1].body['model'], 'aux-mini-3b');

      // memory.md exists on disk and strictly respects memoryMaxChars.
      expect((await tester.runAsync(() => File(memoryPath).exists()))!, isTrue);
      final savedMemory = (await tester.runAsync(
        () => File(memoryPath).readAsString(),
      ))!;
      expect(savedMemory, isNotEmpty);
      expect(savedMemory.length, lessThanOrEqualTo(memoryCap));
      expect(savedMemory, contains('- Name: Barry'));
      expect(
        savedMemory,
        contains('- Builds local-first Flutter apps on Linux'),
      );
      expect(savedMemory, isNot(contains('Extra verbose bullet')));

      // Subtle "Memory updated" pill is shown and opens MemoryEditorScreen on tap.
      expect(find.byKey(const Key('memory_updated_pill')), findsOneWidget);
      expect(find.text('Memory updated'), findsOneWidget);

      await tester.tap(find.byKey(const Key('memory_updated_pill')));
      await _settleWithRealIo(tester);
      expect(find.byKey(const Key('memory_editor_field')), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('memory_editor_field')))
            .controller!
            .text,
        savedMemory,
      );
      await tester.pageBack();
      await _settleWithRealIo(tester);

      // Turn 3: Next turn injects `<user_memory>` into the primary system prompt,
      // and `should_update: false` leaves `memory.md` untouched.
      await tester.enterText(
        find.byKey(const Key('chat_input_field')),
        'How should I structure my settings page?',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('send_or_stop_button')));
      await _waitUntil(tester, () => auxMemoryRequests.length == 3);
      await _settleWithRealIo(tester);

      expect(primaryPayloads.length, 3);
      final turn3System =
          (primaryPayloads[2]['messages'] as List<dynamic>)
                  .cast<Map<String, dynamic>>()
                  .firstWhere((m) => m['role'] == 'system')['content']
              as String;
      expect(turn3System, contains('Be concise and direct.'));
      expect(
        turn3System,
        contains('<user_memory>\n$savedMemory\n</user_memory>'),
      );

      final memoryAfterTurn3 = (await tester.runAsync(
        () => File(memoryPath).readAsString(),
      ))!;
      expect(memoryAfterTurn3, savedMemory);
      expect(find.byKey(const Key('memory_updated_pill')), findsNothing);
    },
  );

  test(
    'createAppOverrides wires memoryRepositoryProvider and postGenerationServiceProvider',
    () async {
      final db = AppDatabase.inMemory(databaseFactory: databaseFactoryFfi);
      await db.database;
      final tempDir = await Directory.systemTemp.createTemp(
        'chinwag_overrides_',
      );
      try {
        final storage = LocalAttachmentStorage(
          baseDirectoryProvider: () async => tempDir,
        );
        final memoryRepo = FileMemoryRepository(
          baseDirectoryProvider: () async => tempDir,
        );
        final container = ProviderContainer(
          overrides: createAppOverrides(
            database: db,
            attachmentStorage: storage,
            mediaBridge: _FakeNativeMediaBridge(),
            memoryRepository: memoryRepo,
          ),
        );
        addTearDown(container.dispose);

        expect(container.read(memoryRepositoryProvider), same(memoryRepo));
        expect(
          container.read(postGenerationServiceProvider),
          isA<PostGenerationServiceImpl>(),
        );
        expect(
          container.read(chatOrchestratorProvider),
          isA<ChatOrchestratorImpl>(),
        );
      } finally {
        await db.close();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    },
  );
}
