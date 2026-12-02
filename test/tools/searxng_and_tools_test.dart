import 'dart:convert';

import 'package:chinwag/core/models/models.dart';
import 'package:chinwag/features/tools/tools.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const String _searxngJsonFixture = '''
{
  "query": "open source llm",
  "results": [
    {
      "title": "Ollama",
      "url": "https://ollama.com/",
      "content": "Get up and running with large language models locally."
    },
    {
      "title": "Invalid FTP Entry",
      "url": "ftp://files.example.com/model.bin",
      "content": "Should be skipped."
    },
    {
      "title": "llama.cpp",
      "url": "https://github.com/ggml-org/llama.cpp",
      "content": "LLM inference in C/C++."
    },
    {
      "title": "Ollama Duplicate",
      "url": "https://ollama.com/",
      "content": "Duplicate URL should be ignored."
    }
  ]
}
''';

const String _webpageHtmlFixture = '''
<!DOCTYPE html>
<html>
<head>
  <title>Chinwag Architecture Overview</title>
  <style>body { color: #111; } .hidden { display: none; }</style>
  <script>console.log("tracking script should be stripped");</script>
</head>
<body>
  <header>
    <nav>Home | Docs | Pricing | Sign In</nav>
  </header>
  <main>
    <h1>Chinwag Local-First Chat</h1>
    <p>Chinwag connects directly to OpenAI-compatible endpoints without telemetry.</p>
    <p>It supports streaming thinking blocks, web search tools, and local media.</p>
  </main>
  <footer>Copyright 2026 Example Corp. All rights reserved.</footer>
</body>
</html>
''';

void main() {
  group('SearxngSearchClient', () {
    test('normalizes base URL and parses JSON results cleanly', () async {
      Uri? requestedUri;
      final mockClient = MockClient((request) async {
        requestedUri = request.url;
        return http.Response(
          _searxngJsonFixture,
          200,
          headers: <String, String>{'content-type': 'application/json'},
        );
      });

      final client = SearxngSearchClient(httpClient: mockClient);
      final results = await client.search(
        'open source llm',
        maxResults: 5,
        searxngBaseUrl: 'https://search.example.net/',
      );

      expect(requestedUri?.scheme, 'https');
      expect(requestedUri?.host, 'search.example.net');
      expect(requestedUri?.path, '/search');
      expect(requestedUri?.queryParameters['q'], 'open source llm');
      expect(requestedUri?.queryParameters['format'], 'json');

      expect(results, hasLength(2));
      expect(results[0].title, 'Ollama');
      expect(results[0].url, 'https://ollama.com/');
      expect(
        results[0].snippet,
        'Get up and running with large language models locally.',
      );
      expect(results[1].title, 'llama.cpp');
      expect(results[1].url, 'https://github.com/ggml-org/llama.cpp');
    });

    test('avoids duplicating /search when already in base URL', () {
      final uri = SearxngSearchClient.buildSearchUri(
        'http://192.168.1.50:8080/search/',
        'flutter',
      );
      expect(uri.path, '/search');
      expect(uri.queryParameters['q'], 'flutter');
      expect(uri.queryParameters['format'], 'json');
    });

    test(
      'throws WebSearchException on invalid base URL or HTTP error',
      () async {
        final mockClient = MockClient((request) async {
          return http.Response('Unauthorized', 401);
        });
        final client = SearxngSearchClient(httpClient: mockClient);

        await expectLater(
          () => client.search('test', searxngBaseUrl: 'not-a-url'),
          throwsA(isA<WebSearchException>()),
        );
        await expectLater(
          () => client.search(
            'test',
            searxngBaseUrl: 'https://search.example.net',
          ),
          throwsA(isA<WebSearchException>()),
        );
      },
    );
  });

  group('WebSearchTool', () {
    test(
      'uses SearXNG when AppSettings.searxngBaseUrl is configured',
      () async {
        final seenHosts = <String>[];
        final mockClient = MockClient((request) async {
          seenHosts.add(request.url.host);
          return http.Response(_searxngJsonFixture, 200);
        });

        final tool = WebSearchTool(httpClient: mockClient);
        final result = await tool.execute('call_1', <String, dynamic>{
          'query': 'open source llm',
          'max_results': 2,
        }, settings: const AppSettings(searxngBaseUrl: 'https://searx.local'));

        expect(seenHosts, <String>['searx.local']);
        expect(result.isError, isFalse);
        expect(result.toolCallId, 'call_1');
        expect(result.toolName, 'web_search');
        expect(result.sources, hasLength(2));
        expect(result.outputText, contains('Ollama'));
        expect(result.outputText, contains('https://ollama.com/'));
        expect(result.displaySummary, '2 results for "open source llm"');
      },
    );

    test('uses DuckDuckGo when searxngBaseUrl is blank', () async {
      final seenHosts = <String>[];
      final mockClient = MockClient((request) async {
        seenHosts.add(request.url.host);
        return http.Response('''
          <div class="result">
            <a class="result__a" href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fexample.com">Example</a>
            <div class="result__snippet">Example snippet.</div>
          </div>
          ''', 200);
      });

      final tool = WebSearchTool(httpClient: mockClient);
      final result = await tool.execute('call_2', <String, dynamic>{
        'query': 'example',
      }, settings: AppSettings.defaults);

      expect(seenHosts, <String>['html.duckduckgo.com']);
      expect(result.isError, isFalse);
      expect(result.sources, hasLength(1));
      expect(result.sources.first.url, 'https://example.com');
    });

    test('returns structured error for missing query', () async {
      final tool = WebSearchTool(
        httpClient: MockClient((_) async => http.Response('', 200)),
      );
      final result = await tool.execute('call_3', <String, dynamic>{
        'query': '   ',
      }, settings: AppSettings.defaults);

      expect(result.isError, isTrue);
      expect(result.outputText, contains('query'));
    });
  });

  group('FetchWebpageTool', () {
    test(
      'strips script/style/nav/header/footer and extracts readable text',
      () async {
        final mockClient = MockClient((request) async {
          return http.Response(
            _webpageHtmlFixture,
            200,
            headers: <String, String>{
              'content-type': 'text/html; charset=utf-8',
            },
          );
        });

        final tool = FetchWebpageTool(httpClient: mockClient);
        final result = await tool.execute('fetch_1', <String, dynamic>{
          'url': 'https://chinwag.dev/overview',
        }, settings: AppSettings.defaults);

        expect(result.isError, isFalse);
        expect(
          result.outputText,
          contains('Title: Chinwag Architecture Overview'),
        );
        expect(result.outputText, contains('Chinwag Local-First Chat'));
        expect(
          result.outputText,
          contains('connects directly to OpenAI-compatible endpoints'),
        );
        expect(result.outputText, isNot(contains('tracking script')));
        expect(result.outputText, isNot(contains('Home | Docs')));
        expect(result.outputText, isNot(contains('Copyright 2026')));
        expect(result.outputText, isNot(contains('display: none')));
        expect(result.sources, hasLength(1));
        expect(result.sources.first.title, 'Chinwag Architecture Overview');
        expect(result.sources.first.url, 'https://chinwag.dev/overview');
      },
    );

    test('blocks non-http(s) URL schemes', () async {
      var networkCalled = false;
      final tool = FetchWebpageTool(
        httpClient: MockClient((_) async {
          networkCalled = true;
          return http.Response('', 200);
        }),
      );

      for (final badUrl in <String>[
        'file:///etc/passwd',
        'javascript:alert(1)',
        'ftp://example.com/file.txt',
        'content://media/external/file/1',
      ]) {
        final result = await tool.execute('fetch_bad', <String, dynamic>{
          'url': badUrl,
        }, settings: AppSettings.defaults);
        expect(
          result.isError,
          isTrue,
          reason: 'Expected $badUrl to be blocked',
        );
        expect(result.outputText, contains('Only http:// and https://'));
      }
      expect(networkCalled, isFalse);
    });

    test(
      'enforces byte cap and output character cap with truncation notice',
      () async {
        final longParagraph = List<String>.filled(
          400,
          'Readable sentence.',
        ).join(' ');
        final html = '<html><body><p>$longParagraph</p></body></html>';

        final tool = FetchWebpageTool(
          httpClient: MockClient((_) async {
            return http.Response(
              html,
              200,
              headers: <String, String>{'content-type': 'text/html'},
            );
          }),
          maxResponseBytes: 2048,
          maxOutputChars: 600,
        );

        final result = await tool.execute('fetch_cap', <String, dynamic>{
          'url': 'https://example.com/long',
        }, settings: AppSettings.defaults);

        expect(result.isError, isFalse);
        expect(result.outputText, contains('[Content truncated]'));
        expect(result.outputText.length, lessThan(800));
      },
    );

    test('rejects unsupported binary content-types and HTTP errors', () async {
      final binaryTool = FetchWebpageTool(
        httpClient: MockClient((_) async {
          return http.Response.bytes(
            <int>[0, 1, 2, 3],
            200,
            headers: <String, String>{'content-type': 'application/pdf'},
          );
        }),
      );
      final binaryResult = await binaryTool.execute(
        'fetch_bin',
        <String, dynamic>{'url': 'https://example.com/doc.pdf'},
        settings: AppSettings.defaults,
      );
      expect(binaryResult.isError, isTrue);
      expect(binaryResult.outputText, contains('binary content type'));

      final errorTool = FetchWebpageTool(
        httpClient: MockClient((_) async => http.Response('Not Found', 404)),
      );
      final errorResult = await errorTool.execute(
        'fetch_404',
        <String, dynamic>{'url': 'https://example.com/missing'},
        settings: AppSettings.defaults,
      );
      expect(errorResult.isError, isTrue);
      expect(errorResult.outputText, contains('HTTP 404'));
    });
  });

  group('GetCurrentTimeTool', () {
    test(
      'returns ISO-8601 date/time, day of week, and timezone offset',
      () async {
        final fixedTime = DateTime.utc(2026, 12, 2, 15, 30, 45);
        final tool = GetCurrentTimeTool(nowProvider: () => fixedTime);

        final result = await tool.execute(
          'time_1',
          const <String, dynamic>{},
          settings: AppSettings.defaults,
        );

        expect(result.isError, isFalse);
        expect(result.toolName, 'get_current_time');
        expect(result.outputText, contains('2026-12-02T15:30:45Z'));
        expect(result.outputText, contains('Day of week: Wednesday'));
        expect(result.outputText, contains('+00:00'));
        expect(result.displaySummary, contains('Wednesday'));
        expect(result.displaySummary, contains('2026-12-02'));
      },
    );

    test('formats positive and negative timezone offsets accurately', () {
      expect(
        GetCurrentTimeTool.formatTimezoneOffset(const Duration(hours: -5)),
        '-05:00',
      );
      expect(
        GetCurrentTimeTool.formatTimezoneOffset(
          const Duration(hours: 5, minutes: 30),
        ),
        '+05:30',
      );
    });
  });

  group('DefaultToolRegistry', () {
    test('registers all 3 built-in tools with valid OpenAI JSON schemas', () {
      final registry = DefaultToolRegistry(
        httpClient: MockClient((_) async => http.Response('', 200)),
      );

      final names = registry.definitions.map((d) => d.name).toList();
      expect(
        names,
        containsAll(<String>[
          'web_search',
          'fetch_webpage',
          'get_current_time',
        ]),
      );
      expect(registry.definitions, hasLength(3));

      for (final def in registry.definitions) {
        final openAi = def.toOpenAiJson();
        expect(openAi['type'], 'function');
        final fn = openAi['function']! as Map<String, Object?>;
        expect(fn['name'], def.name);
        expect(fn['parameters'], isA<Map<String, Object?>>());
      }
    });

    test(
      'executes registered tool and handles unknown/malformed calls defensively',
      () async {
        final fixedTime = DateTime.utc(2026, 12, 2, 9, 5, 0);
        final registry = DefaultToolRegistry(
          httpClient: MockClient((_) async {
            return http.Response(
              jsonEncode(<String, Object?>{
                'results': <Object?>[
                  <String, Object?>{
                    'title': 'Chinwag',
                    'url': 'https://chinwag.dev',
                    'content': 'Local AI chat client.',
                  },
                ],
              }),
              200,
            );
          }),
          nowProvider: () => fixedTime,
        );

        final timeResult = await registry.executeToolCall(
          const ToolCallRecord(
            id: 'tc_1',
            name: 'get_current_time',
            argumentsJson: '',
          ),
          settings: AppSettings.defaults,
        );
        expect(timeResult.isError, isFalse);
        expect(timeResult.outputText, contains('Wednesday'));

        final unknownResult = await registry.executeToolCall(
          const ToolCallRecord(
            id: 'tc_2',
            name: 'non_existent_tool',
            argumentsJson: '{}',
          ),
          settings: AppSettings.defaults,
        );
        expect(unknownResult.isError, isTrue);
        expect(unknownResult.outputText, contains('unknown tool'));

        final badJsonResult = await registry.executeToolCall(
          const ToolCallRecord(
            id: 'tc_3',
            name: 'web_search',
            argumentsJson: '{not valid json',
          ),
          settings: AppSettings.defaults,
        );
        expect(badJsonResult.isError, isTrue);
        expect(badJsonResult.outputText, contains('invalid JSON arguments'));

        final nonObjectJsonResult = await registry.executeToolCall(
          const ToolCallRecord(
            id: 'tc_4',
            name: 'web_search',
            argumentsJson: '["not", "an", "object"]',
          ),
          settings: AppSettings.defaults,
        );
        expect(nonObjectJsonResult.isError, isTrue);
        expect(
          nonObjectJsonResult.outputText,
          contains('Expected a JSON object'),
        );
      },
    );
  });
}
