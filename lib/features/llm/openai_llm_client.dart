import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../core/interfaces/interfaces.dart';
import '../../core/models/models.dart';
import 'openai_payload_builder.dart';
import 'sse_parser.dart';
import 'thinking_stream_parser.dart';

/// Accumulates streamed OpenAI `delta.tool_calls` fragments by index into
/// finalized [ToolCallRecord] entries.
class ToolCallDeltaAccumulator {
  final Map<int, _PendingToolCall> _entries = <int, _PendingToolCall>{};

  bool get isEmpty => _entries.isEmpty;

  bool get isNotEmpty => _entries.isNotEmpty;

  /// Incorporates a streamed [ToolCallDeltaEvent].
  void addDelta(ToolCallDeltaEvent delta) {
    final entry = _entries.putIfAbsent(
      delta.index,
      () => _PendingToolCall(index: delta.index),
    );
    if (delta.id != null && delta.id!.isNotEmpty) {
      entry.id = delta.id!;
    }
    if (delta.name != null && delta.name!.isNotEmpty) {
      entry.nameBuffer.write(delta.name!);
    }
    if (delta.argumentsDelta != null && delta.argumentsDelta!.isNotEmpty) {
      entry.argumentsBuffer.write(delta.argumentsDelta!);
    }
  }

  /// Returns accumulated tool calls ordered by stream index.
  List<ToolCallRecord> buildRecords() {
    if (_entries.isEmpty) return const <ToolCallRecord>[];
    final sortedKeys = _entries.keys.toList()..sort();
    return List<ToolCallRecord>.unmodifiable(
      sortedKeys.map((key) => _entries[key]!.toRecord()),
    );
  }

  void clear() => _entries.clear();
}

class _PendingToolCall {
  _PendingToolCall({required this.index});

  final int index;
  String? id;
  final StringBuffer nameBuffer = StringBuffer();
  final StringBuffer argumentsBuffer = StringBuffer();

  ToolCallRecord toRecord() {
    final rawArgs = argumentsBuffer.toString().trim();
    return ToolCallRecord(
      id: (id != null && id!.isNotEmpty) ? id! : 'call_$index',
      name: nameBuffer.toString().trim(),
      argumentsJson: rawArgs.isEmpty ? '{}' : rawArgs,
    );
  }
}

/// OpenAI-compatible HTTP + SSE implementation of [LlmClient].
///
/// Supports `GET /models`, streaming `POST /chat/completions` with automatic
/// `stream_options` fallback on HTTP 400/422, structured + inline thinking
/// extraction, streamed tool-call delta emission, and cooperative cancellation.
class OpenAiLlmClient implements LlmClient {
  OpenAiLlmClient({
    http.Client? httpClient,
    this._endpointRepository,
    OpenAiPayloadBuilder? payloadBuilder,
    SseParser? sseParser,
    this._requestTimeout = const Duration(seconds: 60),
  }) : _injectedClient = httpClient,
       _payloadBuilder = payloadBuilder ?? const OpenAiPayloadBuilder(),
       _sseParser = sseParser ?? const SseParser();

  final http.Client? _injectedClient;
  final EndpointRepository? _endpointRepository;
  final OpenAiPayloadBuilder _payloadBuilder;
  final SseParser _sseParser;
  final Duration _requestTimeout;

  @override
  Future<List<RemoteModelInfo>> fetchModels(EndpointConfig endpoint) async {
    final uri = _buildEndpointUri(endpoint, '/models');
    final client = _injectedClient ?? http.Client();
    final ownsClient = _injectedClient == null;

    try {
      final response = await client
          .get(
            uri,
            headers: _buildHeaders(endpoint, accept: 'application/json'),
          )
          .timeout(_requestTimeout);

      if (response.statusCode < 200 || response.statusCode >= 300) {
        final msg =
            _extractErrorMessage(response.body) ??
            'Server returned HTTP ${response.statusCode} while fetching models.';
        throw LlmException(
          msg,
          statusCode: response.statusCode,
          responseBody: response.body,
        );
      }

      return _parseModelsResponse(response.body);
    } on LlmException {
      rethrow;
    } on TimeoutException {
      throw const LlmException('Timed out waiting for model list.');
    } catch (error) {
      throw LlmException('Failed to fetch models: $error');
    } finally {
      if (ownsClient) {
        client.close();
      }
    }
  }

