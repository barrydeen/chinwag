import 'package:chinwag/core/interfaces/interfaces.dart';
import 'package:chinwag/core/models/models.dart';
import 'package:chinwag/features/llm/llm.dart';
import 'package:flutter_test/flutter_test.dart';

class _CapturedCompleteCall {
  const _CapturedCompleteCall({
    required this.endpoint,
    required this.modelId,
    required this.messages,
    required this.temperature,
    required this.maxTokens,
  });

  final EndpointConfig endpoint;
  final String modelId;
  final List<Map<String, dynamic>> messages;
  final double? temperature;
  final int? maxTokens;
}

class _FakeLlmClient implements LlmClient {
  _FakeLlmClient(this._handler);

  final Future<String> Function(_CapturedCompleteCall call) _handler;
  final List<_CapturedCompleteCall> calls = <_CapturedCompleteCall>[];

  @override
  Future<String> completeChat({
    required EndpointConfig endpoint,
    required String modelId,
    required List<Map<String, dynamic>> messages,
    double? temperature,
    int? maxTokens,
    CancellationToken? cancelToken,
  }) async {
    final call = _CapturedCompleteCall(
      endpoint: endpoint,
      modelId: modelId,
      messages: messages,
      temperature: temperature,
      maxTokens: maxTokens,
    );
    calls.add(call);
    return _handler(call);
  }

  @override
  Future<List<RemoteModelInfo>> fetchModels(EndpointConfig endpoint) async =>
      const <RemoteModelInfo>[];

  @override
  Stream<LlmStreamEvent> streamChatCompletion({
    required EndpointConfig endpoint,
    required String modelId,
    required List<ChatMessage> messages,
    String? systemPrompt,
    List<ToolDefinition> tools = const <ToolDefinition>[],
    bool includeUsage = true,
    CancellationToken? cancelToken,
  }) => const Stream<LlmStreamEvent>.empty();
}

class _FakeEndpointRepo implements EndpointRepository {
  final Map<String, EndpointConfig> endpoints = <String, EndpointConfig>{};

  @override
  Future<EndpointConfig?> getEndpoint(String id) async => endpoints[id];

