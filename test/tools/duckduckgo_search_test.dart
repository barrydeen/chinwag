import 'package:chinwag/features/tools/tools.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const String _ddgHtmlFixture = '''
<!DOCTYPE html>
<html>
<body>
  <div id="links" class="results">
    <div class="result result--ad results_links">
      <h2 class="result__title">
        <a class="result__a" href="https://duckduckgo.com/y.js?ad_provider=bing">Sponsored Ad</a>
      </h2>
      <a class="result__snippet">Buy stuff now</a>
    </div>
    <div class="result results_links results_links_deep web-result">
      <h2 class="result__title">
        <a class="result__a" href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fflutter.dev%2Fdocs&amp;rut=abc123">
          Flutter   Documentation
        </a>
      </h2>
      <a class="result__snippet">
        Build apps for <b>any screen</b> with Flutter.
      </a>
    </div>
    <div class="result results_links results_links_deep web-result">
      <h2 class="result__title">
        <a class="result__a" href="/l/?uddg=https%3A%2F%2Fdart.dev%2Fguides&amp;rut=def456">
          Dart Language Guides
        </a>
      </h2>
      <div class="result__snippet">Official Dart programming guides and tutorials.</div>
    </div>
    <div class="result results_links results_links_deep web-result">
      <h2 class="result__title">
        <a class="result__a" href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fflutter.dev%2Fdocs&amp;rut=dup999">
          Duplicate Flutter Docs
        </a>
      </h2>
      <div class="result__snippet">Duplicate entry should be filtered.</div>
    </div>
  </div>
</body>
</html>
''';

const String _ddgChallengeFixture = '''
<!DOCTYPE html>
<html>
<body>
  <div class="anomaly-modal">
    <p>Unfortunately, bots use DuckDuckGo too. Please complete the following challenge.</p>
  </div>
</body>
</html>
''';

const String _ddgLiteFixture = '''
<!DOCTYPE html>
<html>
<body>
  <table>
    <tr>
      <td>1.</td>
      <td>
        <a rel="nofollow" href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fpub.dev%2Fpackages%2Fhttp" class="result-link">
          http | Dart package
        </a>
      </td>
    </tr>
    <tr>
      <td></td>
      <td class="result-snippet">
        A composable, multi-platform, Future-based API for HTTP requests.
      </td>
    </tr>
    <tr>
      <td>2.</td>
      <td>
        <a rel="nofollow" href="https://example.org/direct-article" class="result-link">
          Direct Link Result
        </a>
      </td>
    </tr>
    <tr>
      <td></td>
      <td class="result-snippet">
        Clean snippet from DuckDuckGo Lite.
      </td>
    </tr>
  </table>