  static final RegExp _strayClosingTagPattern = RegExp(
    r'</(?:think|thought|reasoning)>',
    caseSensitive: false,
  );

  /// Strips leading and inline reasoning tag blocks (`<think>...</think>`,
  /// `<thought>...</thought>`, `<reasoning>...</reasoning>`, case-insensitive)
  /// from a completed response string so auxiliary reasoning models return
  /// clean, parseable text.
  static String stripReasoningBlocks(String raw) {
    if (raw.isEmpty) return '';
    final parser = ThinkingStreamParser();
    final buffer = StringBuffer();
    for (final event in parser.addContent(raw)) {
      if (event is ContentDeltaEvent) {
        buffer.write(event.delta);
      }
    }
    for (final event in parser.flush()) {
      if (event is ContentDeltaEvent) {
        buffer.write(event.delta);
      }
    }

    var result = buffer.toString();
    // Some local reasoning templates inject `<think>` into the prompt, so the
    // completion begins with reasoning followed by an unmatched `</think>`.
    final matches = _strayClosingTagPattern.allMatches(result).toList();
    if (matches.isNotEmpty) {
      result = result.substring(matches.last.end);
    }
    return result;
  }

  @override
  Future<String> completeChat({
    required EndpointConfig endpoint,
    required String modelId,
    required List<Map<String, dynamic>> messages,
    double? temperature,
    int? maxTokens,
    CancellationToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      throw const LlmException('Request cancelled.', isCancelled: true);
    }

    final uri = _buildEndpointUri(endpoint, '/chat/completions');
    final client = _injectedClient ?? http.Client();
    final ownsClient = _injectedClient == null;
    var clientClosed = false;

    void closeOwnedClient() {
      if (ownsClient && !clientClosed) {
        clientClosed = true;
        client.close();
      }
    }

    final payload = <String, Object?>{
      'model': modelId,
      'messages': messages,
      'stream': false,
      'temperature': ?temperature,
      'max_tokens': ?maxTokens,
    };

    final request = http.Request('POST', uri)
      ..headers.addAll(
        _buildHeaders(
          endpoint,
          accept: 'application/json',
          contentType: 'application/json',
        ),
      )
      ..body = jsonEncode(payload);

    final completer = Completer<String>();
    StreamSubscription<List<int>>? bodySubscription;
    Completer<void>? bodyDone;

    void onCancel() {
      unawaited(bodySubscription?.cancel());
      if (bodyDone != null && !bodyDone!.isCompleted) {
        bodyDone!.complete();
      }
      closeOwnedClient();
      if (!completer.isCompleted) {
        completer.completeError(
          const LlmException('Request cancelled.', isCancelled: true),
        );
      }
    }

    cancelToken?.addListener(onCancel);

    unawaited(() async {
      try {
        final streamedResponse = await client
            .send(request)
            .timeout(_requestTimeout);

        if (cancelToken?.isCancelled ?? false) {
          unawaited(streamedResponse.stream.drain<void>().catchError((_) {}));
          if (!completer.isCompleted) {
            completer.completeError(
              const LlmException('Request cancelled.', isCancelled: true),
            );
          }
          return;
        }

        final bytes = BytesBuilder(copy: false);
        final localBodyDone = Completer<void>();
        bodyDone = localBodyDone;
        bodySubscription = streamedResponse.stream.listen(
          bytes.add,
          onError: (Object error, StackTrace stackTrace) {
            if (!localBodyDone.isCompleted) {
              localBodyDone.completeError(error, stackTrace);
            }
          },
          onDone: () {
            if (!localBodyDone.isCompleted) {
              localBodyDone.complete();
            }
          },
          cancelOnError: true,
        );

        await localBodyDone.future.timeout(_requestTimeout);

        if (cancelToken?.isCancelled ?? false) {
          if (!completer.isCompleted) {
            completer.completeError(
              const LlmException('Request cancelled.', isCancelled: true),
            );
          }
          return;
        }

        final rawBody = utf8.decode(bytes.takeBytes(), allowMalformed: true);
        if (streamedResponse.statusCode < 200 ||
            streamedResponse.statusCode >= 300) {
          final msg =
              _extractErrorMessage(rawBody) ??
              'Server returned HTTP ${streamedResponse.statusCode}.';
          throw LlmException(
            msg,
            statusCode: streamedResponse.statusCode,
            responseBody: rawBody,
          );
        }

        final text = _parseCompletionResponse(rawBody);
        if (!completer.isCompleted) {
          completer.complete(text);
        }
      } on LlmException catch (error) {
        if (!completer.isCompleted) {
          completer.completeError(error);
        }
      } on TimeoutException {
        if (!completer.isCompleted) {
          completer.completeError(
            const LlmException('Timed out waiting for completion response.'),
          );
        }
      } catch (error) {
        if (!completer.isCompleted) {
          if (cancelToken?.isCancelled ?? false) {
            completer.completeError(
              const LlmException('Request cancelled.', isCancelled: true),
            );
          } else {
            completer.completeError(
              LlmException('Failed to complete chat: $error'),
            );
          }
        }
      } finally {
        cancelToken?.removeListener(onCancel);
        await bodySubscription?.cancel();
        closeOwnedClient();
      }
    }());

    return completer.future;
  }

