import 'dart:async';
import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

import '../../core/interfaces/interfaces.dart';
import '../../core/models/models.dart';

/// Exception thrown when a web search backend fails.
class WebSearchException implements Exception {
  const WebSearchException(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() => 'WebSearchException: $message';
}

/// Keyless DuckDuckGo web search client that queries DuckDuckGo HTML first
/// and automatically falls back to DuckDuckGo Lite when HTML returns empty,
/// rate-limited, or bot-challenged responses.
class DuckDuckGoSearchClient implements WebSearchService {
  DuckDuckGoSearchClient({
    http.Client? httpClient,
    this._timeout = const Duration(seconds: 12),
  })  : _client = httpClient ?? http.Client(),
        _ownsClient = httpClient == null;

  static const String defaultUserAgent =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36';

  static const Map<String, String> _defaultHeaders = <String, String>{
    'User-Agent': defaultUserAgent,
    'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
    'Accept-Language': 'en-US,en;q=0.9',
  };

  final http.Client _client;
  final bool _ownsClient;
  final Duration _timeout;

  @override
  Future<List<ToolSource>> search(
    String query, {
    int maxResults = 5,
    String? searxngBaseUrl,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty || maxResults <= 0) {
      return const <ToolSource>[];
    }

    final limit = maxResults.clamp(1, 20);
    Object? htmlError;

    try {
      final htmlUri = Uri.https(
        'html.duckduckgo.com',
        '/html/',
        <String, String>{'q': trimmed},
      );
      final response = await _client
          .get(htmlUri, headers: _defaultHeaders)
          .timeout(_timeout);

      if (response.statusCode == 200) {
        final body = _decodeUtf8(response);
        if (!_looksLikeChallenge(body)) {
          final parsed = parseHtmlResults(body, maxResults: limit);
          if (parsed.isNotEmpty) {
            return parsed;
          }
        }
      } else {
        htmlError = WebSearchException(
          'DuckDuckGo HTML returned HTTP ${response.statusCode}',
        );
      }
    } on TimeoutException catch (e) {
      htmlError = WebSearchException('DuckDuckGo HTML timed out', e);
    } catch (e) {
      htmlError = e;
    }

    // Fallback to DuckDuckGo Lite.
    try {
      final liteUri = Uri.https(
        'lite.duckduckgo.com',
        '/lite/',
        <String, String>{'q': trimmed},
      );
      final response = await _client
          .get(liteUri, headers: _defaultHeaders)
          .timeout(_timeout);

      if (response.statusCode != 200) {
        throw WebSearchException(
          'DuckDuckGo Lite returned HTTP ${response.statusCode}',
        );
      }

      final body = _decodeUtf8(response);
      if (_looksLikeChallenge(body)) {
        throw const WebSearchException(
          'DuckDuckGo returned a bot verification challenge',
        );
      }

      return parseLiteResults(body, maxResults: limit);
    } on WebSearchException {
      rethrow;
    } on TimeoutException catch (e) {
      throw WebSearchException('DuckDuckGo search timed out', e);
    } catch (e) {
      if (htmlError is WebSearchException) {
        throw htmlError;
      }
      throw WebSearchException('DuckDuckGo search failed: $e', e);
    }
  }

  /// Parses results from `https://html.duckduckgo.com/html/`.
  static List<ToolSource> parseHtmlResults(
    String htmlBody, {
    int maxResults = 5,
  }) {
    final document = html_parser.parse(htmlBody);
    final results = <ToolSource>[];
    final seenUrls = <String>{};

    final containers = document.querySelectorAll('.result');
    for (final container in containers) {
      if (results.length >= maxResults) break;

      final classes = container.classes;
      if (classes.contains('result--ad') ||
          classes.contains('result--more') ||
          container.attributes.containsKey('data-ad')) {
        continue;
      }

      final link = container.querySelector('a.result__a') ??
          container.querySelector('.result__title a');
      if (link == null) continue;

      final rawHref = link.attributes['href'];
      final resolvedUrl = unwrapDuckDuckGoUrl(rawHref);
      if (resolvedUrl == null || !seenUrls.add(resolvedUrl)) {
        continue;
      }

      final title = _normalizeText(link.text);
      if (title.isEmpty) continue;

      final snippetEl = container.querySelector('.result__snippet');
      final snippet = snippetEl == null ? '' : _normalizeText(snippetEl.text);

      results.add(
        ToolSource(
          title: title,
          url: resolvedUrl,
          snippet: snippet,
        ),
      );
    }

    return List<ToolSource>.unmodifiable(results);
  }

