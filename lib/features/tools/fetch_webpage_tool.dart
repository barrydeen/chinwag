import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

import '../../core/interfaces/interfaces.dart';
import '../../core/models/models.dart';
import 'duckduckgo_search_client.dart';

/// Client-side `fetch_webpage` tool that fetches an HTTP/HTTPS page with
/// timeout and byte cap, strips boilerplate HTML elements, and extracts clean
/// readable text capped to ~8,000 characters.
class FetchWebpageTool implements AgentTool {
  FetchWebpageTool({
    http.Client? httpClient,
    this._timeout = const Duration(seconds: 15),
    this._maxResponseBytes = defaultMaxResponseBytes,
    this._maxOutputChars = defaultMaxOutputChars,
  })  : _client = httpClient ?? http.Client(),
        _ownsClient = httpClient == null;

  static const String toolName = 'fetch_webpage';
  static const int defaultMaxResponseBytes = 512 * 1024;
  static const int defaultMaxOutputChars = 8000;

  static const ToolDefinition toolDefinition = ToolDefinition(
    name: toolName,
    description:
        'Fetch an HTTP or HTTPS webpage and extract its clean readable text '
        'content. Use after web_search to inspect a specific page.',
    parametersSchema: <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'url': <String, Object?>{
          'type': 'string',
          'description': 'The http:// or https:// URL to fetch.',
        },
        'max_chars': <String, Object?>{
          'type': 'integer',
          'description':
              'Maximum characters of extracted text to return (500 to 16000, default 8000).',
          'minimum': 500,
          'maximum': 16000,
        },
      },
      'required': <String>['url'],
    },
  );

  static const Set<String> _stripSelectorTags = <String>{
    'script',
    'style',
    'noscript',
    'nav',
    'header',
    'footer',
    'svg',
    'iframe',
    'template',
  };

  static const Set<String> _blockTags = <String>{
    'p',
    'div',
    'section',
    'article',
    'main',
    'blockquote',
    'pre',
    'li',
    'tr',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'dt',
    'dd',
  };

  final http.Client _client;
  final bool _ownsClient;
  final Duration _timeout;
  final int _maxResponseBytes;
  final int _maxOutputChars;

  @override
  ToolDefinition get definition => toolDefinition;

  @override
  Future<ToolExecutionResult> execute(
    String toolCallId,
    Map<String, dynamic> arguments, {
    required AppSettings settings,
  }) async {
    final rawUrl = arguments['url'];
    final urlText = rawUrl is String ? rawUrl.trim() : '';
    if (urlText.isEmpty) {
      return ToolExecutionResult(
        toolCallId: toolCallId,
        toolName: toolName,
        outputText: 'Error: missing or empty required argument "url".',
        displaySummary: 'Missing URL',
        isError: true,
      );
    }

    final uri = Uri.tryParse(urlText);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      return ToolExecutionResult(
        toolCallId: toolCallId,
        toolName: toolName,
        outputText:
            'Error: blocked URL "$urlText". Only http:// and https:// URLs are allowed.',
        displaySummary: 'Unsupported URL scheme',
        isError: true,
      );
    }

    final effectiveMaxChars = _parseMaxChars(
      arguments['max_chars'],
      fallback: _maxOutputChars,
    );

    try {
      final request = http.Request('GET', uri)
        ..headers.addAll(const <String, String>{
          'User-Agent': DuckDuckGoSearchClient.defaultUserAgent,
          'Accept':
              'text/html,application/xhtml+xml,text/plain;q=0.9,*/*;q=0.8',
          'Accept-Language': 'en-US,en;q=0.9',
        });

      final streamed = await _client.send(request).timeout(_timeout);
      if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
        // Drain stream quietly to avoid socket leaks.
        await streamed.stream.drain<void>().timeout(
              const Duration(seconds: 2),
              onTimeout: () {},
            );
        return ToolExecutionResult(
          toolCallId: toolCallId,
          toolName: toolName,
          outputText:
              'Failed to fetch $uri: HTTP ${streamed.statusCode}.',
          displaySummary: 'HTTP ${streamed.statusCode} (${uri.host})',
          isError: true,
        );
      }

      final contentType = (streamed.headers['content-type'] ?? '').toLowerCase();
      if (_isUnsupportedBinaryContentType(contentType)) {
        await streamed.stream.drain<void>().timeout(
              const Duration(seconds: 2),
              onTimeout: () {},
            );
        return ToolExecutionResult(
          toolCallId: toolCallId,
          toolName: toolName,
          outputText:
              'Cannot extract text from binary content type "$contentType" at $uri.',
          displaySummary: 'Unsupported content type',
          isError: true,
        );
      }

      final readResult = await _readBoundedBytes(
        streamed.stream,
        maxBytes: _maxResponseBytes,
        timeout: _timeout,
      );

      final rawBody = utf8.decode(readResult.bytes, allowMalformed: true);
      final isHtml = contentType.contains('text/html') ||
          contentType.contains('application/xhtml+xml') ||
          (contentType.isEmpty && _looksLikeHtml(rawBody));

      String title = '';
      String extracted;
      if (isHtml) {
        final parsed = extractReadableHtml(rawBody);
        title = parsed.title;
        extracted = parsed.text;
      } else {
        extracted = _normalizePlainText(rawBody);
      }

      var truncated = readResult.truncated;
      if (extracted.length > effectiveMaxChars) {
        extracted = extracted.substring(0, effectiveMaxChars).trimRight();
        truncated = true;
      }

      final buffer = StringBuffer();
      if (title.isNotEmpty) {
        buffer.writeln('Title: $title');
      }
      buffer
        ..writeln('URL: $uri')
        ..writeln();

      if (extracted.isEmpty) {
        buffer.write('[Page contained no readable text content.]');
      } else {
        buffer.write(extracted);
        if (truncated) {
          buffer.write('\n\n[Content truncated]');
        }
      }

      final sourceTitle = title.isNotEmpty ? title : uri.host;
      final snippet = _makeSnippet(extracted);
      return ToolExecutionResult(
        toolCallId: toolCallId,
        toolName: toolName,
        outputText: buffer.toString(),
        displaySummary: 'Fetched ${uri.host}',
        sources: <ToolSource>[
          ToolSource(
            title: sourceTitle,
            url: uri.toString(),
            snippet: snippet,
          ),
        ],
      );
    } on TimeoutException {
      return ToolExecutionResult(
        toolCallId: toolCallId,
        toolName: toolName,
        outputText: 'Timed out while fetching $uri.',
        displaySummary: 'Fetch timed out',
        isError: true,
      );
    } catch (e) {
      return ToolExecutionResult(
        toolCallId: toolCallId,
        toolName: toolName,
        outputText: 'Failed to fetch $uri: $e',
        displaySummary: 'Fetch failed',
        isError: true,
      );
    }
  }

  /// Extracts `<title>` and clean body text from HTML after stripping noisy tags.
  static ({String title, String text}) extractReadableHtml(String htmlBody) {
    final document = html_parser.parse(htmlBody);
    final rawTitle = document.querySelector('title')?.text ?? '';
    final title = rawTitle.replaceAll(RegExp(r'\s+'), ' ').trim();

    for (final tag in _stripSelectorTags) {
      for (final element in document.querySelectorAll(tag)) {
        element.remove();
      }
    }

    final root = document.body ?? document.documentElement;
    if (root == null) {
      return (title: title, text: '');
    }

    final buffer = StringBuffer();
    _writeReadableNodes(root, buffer);
    return (
      title: title,
      text: _normalizePlainText(buffer.toString()),
    );
  }

  static void _writeReadableNodes(dom.Node node, StringBuffer buffer) {
    if (node is dom.Text) {
      final cleaned = node.text.replaceAll(RegExp(r'[ \t\r\n]+'), ' ');
      if (cleaned.trim().isNotEmpty) {
        buffer.write(cleaned);
      }
      return;
    }

    if (node is dom.Element) {
      final tag = node.localName?.toLowerCase() ?? '';
      if (_stripSelectorTags.contains(tag)) return;

      if (tag == 'br') {
        buffer.write('\n');
        return;
      }

      final isBlock = _blockTags.contains(tag);
      if (isBlock) {
        buffer.write('\n');
      }

      for (final child in node.nodes) {
        _writeReadableNodes(child, buffer);
      }

      if (isBlock) {
        buffer.write('\n');
      }
    }
  }

  static Future<({Uint8List bytes, bool truncated})> _readBoundedBytes(
    http.ByteStream stream, {
    required int maxBytes,
    required Duration timeout,
  }) async {
    final builder = BytesBuilder(copy: false);
    var truncated = false;
    final completer = Completer<({Uint8List bytes, bool truncated})>();

    late StreamSubscription<List<int>> sub;
    sub = stream.listen(
      (chunk) {
        if (completer.isCompleted) return;
        final remaining = maxBytes - builder.length;
        if (remaining <= 0) {
          truncated = true;
          sub.cancel();
          completer.complete((bytes: builder.takeBytes(), truncated: true));
          return;
        }
        if (chunk.length > remaining) {
          builder.add(chunk.sublist(0, remaining));
          truncated = true;
          sub.cancel();
          completer.complete((bytes: builder.takeBytes(), truncated: true));
          return;
        }
        builder.add(chunk);
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!completer.isCompleted) {
          completer.completeError(error, stackTrace);
        }
      },
      onDone: () {
        if (!completer.isCompleted) {
          completer.complete((bytes: builder.takeBytes(), truncated: truncated));
        }
      },
      cancelOnError: true,
    );

    return completer.future.timeout(
      timeout,
      onTimeout: () {
        sub.cancel();
        throw TimeoutException('Response body read timed out');
      },
    );
  }

  static bool _isUnsupportedBinaryContentType(String contentType) {
    if (contentType.isEmpty) return false;
    return contentType.startsWith('image/') ||
        contentType.startsWith('video/') ||
        contentType.startsWith('audio/') ||
        contentType.startsWith('application/pdf') ||
        contentType.startsWith('application/zip') ||
        contentType.startsWith('application/octet-stream');
  }

  static bool _looksLikeHtml(String text) {
    final sample = text.trimLeft().toLowerCase();
    return sample.startsWith('<!doctype html') ||
        sample.startsWith('<html') ||
        sample.contains('<body');
  }

  static String _normalizePlainText(String input) {
    final lines = input
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n')
        .map((line) => line.replaceAll(RegExp(r'[ \t]+'), ' ').trim())
        .toList();

    final normalized = <String>[];
    var previousBlank = false;
    for (final line in lines) {
      if (line.isEmpty) {
        if (!previousBlank && normalized.isNotEmpty) {
          normalized.add('');
          previousBlank = true;
        }
      } else {
        normalized.add(line);
        previousBlank = false;
      }
    }
    return normalized.join('\n').trim();
  }

  static String _makeSnippet(String text) {
    final singleLine = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (singleLine.length <= 180) return singleLine;
    return '${singleLine.substring(0, 177).trimRight()}...';
  }

  static int _parseMaxChars(Object? raw, {required int fallback}) {
    int? parsed;
    if (raw is int) {
      parsed = raw;
    } else if (raw is num) {
      parsed = raw.toInt();
    } else if (raw is String) {
      parsed = int.tryParse(raw.trim());
    }
    return (parsed ?? fallback).clamp(500, 16000);
  }

  void close() {
    if (_ownsClient) {
      _client.close();
    }
  }
}