  String _parseCompletionResponse(String rawBody) {
    final Object? decoded;
    try {
      decoded = jsonDecode(rawBody);
    } catch (error) {
      throw LlmException('Invalid JSON in /chat/completions response: $error');
    }

    if (decoded is! Map) {
      throw const LlmException('Unexpected non-object JSON response.');
    }

    final map = Map<String, dynamic>.from(decoded);
    final inlineError = map['error'];
    if (inlineError != null) {
      final msg = inlineError is Map
          ? (inlineError['message']?.toString() ?? inlineError.toString())
          : inlineError.toString();
      throw LlmException(msg);
    }

    final choices = map['choices'];
    if (choices is! List || choices.isEmpty || choices.first is! Map) {
      throw const LlmException(
        'Unexpected /chat/completions response: missing choices.',
      );
    }

    final firstChoice = Map<String, dynamic>.from(choices.first as Map);
    final messageRaw = firstChoice['message'] ?? firstChoice['delta'];
    if (messageRaw is! Map) {
      return '';
    }

    final message = Map<String, dynamic>.from(messageRaw);
    final rawContent = _extractContentText(message['content']) ?? '';
    return stripReasoningBlocks(rawContent).trim();
  }

  @override
  Stream<LlmStreamEvent> streamChatCompletion({
    required EndpointConfig endpoint,
    required String modelId,
    required List<ChatMessage> messages,
    String? systemPrompt,
    List<ToolDefinition> tools = const <ToolDefinition>[],
    bool includeUsage = true,
    CancellationToken? cancelToken,
  }) {
    final controller = StreamController<LlmStreamEvent>();

    unawaited(
      _executeStreamChat(
        controller: controller,
        endpoint: endpoint,
        modelId: modelId,
        messages: messages,
        systemPrompt: systemPrompt,
        tools: tools,
        includeUsage: includeUsage,
        cancelToken: cancelToken,
      ),
    );

    return controller.stream;
  }