</body>
</html>
''';

void main() {
  group('DuckDuckGoSearchClient', () {
    test(
      'parses HTML results, unwraps uddg URLs, skips ads and duplicates',
      () async {
        final requestedUrls = <Uri>[];
        String? capturedUserAgent;

        final mockClient = MockClient((request) async {
          requestedUrls.add(request.url);
          capturedUserAgent = request.headers['User-Agent'];
          return http.Response(_ddgHtmlFixture, 200);
        });

        final client = DuckDuckGoSearchClient(httpClient: mockClient);
        final results = await client.search('flutter docs', maxResults: 5);

        expect(requestedUrls, hasLength(1));
        expect(requestedUrls.first.host, 'html.duckduckgo.com');
        expect(requestedUrls.first.queryParameters['q'], 'flutter docs');
        expect(capturedUserAgent, contains('Mobile'));

        expect(results, hasLength(2));
        expect(results[0].title, 'Flutter Documentation');
        expect(results[0].url, 'https://flutter.dev/docs');
        expect(results[0].snippet, 'Build apps for any screen with Flutter.');
        expect(results[1].title, 'Dart Language Guides');
        expect(results[1].url, 'https://dart.dev/guides');
        expect(
          results[1].snippet,
          'Official Dart programming guides and tutorials.',
        );
      },
    );

    test(
      'falls back to DuckDuckGo Lite when HTML returns bot challenge',
      () async {
        final requestedHosts = <String>[];

        final mockClient = MockClient((request) async {
          requestedHosts.add(request.url.host);
          if (request.url.host == 'html.duckduckgo.com') {
            return http.Response(_ddgChallengeFixture, 202);
          }
          return http.Response(_ddgLiteFixture, 200);
        });

        final client = DuckDuckGoSearchClient(httpClient: mockClient);
        final results = await client.search('dart http', maxResults: 5);

        expect(requestedHosts, <String>[
          'html.duckduckgo.com',
          'lite.duckduckgo.com',
        ]);
        expect(results, hasLength(2));
        expect(results[0].title, 'http | Dart package');
        expect(results[0].url, 'https://pub.dev/packages/http');
        expect(
          results[0].snippet,
          'A composable, multi-platform, Future-based API for HTTP requests.',
        );
        expect(results[1].title, 'Direct Link Result');
        expect(results[1].url, 'https://example.org/direct-article');
        expect(results[1].snippet, 'Clean snippet from DuckDuckGo Lite.');
      },
    );

    test(
      'falls back to Lite when HTML returns empty results and respects maxResults',
      () async {
        final mockClient = MockClient((request) async {
          if (request.url.host == 'html.duckduckgo.com') {
            return http.Response(
              '<html><body><div>No results</div></body></html>',
              200,
            );
          }
          return http.Response(_ddgLiteFixture, 200);
        });

        final client = DuckDuckGoSearchClient(httpClient: mockClient);
        final results = await client.search('dart http', maxResults: 1);

        expect(results, hasLength(1));
        expect(results.first.url, 'https://pub.dev/packages/http');
      },
    );

    test(
      'returns empty list for blank query without making HTTP calls',
      () async {
        var callCount = 0;
        final mockClient = MockClient((request) async {
          callCount++;
          return http.Response('', 200);
        });

        final client = DuckDuckGoSearchClient(httpClient: mockClient);
        final results = await client.search('   ');

        expect(results, isEmpty);
        expect(callCount, 0);
      },
    );

    test('throws WebSearchException when both HTML and Lite fail', () async {
      final mockClient = MockClient((request) async {
        return http.Response('Service Unavailable', 503);
      });

      final client = DuckDuckGoSearchClient(httpClient: mockClient);

      await expectLater(
        () => client.search('chinwag'),
        throwsA(isA<WebSearchException>()),
      );
    });

    test('throws WebSearchException on timeout', () async {
      final mockClient = MockClient((request) async {
        await Future<void>.delayed(const Duration(milliseconds: 80));
        return http.Response(_ddgHtmlFixture, 200);
      });

      final client = DuckDuckGoSearchClient(
        httpClient: mockClient,
        timeout: const Duration(milliseconds: 10),
      );

      await expectLater(
        () => client.search('slow query'),
        throwsA(isA<WebSearchException>()),
      );
    });

    test(
      'unwrapDuckDuckGoUrl handles redirects, direct links, ads, and invalid schemes',
      () {
        expect(
          DuckDuckGoSearchClient.unwrapDuckDuckGoUrl(
            '//duckduckgo.com/l/?uddg=https%3A%2F%2Fexample.com%2Fa%3Fb%3D1&rut=xyz',
          ),
          'https://example.com/a?b=1',
        );
        expect(
          DuckDuckGoSearchClient.unwrapDuckDuckGoUrl(
            '/l/?uddg=http%3A%2F%2Fexample.org%2Fpage',
          ),
          'http://example.org/page',
        );
        expect(
          DuckDuckGoSearchClient.unwrapDuckDuckGoUrl(
            'https://chinwag.dev/about',
          ),
          'https://chinwag.dev/about',
        );
        expect(
          DuckDuckGoSearchClient.unwrapDuckDuckGoUrl(
            'https://duckduckgo.com/y.js?ad_provider=bing',
          ),
          isNull,
        );
        expect(
          DuckDuckGoSearchClient.unwrapDuckDuckGoUrl('javascript:alert(1)'),
          isNull,
        );
      },
    );
  });
}