  /// Parses results from `https://lite.duckduckgo.com/lite/`.
  static List<ToolSource> parseLiteResults(
    String htmlBody, {
    int maxResults = 5,
  }) {
    final document = html_parser.parse(htmlBody);
    final results = <ToolSource>[];
    final seenUrls = <String>{};

    final links = document.querySelectorAll('a.result-link');
    for (final link in links) {
      if (results.length >= maxResults) break;

      final rawHref = link.attributes['href'];
      final resolvedUrl = unwrapDuckDuckGoUrl(rawHref);
      if (resolvedUrl == null || !seenUrls.add(resolvedUrl)) {
        continue;
      }

      final title = _normalizeText(link.text);
      if (title.isEmpty) continue;

      final snippet = _findLiteSnippetForLink(link);
      results.add(
        ToolSource(
          title: title,
          url: resolvedUrl,
          snippet: snippet,
        ),
      );
    }

    return List<ToolSource>.unmodifiable(results);
  }

  /// Unwraps DuckDuckGo `/l/?uddg=...` redirect URLs and validates http(s).
  static String? unwrapDuckDuckGoUrl(String? rawHref) {
    if (rawHref == null) return null;
    var trimmed = rawHref.trim();
    if (trimmed.isEmpty) return null;

    if (trimmed.startsWith('//')) {
      trimmed = 'https:$trimmed';
    } else if (trimmed.startsWith('/')) {
      trimmed = 'https://duckduckgo.com$trimmed';
    }

    final uri = Uri.tryParse(trimmed);
    if (uri == null) return null;

    // Filter out DuckDuckGo sponsored/ad redirect links.
    if (uri.host.endsWith('duckduckgo.com') &&
        (uri.path.startsWith('/y.js') ||
            uri.queryParameters.containsKey('ad_provider'))) {
      return null;
    }

    // Unwrap uddg redirect target.
    final uddg = uri.queryParameters['uddg'];
    if (uddg != null && uddg.isNotEmpty) {
      final decoded = uddg.trim();
      final targetUri = Uri.tryParse(decoded);
      if (targetUri != null &&
          (targetUri.scheme == 'http' || targetUri.scheme == 'https') &&
          targetUri.host.isNotEmpty) {
        return targetUri.toString();
      }
      return null;
    }

    if ((uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty) {
      return uri.toString();
    }
    return null;
  }

  static String _findLiteSnippetForLink(dom.Element link) {
    dom.Element? row = link.parent;
    while (row != null && row.localName != 'tr') {
      row = row.parent;
    }
    if (row == null) return '';

    var sibling = row.nextElementSibling;
    var steps = 0;
    while (sibling != null && steps < 3) {
      if (sibling.querySelector('a.result-link') != null) {
        break;
      }
      final snippetEl = sibling.querySelector('.result-snippet') ??
          (sibling.classes.contains('result-snippet') ? sibling : null);
      if (snippetEl != null) {
        return _normalizeText(snippetEl.text);
      }
      sibling = sibling.nextElementSibling;
      steps++;
    }
    return '';
  }

  static bool _looksLikeChallenge(String htmlBody) {
    final lower = htmlBody.toLowerCase();
    return lower.contains('anomaly-modal') ||
        lower.contains('bots use duckduckgo too') ||
        lower.contains('challenge-form') ||
        lower.contains('please complete the following challenge');
  }

  static String _decodeUtf8(http.Response response) {
    return utf8.decode(response.bodyBytes, allowMalformed: true);
  }

  static String _normalizeText(String input) {
    return input.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  void close() {
    if (_ownsClient) {
      _client.close();
    }
  }
}