  Future<void> _executeStreamChat({
    required StreamController<LlmStreamEvent> controller,
    required EndpointConfig endpoint,
    required String modelId,
    required List<ChatMessage> messages,
    required String? systemPrompt,
    required List<ToolDefinition> tools,
    required bool includeUsage,
    required CancellationToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      _emitErrorAndClose(
        controller,
        const LlmException('Request cancelled.', isCancelled: true),
      );
      return;
    }

    final Uri uri;
    try {
      uri = _buildEndpointUri(endpoint, '/chat/completions');
    } on LlmException catch (error) {
      _emitErrorAndClose(controller, error);
      return;
    }

    final client = _injectedClient ?? http.Client();
    final ownsClient = _injectedClient == null;
    StreamSubscription<Map<String, dynamic>>? sseSubscription;

    void onCancel() {
      unawaited(sseSubscription?.cancel());
      if (ownsClient) {
        client.close();
      }
      _emitErrorAndClose(
        controller,
        const LlmException('Request cancelled.', isCancelled: true),
      );
    }

    cancelToken?.addListener(onCancel);

    try {
      var attemptIncludeUsage =
          includeUsage && endpoint.supportsStreamOptions != false;

      var response = await _sendChatRequest(
        client: client,
        uri: uri,
        endpoint: endpoint,
        modelId: modelId,
        messages: messages,
        systemPrompt: systemPrompt,
        tools: tools,
        includeUsage: attemptIncludeUsage,
      );

      if (cancelToken?.isCancelled ?? false) {
        _emitErrorAndClose(
          controller,
          const LlmException('Request cancelled.', isCancelled: true),
        );
        return;
      }

      // Handle non-2xx responses with automatic `stream_options` fallback retry.
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final errorBody = await response.stream.bytesToString();
        if (cancelToken?.isCancelled ?? false) {
          _emitErrorAndClose(
            controller,
            const LlmException('Request cancelled.', isCancelled: true),
          );
          return;
        }

        final isToolsError = _isToolsRejection(
          statusCode: response.statusCode,
          body: errorBody,
          sentTools: tools.isNotEmpty,
        );

        final shouldRetryWithoutStreamOptions =
            !isToolsError &&
            attemptIncludeUsage &&
            _isStreamOptionsRejection(
              statusCode: response.statusCode,
              body: errorBody,
            );

        if (shouldRetryWithoutStreamOptions) {
          attemptIncludeUsage = false;
          await _persistStreamOptionsUnsupported(endpoint.id);

          response = await _sendChatRequest(
            client: client,
            uri: uri,
            endpoint: endpoint,
            modelId: modelId,
            messages: messages,
            systemPrompt: systemPrompt,
            tools: tools,
            includeUsage: false,
          );

          if (cancelToken?.isCancelled ?? false) {
            _emitErrorAndClose(
              controller,
              const LlmException('Request cancelled.', isCancelled: true),
            );
            return;
          }

          if (response.statusCode < 200 || response.statusCode >= 300) {
            final retryBody = await response.stream.bytesToString();
            final retryToolsError = _isToolsRejection(
              statusCode: response.statusCode,
              body: retryBody,
              sentTools: tools.isNotEmpty,
            );
            throw LlmException(
              _extractErrorMessage(retryBody) ??
                  'Server returned HTTP ${response.statusCode}.',
              statusCode: response.statusCode,
              responseBody: retryBody,
              isUnsupportedTools: retryToolsError,
            );
          }
        } else {
          throw LlmException(
            _extractErrorMessage(errorBody) ??
                'Server returned HTTP ${response.statusCode}.',
            statusCode: response.statusCode,
            responseBody: errorBody,
            isUnsupportedTools: isToolsError,
            isUnsupportedStreamOptions:
                !isToolsError &&
                attemptIncludeUsage &&
                _mentionsStreamOptions(errorBody),
          );
        }
      }

      // Some OpenAI-compatible proxies ignore `stream: true` and return plain
      // JSON (`application/json`). Handle both SSE and plain JSON cleanly.
      final contentType = (response.headers['content-type'] ?? '')
          .toLowerCase();
      if (contentType.contains('application/json') &&
          !contentType.contains('event-stream')) {
        final rawBody = await response.stream.bytesToString();
        if (!(cancelToken?.isCancelled ?? false)) {
          _emitNonStreamingJsonResponse(controller, rawBody);
        }
        if (!controller.isClosed) {
          await controller.close();
        }
        return;
      }

      final thinkingParser = ThinkingStreamParser();
      String? lastFinishReason;
      final doneCompleter = Completer<void>();

      final jsonStream = _sseParser.parseJsonBytes(response.stream);
      sseSubscription = jsonStream.listen(
        (chunk) {
          if (controller.isClosed || (cancelToken?.isCancelled ?? false)) {
            return;
          }
          final chunkFinish = _processSseChunk(
            chunk: chunk,
            thinkingParser: thinkingParser,
            controller: controller,
          );
          if (chunkFinish != null) {
            lastFinishReason = chunkFinish;
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          if (cancelToken?.isCancelled ?? false) {
            _emitErrorAndClose(
              controller,
              const LlmException('Request cancelled.', isCancelled: true),
            );
          } else {
            _emitErrorAndClose(
              controller,
              error is LlmException
                  ? error
                  : LlmException('Stream error: $error'),
            );
          }
          if (!doneCompleter.isCompleted) {
            doneCompleter.complete();
          }
        },
        onDone: () {
          if (!controller.isClosed && !(cancelToken?.isCancelled ?? false)) {
            for (final flushed in thinkingParser.flush()) {
              if (!controller.isClosed) {
                controller.add(flushed);
              }
            }
            if (!controller.isClosed) {
              controller.add(FinishEvent(lastFinishReason));
            }
            unawaited(controller.close());
          }
          if (!doneCompleter.isCompleted) {
            doneCompleter.complete();
          }
        },
        cancelOnError: true,
      );

      await doneCompleter.future;
    } on LlmException catch (error) {
      _emitErrorAndClose(controller, error);
    } on TimeoutException {
      _emitErrorAndClose(
        controller,
        const LlmException('Timed out waiting for response from server.'),
      );
    } catch (error) {
      if (cancelToken?.isCancelled ?? false) {
        _emitErrorAndClose(
          controller,
          const LlmException('Request cancelled.', isCancelled: true),
        );
      } else {
        _emitErrorAndClose(controller, LlmException('Network error: $error'));
      }
    } finally {
      cancelToken?.removeListener(onCancel);
      await sseSubscription?.cancel();
      if (ownsClient) {
        client.close();
      }
      if (!controller.isClosed) {
        await controller.close();
      }
    }
  }

