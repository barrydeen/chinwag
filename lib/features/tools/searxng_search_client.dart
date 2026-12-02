import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/interfaces/interfaces.dart';
import '../../core/models/models.dart';
import 'duckduckgo_search_client.dart';

/// SearXNG JSON API search client (`<baseUrl>/search?q=...&format=json`).
class SearxngSearchClient implements WebSearchService {
  SearxngSearchClient({
    http.Client? httpClient,
    this._timeout = const Duration(seconds: 12),
  }) : _client = httpClient ?? http.Client(),
       _ownsClient = httpClient == null;

  final http.Client _client;
  final bool _ownsClient;
  final Duration _timeout;

  @override
  Future<List<ToolSource>> search(
    String query, {
    int maxResults = 5,
    String? searxngBaseUrl,
  }) async {
    final trimmedQuery = query.trim();
    if (trimmedQuery.isEmpty || maxResults <= 0) {
      return const <ToolSource>[];
    }

    final rawBase = searxngBaseUrl?.trim() ?? '';
    if (rawBase.isEmpty) {
      throw const WebSearchException('SearXNG base URL is not configured');
    }

    final searchUri = buildSearchUri(rawBase, trimmedQuery);
    final limit = maxResults.clamp(1, 20);

    try {
      final response = await _client
          .get(
            searchUri,
            headers: const <String, String>{
              'Accept': 'application/json',
              'User-Agent': DuckDuckGoSearchClient.defaultUserAgent,
            },
          )
          .timeout(_timeout);

      if (response.statusCode != 200) {
        throw WebSearchException(
          'SearXNG returned HTTP ${response.statusCode}',
        );
      }

      final bodyText = utf8.decode(response.bodyBytes, allowMalformed: true);
      final decoded = jsonDecode(bodyText);
      if (decoded is! Map<String, dynamic>) {
        throw const WebSearchException('SearXNG returned invalid JSON payload');
      }

      final rawResults = decoded['results'];
      if (rawResults is! List) {
        return const <ToolSource>[];
      }

      final sources = <ToolSource>[];
      final seenUrls = <String>{};

      for (final item in rawResults) {
        if (sources.length >= limit) break;
        if (item is! Map) continue;

        final rawUrl = (item['url'] as String?)?.trim() ?? '';
        final parsedUrl = Uri.tryParse(rawUrl);
        if (parsedUrl == null ||
            (parsedUrl.scheme != 'http' && parsedUrl.scheme != 'https') ||
            parsedUrl.host.isEmpty) {
          continue;
        }

        final normalizedUrl = parsedUrl.toString();
        if (!seenUrls.add(normalizedUrl)) continue;

        final rawTitle = _normalizeText((item['title'] as String?) ?? '');
        final rawSnippet = _normalizeText(
          (item['content'] as String?) ?? (item['snippet'] as String?) ?? '',
        );

        sources.add(
          ToolSource(
            title: rawTitle.isNotEmpty ? rawTitle : normalizedUrl,
            url: normalizedUrl,
            snippet: rawSnippet,
          ),
        );
      }

      return List<ToolSource>.unmodifiable(sources);
    } on WebSearchException {
      rethrow;
    } on TimeoutException catch (e) {
      throw WebSearchException('SearXNG search timed out', e);
    } on FormatException catch (e) {
      throw WebSearchException('SearXNG returned malformed JSON', e);
    } catch (e) {
      throw WebSearchException('SearXNG search failed: $e', e);
    }
  }

  /// Normalizes a user-provided SearXNG base URL into `<base>/search?q=...&format=json`.
  static Uri buildSearchUri(String rawBaseUrl, String query) {
    final trimmed = rawBaseUrl.trim();
    final parsed = Uri.tryParse(trimmed);
    if (parsed == null ||
        (parsed.scheme != 'http' && parsed.scheme != 'https') ||
        parsed.host.isEmpty) {
      throw WebSearchException('Invalid SearXNG base URL: "$rawBaseUrl"');
    }

    var path = parsed.path;
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    final searchPath = path.endsWith('/search') ? path : '$path/search';

    return parsed.replace(
      path: searchPath,
      queryParameters: <String, String>{'q': query, 'format': 'json'},
      fragment: null,
    );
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
