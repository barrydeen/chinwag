import 'package:http/http.dart' as http;

import '../../core/interfaces/interfaces.dart';
import '../../core/models/models.dart';
import 'duckduckgo_search_client.dart';
import 'searxng_search_client.dart';

/// Client-side `web_search` tool that routes to SearXNG when
/// `AppSettings.searxngBaseUrl` is configured, or falls back to DuckDuckGo.
class WebSearchTool implements AgentTool {
  WebSearchTool({
    WebSearchService? duckDuckGoClient,
    WebSearchService? searxngClient,
    http.Client? httpClient,
  })  : _duckDuckGoClient =
            duckDuckGoClient ?? DuckDuckGoSearchClient(httpClient: httpClient),
        _searxngClient =
            searxngClient ?? SearxngSearchClient(httpClient: httpClient);

  static const String toolName = 'web_search';

  static const ToolDefinition toolDefinition = ToolDefinition(
    name: toolName,
    description:
        'Search the public web for recent information, documentation, news, '
        'or facts. Returns top result titles, URLs, and snippets.',
    parametersSchema: <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'query': <String, Object?>{
          'type': 'string',
          'description': 'The search query string.',
        },
        'max_results': <String, Object?>{
          'type': 'integer',
          'description':
              'Maximum number of search results to return (1 to 10, default 5).',
          'minimum': 1,
          'maximum': 10,
        },
      },
      'required': <String>['query'],
    },
  );

  final WebSearchService _duckDuckGoClient;
  final WebSearchService _searxngClient;

  @override
  ToolDefinition get definition => toolDefinition;

  @override
  Future<ToolExecutionResult> execute(
    String toolCallId,
    Map<String, dynamic> arguments, {
    required AppSettings settings,
  }) async {
    final rawQuery = arguments['query'];
    final query = rawQuery is String ? rawQuery.trim() : '';
    if (query.isEmpty) {
      return ToolExecutionResult(
        toolCallId: toolCallId,
        toolName: toolName,
        outputText: 'Error: missing or empty required argument "query".',
        displaySummary: 'Missing search query',
        isError: true,
      );
    }

    final maxResults = _parseMaxResults(arguments['max_results']);
    final searxngUrl = settings.searxngBaseUrl.trim();
    final useSearxng = searxngUrl.isNotEmpty;

    try {
      final results = useSearxng
          ? await _searxngClient.search(
              query,
              maxResults: maxResults,
              searxngBaseUrl: searxngUrl,
            )
          : await _duckDuckGoClient.search(
              query,
              maxResults: maxResults,
            );

      if (results.isEmpty) {
        return ToolExecutionResult(
          toolCallId: toolCallId,
          toolName: toolName,
          outputText: 'No web search results found for "$query".',
          displaySummary: '0 results for "$query"',
          sources: const <ToolSource>[],
        );
      }

      final buffer = StringBuffer()
        ..writeln('Search results for "$query":');
      for (var i = 0; i < results.length; i++) {
        final source = results[i];
        buffer
          ..writeln()
          ..writeln('${i + 1}. ${source.title}')
          ..writeln('   URL: ${source.url}');
        if (source.snippet.isNotEmpty) {
          buffer.writeln('   Snippet: ${source.snippet}');
        }
      }

      final countLabel = results.length == 1 ? '1 result' : '${results.length} results';
      return ToolExecutionResult(
        toolCallId: toolCallId,
        toolName: toolName,
        outputText: buffer.toString().trimRight(),
        displaySummary: '$countLabel for "$query"',
        sources: List<ToolSource>.unmodifiable(results),
      );
    } on WebSearchException catch (e) {
      return ToolExecutionResult(
        toolCallId: toolCallId,
        toolName: toolName,
        outputText: 'Web search failed: ${e.message}',
        displaySummary: 'Search failed',
        isError: true,
      );
    } catch (e) {
      return ToolExecutionResult(
        toolCallId: toolCallId,
        toolName: toolName,
        outputText: 'Web search failed: $e',
        displaySummary: 'Search failed',
        isError: true,
      );
    }
  }

  static int _parseMaxResults(Object? raw) {
    int? parsed;
    if (raw is int) {
      parsed = raw;
    } else if (raw is num) {
      parsed = raw.toInt();
    } else if (raw is String) {
      parsed = int.tryParse(raw.trim());
    }
    return (parsed ?? 5).clamp(1, 10);
  }
}