  Future<http.StreamedResponse> _sendChatRequest({
    required http.Client client,
    required Uri uri,
    required EndpointConfig endpoint,
    required String modelId,
    required List<ChatMessage> messages,
    required String? systemPrompt,
    required List<ToolDefinition> tools,
    required bool includeUsage,
  }) async {
    final payload = await _payloadBuilder.buildChatRequest(
      modelId: modelId,
      messages: messages,
      systemPrompt: systemPrompt,
      tools: tools,
      stream: true,
      includeUsage: includeUsage,
    );

    final request = http.Request('POST', uri)
      ..headers.addAll(
        _buildHeaders(
          endpoint,
          accept: 'text/event-stream',
          contentType: 'application/json',
        ),
      )
      ..body = jsonEncode(payload);

    return client.send(request).timeout(_requestTimeout);
  }

  String? _processSseChunk({
    required Map<String, dynamic> chunk,
    required ThinkingStreamParser thinkingParser,
    required StreamController<LlmStreamEvent> controller,
  }) {
    String? finishReason;

    // Some servers return an inline error object inside an SSE frame.
    final inlineError = chunk['error'];
    if (inlineError != null) {
      final msg = inlineError is Map
          ? (inlineError['message']?.toString() ?? inlineError.toString())
          : inlineError.toString();
      throw LlmException(msg);
    }

    final choices = chunk['choices'];
    if (choices is List && choices.isNotEmpty) {
      final first = choices.first;
      if (first is Map) {
        final choiceMap = Map<String, dynamic>.from(first);
        final deltaRaw = choiceMap['delta'] ?? choiceMap['message'];
        if (deltaRaw is Map) {
          final delta = Map<String, dynamic>.from(deltaRaw);
          _emitDeltaEvents(
            delta: delta,
            thinkingParser: thinkingParser,
            controller: controller,
          );
        }

        final rawFinish = choiceMap['finish_reason'];
        if (rawFinish is String && rawFinish.isNotEmpty) {
          finishReason = rawFinish;
        }
      }
    }

    // Usage metadata may appear on the final choice chunk or on a trailing
    // choices: [] chunk (standard `stream_options.include_usage`).
    _emitUsageIfPresent(chunk, controller);

    return finishReason;
  }