  @override
  Future<void> saveEndpoint(EndpointConfig endpoint) async {
    endpoints[endpoint.id] = endpoint;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSettingsRepo implements SettingsRepository {
  AppSettings current = AppSettings.defaults;

  @override
  Future<AppSettings> loadSettings() async => current;

  @override
  Future<void> saveSettings(AppSettings settings) async {
    current = settings;
  }
}

class _FakeMemoryRepo implements MemoryRepository {
  String stored = '';
  int writeCount = 0;
  int? lastMaxChars;

  @override
  Future<String> readMemory() async => stored;

  @override
  Future<String> writeMemory(String content, {int? maxChars}) async {
    writeCount++;
    lastMaxChars = maxChars;
    var trimmed = content.trim();
    if (maxChars != null && trimmed.length > maxChars) {
      trimmed = trimmed.substring(0, maxChars).trimRight();
    }
    stored = trimmed;
    return stored;
  }

  @override
  Future<void> clearMemory() async {
    stored = '';
  }

  @override
  Future<String> getMemoryFilePath() async => '/tmp/memory.md';
}

EndpointConfig _makeEndpoint(String id, String name, String baseUrl) {
  final now = DateTime.utc(2026, 2, 1);
  return EndpointConfig(
    id: id,
    name: name,
    baseUrl: baseUrl,
    createdAt: now,
    updatedAt: now,
  );
}

ChatMessage _makeMessage(
  String id,
  MessageRole role,
  String content,
  int secondOffset,
) {
  return ChatMessage(
    id: id,
    conversationId: 'c-1',
    role: role,
    content: content,
    createdAt: DateTime.utc(2026, 2, 1, 10, 0, secondOffset),
  );
}

void main() {
  late _FakeEndpointRepo endpointRepo;
  late _FakeSettingsRepo settingsRepo;
  late _FakeMemoryRepo memoryRepo;
  late EndpointConfig mainEndpoint;
  late EndpointConfig auxEndpoint;

  setUp(() async {
    endpointRepo = _FakeEndpointRepo();
    settingsRepo = _FakeSettingsRepo();
    memoryRepo = _FakeMemoryRepo();

    mainEndpoint = _makeEndpoint(
      'ep-main',
      'Main Cloud',
      'https://main.example.com/v1',
    );
    auxEndpoint = _makeEndpoint(
      'ep-aux',
      'Local Fast',
      'http://localhost:11434/v1',
    );

    await endpointRepo.saveEndpoint(mainEndpoint);
    await endpointRepo.saveEndpoint(auxEndpoint);
  });

  group('PostGenerationServiceImpl - Aux model routing & fallback', () {
    test(
      'routes to configured auxiliary endpoint and model when present',
      () async {
        settingsRepo.current = AppSettings.defaults.copyWith(
          auxEndpointId: auxEndpoint.id,
          auxModelId: 'qwen2.5:3b',
        );
        final llm = _FakeLlmClient((_) async => 'Flutter State Management');
        final service = PostGenerationServiceImpl(
          llmClient: llm,
          endpointRepository: endpointRepo,
          settingsRepository: settingsRepo,
          memoryRepository: memoryRepo,
        );

        final title = await service.generateTitle(
          fallbackEndpoint: mainEndpoint,
          fallbackModelId: 'gpt-4o',
          userPrompt: 'Compare Riverpod and Bloc',
          assistantResponse: 'Here is a comparison...',
        );

        expect(title, 'Flutter State Management');
        expect(llm.calls.single.endpoint.id, auxEndpoint.id);
        expect(llm.calls.single.modelId, 'qwen2.5:3b');
      },
    );

    test(
      'falls back to main endpoint and model when aux is unset or endpoint deleted',
      () async {
        final llm = _FakeLlmClient((_) async => 'Fallback Title');
        final service = PostGenerationServiceImpl(
          llmClient: llm,
          endpointRepository: endpointRepo,
          settingsRepository: settingsRepo,
          memoryRepository: memoryRepo,
        );

        // Case 1: aux unset
        await service.generateTitle(
          fallbackEndpoint: mainEndpoint,
          fallbackModelId: 'gpt-4o',
          userPrompt: 'Hello world',
          assistantResponse: 'Hi!',
        );
        expect(llm.calls.last.endpoint.id, mainEndpoint.id);
        expect(llm.calls.last.modelId, 'gpt-4o');

        // Case 2: aux endpoint deleted from repository
        settingsRepo.current = AppSettings.defaults.copyWith(
          auxEndpointId: 'deleted-ep-id',
          auxModelId: 'ghost-model',
        );
        await service.generateTitle(
          fallbackEndpoint: mainEndpoint,
          fallbackModelId: 'gpt-4o',
          userPrompt: 'Hello again',
          assistantResponse: 'Hi again!',
        );
        expect(llm.calls.last.endpoint.id, mainEndpoint.id);
        expect(llm.calls.last.modelId, 'gpt-4o');
      },
    );
  });

  group('PostGenerationServiceImpl - generateTitle', () {
    test(
      'cleans thinking tags, quotes, markdown, prefixes, newlines, and caps at 60 chars',
      () async {
        final responses = <String>[
          '<think>picking a title</think>\n"Title: **SQLite Schema Migrations.**"\nExtra line',
          'A very long conversation title that intentionally goes well past the sixty character maximum limit for sidebar display',
          '   ',
        ];
        var idx = 0;
        final llm = _FakeLlmClient((_) async => responses[idx++]);
        final service = PostGenerationServiceImpl(
          llmClient: llm,
          endpointRepository: endpointRepo,
          settingsRepository: settingsRepo,
          memoryRepository: memoryRepo,
        );

        final t1 = await service.generateTitle(
          fallbackEndpoint: mainEndpoint,
          fallbackModelId: 'm1',
          userPrompt: 'How do SQLite migrations work?',
          assistantResponse: 'Use onUpgrade...',
        );
        expect(t1, 'SQLite Schema Migrations');

        final t2 = await service.generateTitle(
          fallbackEndpoint: mainEndpoint,
          fallbackModelId: 'm1',
          userPrompt: 'Long topic',
          assistantResponse: 'Long answer',
        );
        expect(t2, isNotNull);
        expect(t2!.length, lessThanOrEqualTo(60));
        expect(t2, startsWith('A very long conversation title'));

        final t3 = await service.generateTitle(
          fallbackEndpoint: mainEndpoint,
          fallbackModelId: 'm1',
          userPrompt: 'Empty output test',
          assistantResponse: 'Response',
        );
        expect(t3, isNull);
      },
    );

    test('returns null on LLM error without throwing', () async {
      final llm = _FakeLlmClient(
        (_) async =>
            throw const LlmException('Server unavailable', statusCode: 503),
      );
      final service = PostGenerationServiceImpl(
        llmClient: llm,
        endpointRepository: endpointRepo,
        settingsRepository: settingsRepo,
        memoryRepository: memoryRepo,
      );

      final title = await service.generateTitle(
        fallbackEndpoint: mainEndpoint,
        fallbackModelId: 'm1',
        userPrompt: 'Test',
        assistantResponse: 'Answer',
      );
      expect(title, isNull);
    });
  });

  group('PostGenerationServiceImpl - generateFollowUps', () {
    final sampleMessages = <ChatMessage>[
      _makeMessage('u1', MessageRole.user, 'Explain Dart isolates.', 1),
      _makeMessage(
        'a1',
        MessageRole.assistant,
        'Isolates have separate memory heaps and communicate via ports.',
        2,
      ),
    ];

    test(
      'parses strict JSON object {"questions": [...]} and caps at 3',
      () async {
        final llm = _FakeLlmClient(
          (_) async =>
              '{"questions": ["How do SendPort and ReceivePort work?", "When should I use Isolate.run?", "How do isolates affect memory usage?", "Extra 4th question?"]}',
        );
        final service = PostGenerationServiceImpl(
          llmClient: llm,
          endpointRepository: endpointRepo,
          settingsRepository: settingsRepo,
          memoryRepository: memoryRepo,
        );

        final result = await service.generateFollowUps(
          fallbackEndpoint: mainEndpoint,
          fallbackModelId: 'm1',
          recentMessages: sampleMessages,
        );

        expect(result, const <String>[
          'How do SendPort and ReceivePort work?',
          'When should I use Isolate.run?',
          'How do isolates affect memory usage?',
        ]);
      },
    );

    test(
      'parses top-level JSON array and strips thinking tags + code fences',
      () async {
        final llm = _FakeLlmClient(
          (_) async =>
              '<think>Brainstorming follow-ups...</think>\n'
              '```json\n'
              '["Can isolates share immutable data?", "Can isolates share immutable data?", "How to cancel a running isolate?", "What is compute() in Flutter?"]\n'
              '```',
        );
        final service = PostGenerationServiceImpl(
          llmClient: llm,
          endpointRepository: endpointRepo,
          settingsRepository: settingsRepo,
          memoryRepository: memoryRepo,
        );

        final result = await service.generateFollowUps(
          fallbackEndpoint: mainEndpoint,
          fallbackModelId: 'm1',
          recentMessages: sampleMessages,
        );

        expect(result, const <String>[
          'Can isolates share immutable data?',
          'How to cancel a running isolate?',
          'What is compute() in Flutter?',
        ]);
      },
    );

    test(
      'falls back to numbered/bulleted lines when local model ignores JSON',
      () async {
        final llm = _FakeLlmClient(
          (_) async =>
              'Here are 3 follow-up questions:\n'
              '1. How do I pass large byte buffers without copying?\n'
              '2. What happens when an isolate throws an unhandled exception?\n'
              '3. How do isolates compare to OS threads?',
        );
        final service = PostGenerationServiceImpl(
          llmClient: llm,
          endpointRepository: endpointRepo,
          settingsRepository: settingsRepo,
          memoryRepository: memoryRepo,
        );

        final result = await service.generateFollowUps(
          fallbackEndpoint: mainEndpoint,
          fallbackModelId: 'm1',
          recentMessages: sampleMessages,
        );

        expect(result, const <String>[
          'How do I pass large byte buffers without copying?',
          'What happens when an isolate throws an unhandled exception?',
          'How do isolates compare to OS threads?',
        ]);
      },
    );

    test('caps long message context so large PDFs do not bloat prompt', () async {
      final hugeText = List<String>.filled(4000, 'A').join();
      final llm = _FakeLlmClient(
        (_) async => '{"questions": ["Q1?", "Q2?", "Q3?"]}',
      );
      final service = PostGenerationServiceImpl(
        llmClient: llm,
        endpointRepository: endpointRepo,
        settingsRepository: settingsRepo,
        memoryRepository: memoryRepo,
      );

      await service.generateFollowUps(
        fallbackEndpoint: mainEndpoint,
        fallbackModelId: 'm1',
        recentMessages: <ChatMessage>[
          _makeMessage('u1', MessageRole.user, hugeText, 1),
          _makeMessage('a1', MessageRole.assistant, hugeText, 2),
        ],
      );

      final userContent = llm.calls.single.messages.last['content'] as String;
      // Two messages capped at 1500 chars each + headers should be well under 3200 chars.
      expect(userContent.length, lessThan(3200));
    });

    test('returns empty list when disabled, cancelled, or on error', () async {
      final llm = _FakeLlmClient(
        (_) async => throw const LlmException('Network failure'),
      );
      final service = PostGenerationServiceImpl(
        llmClient: llm,
        endpointRepository: endpointRepo,
        settingsRepository: settingsRepo,
        memoryRepository: memoryRepo,
      );

      // Disabled in settings -> skips LLM call completely.
      settingsRepo.current = AppSettings.defaults.copyWith(
        followUpsEnabled: false,
      );
      expect(
        await service.generateFollowUps(
          fallbackEndpoint: mainEndpoint,
          fallbackModelId: 'm1',
          recentMessages: sampleMessages,
        ),
        isEmpty,
      );
      expect(llm.calls, isEmpty);

      // Re-enabled, but LLM throws -> returns empty list cleanly.
      settingsRepo.current = AppSettings.defaults.copyWith(
        followUpsEnabled: true,
      );
      expect(
        await service.generateFollowUps(
          fallbackEndpoint: mainEndpoint,
          fallbackModelId: 'm1',
          recentMessages: sampleMessages,
        ),
        isEmpty,
      );
      expect(llm.calls, hasLength(1));

      // Cancelled token -> skips LLM.
      final cancelled = CancellationToken()..cancel();
      expect(
        await service.generateFollowUps(
          fallbackEndpoint: mainEndpoint,
          fallbackModelId: 'm1',
          recentMessages: sampleMessages,
          cancelToken: cancelled,
        ),
        isEmpty,
      );
      expect(llm.calls, hasLength(1));
    });
  });

  group('PostGenerationServiceImpl - maybeUpdateMemory', () {
    test('skips LLM call when memoryEnabled is false', () async {
      memoryRepo.stored = '- Existing fact';
      settingsRepo.current = AppSettings.defaults.copyWith(
        memoryEnabled: false,
      );

      final llm = _FakeLlmClient(
        (_) async => '{"should_update": true, "memory": "- New"}',
      );
      final service = PostGenerationServiceImpl(
        llmClient: llm,
        endpointRepository: endpointRepo,
        settingsRepository: settingsRepo,
        memoryRepository: memoryRepo,
      );

      final result = await service.maybeUpdateMemory(
        fallbackEndpoint: mainEndpoint,
        fallbackModelId: 'm1',
        userPrompt: 'Remember that I love Rust.',
        assistantResponse: 'Noted!',
      );

      expect(result.updated, isFalse);
      expect(result.memory, '- Existing fact');
      expect(result.reason, 'Memory disabled');
      expect(llm.calls, isEmpty);
      expect(memoryRepo.writeCount, 0);
    });

    test('performs no-op when model decides should_update: false', () async {
      memoryRepo.stored = '- Name: Barry';
      final llm = _FakeLlmClient(
        (_) async => '{"should_update": false, "reason": "Transient question"}',
      );
      final service = PostGenerationServiceImpl(
        llmClient: llm,
        endpointRepository: endpointRepo,
        settingsRepository: settingsRepo,
        memoryRepository: memoryRepo,
      );

      final result = await service.maybeUpdateMemory(
        fallbackEndpoint: mainEndpoint,
        fallbackModelId: 'm1',
        userPrompt: 'What is the capital of France?',
        assistantResponse: 'Paris.',
      );

      expect(result.updated, isFalse);
      expect(result.memory, '- Name: Barry');
      expect(result.reason, 'Transient question');
      expect(memoryRepo.writeCount, 0);
      expect(memoryRepo.stored, '- Name: Barry');
    });

    test(
      'writes updated memory with maxChars enforcement when should_update: true',
      () async {
        memoryRepo.stored = '- Name: Barry';
        settingsRepo.current = AppSettings.defaults.copyWith(
          memoryEnabled: true,
          memoryMaxChars: 250,
        );

        final longMemory =
            '- Name: Barry\n- Builds cross-platform Flutter apps on Linux\n'
            '- ${List<String>.filled(240, 'x').join()}';

        final llm = _FakeLlmClient(
          (_) async =>
              '<think>Durable user profile info.</think>\n'
              '```json\n'
              '{"should_update": true, "memory": "${longMemory.replaceAll('\n', r'\n')}", "reason": "Added tech stack"}\n'
              '```',
        );
        final service = PostGenerationServiceImpl(
          llmClient: llm,
          endpointRepository: endpointRepo,
          settingsRepository: settingsRepo,
          memoryRepository: memoryRepo,
        );

        final result = await service.maybeUpdateMemory(
          fallbackEndpoint: mainEndpoint,
          fallbackModelId: 'm1',
          userPrompt: 'I build cross-platform Flutter apps on Linux.',
          assistantResponse: 'Great stack!',
        );

        expect(result.updated, isTrue);
        expect(result.reason, 'Added tech stack');
        expect(memoryRepo.writeCount, 1);
        expect(memoryRepo.lastMaxChars, 250);
        expect(result.memory.length, lessThanOrEqualTo(250));
        expect(result.memory, contains('Flutter apps on Linux'));
        expect(memoryRepo.stored, result.memory);
      },
    );

    test(
      'does not write when candidate memory matches existing memory after normalization',
      () async {
        memoryRepo.stored = '- Name: Barry\n- Uses Arch Linux';
        final llm = _FakeLlmClient(
          (_) async =>
              '{"should_update": true, "memory": "  - Name: Barry\\r\\n- Uses Arch Linux  ", "reason": "Same"}',
        );
        final service = PostGenerationServiceImpl(
          llmClient: llm,
          endpointRepository: endpointRepo,
          settingsRepository: settingsRepo,
          memoryRepository: memoryRepo,
        );

        final result = await service.maybeUpdateMemory(
          fallbackEndpoint: mainEndpoint,
          fallbackModelId: 'm1',
          userPrompt: 'Still on Arch Linux.',
          assistantResponse: 'Nice!',
        );

        expect(result.updated, isFalse);
        expect(memoryRepo.writeCount, 0);
      },
    );

    test(
      'preserves existing memory cleanly on malformed JSON or empty candidate',
      () async {
        memoryRepo.stored = '- Important existing fact';
        final responses = <String>[
          'Sorry, I cannot output JSON right now.',
          '{"should_update": true, "memory": "   "}',
          '{"should_update": "yes", "memory": "- Corrupted"}',
        ];
        var idx = 0;
        final llm = _FakeLlmClient((_) async => responses[idx++]);
        final service = PostGenerationServiceImpl(
          llmClient: llm,
          endpointRepository: endpointRepo,
          settingsRepository: settingsRepo,
          memoryRepository: memoryRepo,
        );

        for (var i = 0; i < responses.length; i++) {
          final result = await service.maybeUpdateMemory(
            fallbackEndpoint: mainEndpoint,
            fallbackModelId: 'm1',
            userPrompt: 'Some user message $i',
            assistantResponse: 'Some answer $i',
          );
          expect(result.updated, isFalse);
          expect(result.memory, '- Important existing fact');
        }

        expect(memoryRepo.writeCount, 0);
        expect(memoryRepo.stored, '- Important existing fact');
      },
    );
  });
}