  void _emitNonStreamingJsonResponse(
    StreamController<LlmStreamEvent> controller,
    String rawBody,
  ) {
    final decoded = jsonDecode(rawBody);
    if (decoded is! Map) {
      throw const LlmException('Unexpected non-object JSON response.');
    }
    final map = Map<String, dynamic>.from(decoded);
    final thinkingParser = ThinkingStreamParser();
    final finishReason = _processSseChunk(
      chunk: map,
      thinkingParser: thinkingParser,
      controller: controller,
    );
    for (final flushed in thinkingParser.flush()) {
      if (!controller.isClosed) {
        controller.add(flushed);
      }
    }
    if (!controller.isClosed) {
      controller.add(FinishEvent(finishReason));
    }
  }

  void _emitDeltaEvents({
    required Map<String, dynamic> delta,
    required ThinkingStreamParser thinkingParser,
    required StreamController<LlmStreamEvent> controller,
  }) {
    final reasoning = ThinkingStreamParser.extractStructuredReasoning(delta);
    final content = _extractContentText(delta['content']);

    final parsedEvents = thinkingParser.addDelta(
      reasoning: reasoning,
      content: content,
    );
    for (final event in parsedEvents) {
      if (!controller.isClosed) {
        controller.add(event);
      }
    }

    final rawToolCalls = delta['tool_calls'];
    if (rawToolCalls is List) {
      for (var i = 0; i < rawToolCalls.length; i++) {
        final item = rawToolCalls[i];
        if (item is! Map) continue;
        final callMap = Map<String, dynamic>.from(item);
        final rawIndex = callMap['index'];
        final index = rawIndex is num ? rawIndex.toInt() : i;
        final id = callMap['id'] as String?;

        String? name;
        String? argsDelta;
        final functionRaw = callMap['function'];
        if (functionRaw is Map) {
          final fnMap = Map<String, dynamic>.from(functionRaw);
          if (fnMap['name'] is String) {
            name = fnMap['name'] as String;
          }
          final rawArgs = fnMap['arguments'];
          if (rawArgs is String) {
            argsDelta = rawArgs;
          } else if (rawArgs is Map || rawArgs is List) {
            argsDelta = jsonEncode(rawArgs);
          }
        }

        if (id != null || name != null || argsDelta != null) {
          thinkingParser.markThinkingComplete();
          if (!controller.isClosed) {
            controller.add(
              ToolCallDeltaEvent(
                index: index,
                id: id,
                name: name,
                argumentsDelta: argsDelta,
              ),
            );
          }
        }
      }
    }
  }

  void _emitUsageIfPresent(
    Map<String, dynamic> chunk,
    StreamController<LlmStreamEvent> controller,
  ) {
    Map<String, dynamic>? usageMap;
    final topUsage = chunk['usage'];
    if (topUsage is Map) {
      usageMap = Map<String, dynamic>.from(topUsage);
    } else {
      final xGroq = chunk['x_groq'];
      if (xGroq is Map && xGroq['usage'] is Map) {
        usageMap = Map<String, dynamic>.from(xGroq['usage'] as Map);
      }
    }

    if (usageMap == null) return;
    final promptRaw = usageMap['prompt_tokens'];
    final completionRaw = usageMap['completion_tokens'];
    final promptTokens = promptRaw is num ? promptRaw.toInt() : null;
    final completionTokens = completionRaw is num
        ? completionRaw.toInt()
        : null;

    if (promptTokens != null || completionTokens != null) {
      if (!controller.isClosed) {
        controller.add(
          UsageEvent(
            promptTokens: promptTokens,
            completionTokens: completionTokens,
          ),
        );
      }
    }
  }

  String? _extractContentText(Object? rawContent) {
    if (rawContent is String) return rawContent;
    if (rawContent is List) {
      final buffer = StringBuffer();
      for (final part in rawContent) {
        if (part is String) {
          buffer.write(part);
        } else if (part is Map) {
          final type = part['type']?.toString().toLowerCase();
          if (type == 'thinking' || type == 'reasoning') continue;
          final text = part['text'];
          if (text is String) {
            buffer.write(text);
          }
        }
      }
      return buffer.isEmpty ? null : buffer.toString();
    }
    return null;
  }

  List<RemoteModelInfo> _parseModelsResponse(String body) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } catch (error) {
      throw LlmException('Invalid JSON in /models response: $error');
    }

    List<dynamic>? rawList;
    if (decoded is Map) {
      if (decoded['data'] is List) {
        rawList = decoded['data'] as List<dynamic>;
      } else if (decoded['models'] is List) {
        rawList = decoded['models'] as List<dynamic>;
      }
    } else if (decoded is List) {
      rawList = decoded;
    }

    if (rawList == null) {
      throw const LlmException(
        'Unexpected /models response format: missing "data" list.',
      );
    }

    final seen = <String>{};
    final models = <RemoteModelInfo>[];
    for (final item in rawList) {
      if (item is Map) {
        final id = (item['id'] ?? item['name'])?.toString().trim();
        if (id == null || id.isEmpty || !seen.add(id)) continue;
        final ownedBy = item['owned_by']?.toString();
        models.add(RemoteModelInfo(id: id, ownedBy: ownedBy));
      } else if (item is String) {
        final id = item.trim();
        if (id.isEmpty || !seen.add(id)) continue;
        models.add(RemoteModelInfo(id: id));
      }
    }

    return List<RemoteModelInfo>.unmodifiable(models);
  }

  Uri _buildEndpointUri(EndpointConfig endpoint, String pathSuffix) {
    final base = endpoint.normalizedBaseUrl;
    if (base.isEmpty) {
      throw const LlmException('Endpoint base URL is empty.');
    }
    final uri = Uri.tryParse('$base$pathSuffix');
    if (uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        uri.host.isEmpty) {
      throw LlmException('Invalid endpoint URL: ${endpoint.baseUrl}');
    }
    return uri;
  }

  Map<String, String> _buildHeaders(
    EndpointConfig endpoint, {
    required String accept,
    String? contentType,
  }) {
    return <String, String>{
      'Accept': accept,
      'Content-Type': ?contentType,
      if (endpoint.hasApiKey)
        'Authorization': 'Bearer ${endpoint.apiKey!.trim()}',
    };
  }

  Future<void> _persistStreamOptionsUnsupported(String endpointId) async {
    try {
      await _endpointRepository?.updateEndpointCapabilities(
        endpointId,
        supportsStreamOptions: false,
      );
    } catch (_) {
      // Non-fatal capability caching failure.
    }
  }

  static bool _mentionsStreamOptions(String body) {
    final lower = body.toLowerCase();
    return lower.contains('stream_options') || lower.contains('include_usage');
  }

  static bool _isStreamOptionsRejection({
    required int statusCode,
    required String body,
  }) {
    if (statusCode != 400 && statusCode != 422) return false;
    final lower = body.toLowerCase();
    if (_mentionsStreamOptions(lower)) return true;
    return lower.contains('extra_forbidden') ||
        lower.contains('additional properties') ||
        lower.contains('unknown field') ||
        lower.contains('unrecognized field') ||
        lower.contains('unexpected keyword');
  }

  static bool _isToolsRejection({
    required int statusCode,
    required String body,
    required bool sentTools,
  }) {
    if (!sentTools) return false;
    if (statusCode != 400 && statusCode != 422) return false;
    final lower = body.toLowerCase();
    return lower.contains('tool') ||
        lower.contains('function calling') ||
        lower.contains('function_call') ||
        lower.contains('does not support functions') ||
        lower.contains('tools are not supported');
  }

  static String? _extractErrorMessage(String body) {
    final trimmed = body.trim();
    if (trimmed.isEmpty) return null;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) {
        final error = decoded['error'];
        if (error is Map && error['message'] != null) {
          return error['message'].toString();
        }
        if (error is String && error.isNotEmpty) {
          return error;
        }
        if (decoded['message'] is String &&
            (decoded['message'] as String).isNotEmpty) {
          return decoded['message'] as String;
        }
        if (decoded['detail'] is String &&
            (decoded['detail'] as String).isNotEmpty) {
          return decoded['detail'] as String;
        }
      }
    } catch (_) {
      // Fall back to trimmed plain-text response snippet.
    }
    return trimmed.length > 240 ? '${trimmed.substring(0, 240)}...' : trimmed;
  }

  static void _emitErrorAndClose(
    StreamController<LlmStreamEvent> controller,
    LlmException error,
  ) {
    if (controller.isClosed) return;
    controller.addError(error);
    unawaited(controller.close());
  }
}
