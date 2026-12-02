import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:chinwag/core/interfaces/interfaces.dart';
import 'package:chinwag/core/models/models.dart';
import 'package:chinwag/features/llm/llm.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _RecordingEndpointRepository implements EndpointRepository {
  final Map<String, ({bool? streamOptions, bool? tools})> recordedCaps =
      <String, ({bool? streamOptions, bool? tools})>{};

  @override
  Future<void> updateEndpointCapabilities(
    String id, {
    bool? supportsStreamOptions,
    bool? supportsTools,
  }) async {
    recordedCaps[id] = (
      streamOptions: supportsStreamOptions,
      tools: supportsTools,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

EndpointConfig _endpoint({
  String baseUrl = 'https://api.example.com/v1/',
  String? apiKey = 'sk-test-123',
  bool? supportsStreamOptions,
  bool? supportsTools,
}) {
  final now = DateTime.utc(2026, 1, 1);
  return EndpointConfig(
    id: 'ep-1',
    name: 'Test Endpoint',
    baseUrl: baseUrl,
    apiKey: apiKey,
    supportsStreamOptions: supportsStreamOptions,
    supportsTools: supportsTools,
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  group('OpenAiPayloadBuilder', () {
    test(
      'encodes images, PDFs, video keyframes, raw video, and tool history',
      () async {
        final fakeFiles = <String, Uint8List>{
          '/img.jpg': Uint8List.fromList(<int>[1, 2, 3, 4]),
          '/frame1.jpg': Uint8List.fromList(<int>[10, 20]),
          '/frame2.jpg': Uint8List.fromList(<int>[30, 40]),
          '/clip.mp4': Uint8List.fromList(<int>[50, 60, 70]),
        };

        final builder = OpenAiPayloadBuilder(
          fileReader: (path) async => fakeFiles[path],
        );

        final t0 = DateTime.utc(2026, 1, 1, 12, 0, 0);
        final messages = <ChatMessage>[
          ChatMessage(
            id: 'm1',
            conversationId: 'c1',
            role: MessageRole.user,
            content: 'Inspect these files',
            createdAt: t0,
            attachments: <ChatAttachment>[
              ChatAttachment(
                id: 'a1',
                messageId: 'm1',
                type: AttachmentType.image,
                fileName: 'photo.jpg',
                mimeType: 'image/jpeg',
                filePath: '/img.jpg',
                fileSizeBytes: 4,
                createdAt: t0,
              ),
              ChatAttachment(
                id: 'a2',
                messageId: 'm1',
                type: AttachmentType.pdf,
                fileName: 'report.pdf',
                mimeType: 'application/pdf',
                filePath: '/report.pdf',
                fileSizeBytes: 1000,
                pageCount: 3,
                extractedText: 'Quarterly revenue grew 15%.',
                createdAt: t0,
              ),
              ChatAttachment(
                id: 'a3',
                messageId: 'm1',
                type: AttachmentType.video,
                fileName: 'demo.mp4',
                mimeType: 'video/mp4',
                filePath: '/clip.mp4',
                fileSizeBytes: 3,
                durationMs: 12000,
                framePaths: const <String>['/frame1.jpg', '/frame2.jpg'],
                sendRawVideo: false,
                createdAt: t0,
              ),
              ChatAttachment(
                id: 'a4',
                messageId: 'm1',
                type: AttachmentType.video,
                fileName: 'raw.mp4',
                mimeType: 'video/mp4',
                filePath: '/clip.mp4',
                fileSizeBytes: 3,
                durationMs: 5000,
                sendRawVideo: true,
                createdAt: t0,
              ),
            ],
          ),
          ChatMessage(
            id: 'm2',
            conversationId: 'c1',
            role: MessageRole.assistant,
            content: '',
            toolCalls: const <ToolCallRecord>[
              ToolCallRecord(
                id: 'call_1',
                name: 'web_search',
                argumentsJson: '{"query":"chinwag"}',
              ),
            ],
            createdAt: t0.add(const Duration(seconds: 1)),
          ),
          ChatMessage(
            id: 'm3',
            conversationId: 'c1',
            role: MessageRole.tool,
            toolCallId: 'call_1',
            toolName: 'web_search',
            content: 'Search results...',
            createdAt: t0.add(const Duration(seconds: 2)),
          ),
          // Empty error placeholder should be skipped.
          ChatMessage(
            id: 'm4',
            conversationId: 'c1',
            role: MessageRole.assistant,
            content: '',
            status: MessageStatus.error,
            errorMessage: 'timeout',
            createdAt: t0.add(const Duration(seconds: 3)),
          ),
        ];

        final payload = await builder.buildChatRequest(
          modelId: 'gpt-4o',
          messages: messages,
          systemPrompt: 'Be concise.',
          tools: const <ToolDefinition>[
            ToolDefinition(
              name: 'web_search',
              description: 'Search the web',
              parametersSchema: <String, Object?>{'type': 'object'},
            ),
          ],
        );

        expect(payload['model'], 'gpt-4o');
        expect(payload['stream'], isTrue);
        expect(payload['stream_options'], <String, Object?>{
          'include_usage': true,
        });
        expect(payload['tools'], hasLength(1));

        final wireMessages = payload['messages']! as List<Map<String, Object?>>;
        expect(wireMessages, hasLength(4)); // system, user, assistant, tool

        expect(wireMessages[0], <String, Object?>{
          'role': 'system',
          'content': 'Be concise.',
        });

        final userParts =
            wireMessages[1]['content']! as List<Map<String, Object?>>;
        // text + image + pdf + video header + 2 keyframes + raw video header + video_url
        expect(userParts, hasLength(8));
        expect(userParts[0]['text'], 'Inspect these files');
        expect(userParts[1]['type'], 'image_url');
        expect(
          (userParts[1]['image_url']! as Map)['url'],
          'data:image/jpeg;base64,${base64Encode(<int>[1, 2, 3, 4])}',
        );
        expect(
          userParts[2]['text'],
          '[Attached PDF: report.pdf, 3 pages]\nQuarterly revenue grew 15%.',
        );
        expect(
          userParts[3]['text'],
          contains(
            '[Attached video: demo.mp4, 12s, 2 evenly-spaced keyframes]',
          ),
        );
        expect(userParts[4]['type'], 'image_url');
        expect(userParts[5]['type'], 'image_url');
        expect(userParts[6]['text'], '[Attached video: raw.mp4, 5s]');
        expect(userParts[7]['type'], 'video_url');
        expect(
          (userParts[7]['video_url']! as Map)['url'],
          'data:video/mp4;base64,${base64Encode(<int>[50, 60, 70])}',
        );

        expect(wireMessages[2]['role'], 'assistant');
        expect(wireMessages[2]['content'], isNull);
        expect(wireMessages[2]['tool_calls'], hasLength(1));

        expect(wireMessages[3], <String, Object?>{
          'role': 'tool',
          'tool_call_id': 'call_1',
          'content': 'Search results...',
        });
      },
    );

    test('falls back to keyframes when raw video exceeds 25MB guard', () async {
      final builder = OpenAiPayloadBuilder(
        fileReader: (path) async {
          if (path == '/f1.jpg') return Uint8List.fromList(<int>[7, 8]);
          return Uint8List(0);
        },
      );
      final t0 = DateTime.utc(2026, 1, 1);
      final wireMessages = await builder.buildMessages(<ChatMessage>[
        ChatMessage(
          id: 'm1',
          conversationId: 'c1',
          role: MessageRole.user,
          content: '',
          createdAt: t0,
          attachments: <ChatAttachment>[
            ChatAttachment(
              id: 'v1',
              messageId: 'm1',
              type: AttachmentType.video,
              fileName: 'huge.mp4',
              mimeType: 'video/mp4',
              filePath: '/huge.mp4',
              fileSizeBytes: OpenAiPayloadBuilder.maxRawVideoBytes + 1,
              framePaths: const <String>['/f1.jpg'],
              sendRawVideo: true,
              createdAt: t0,
            ),
          ],
        ),
      ]);

      final parts =
          wireMessages.first['content']! as List<Map<String, Object?>>;
      expect(parts.any((p) => p['type'] == 'video_url'), isFalse);
      expect(parts.any((p) => p['type'] == 'image_url'), isTrue);
      expect(parts.first['text'], contains('exceeded 25MB'));
    });
  });

  group('ToolCallDeltaAccumulator', () {
    test('accumulates interleaved tool call deltas by index accurately', () {
      final accumulator = ToolCallDeltaAccumulator()
        ..addDelta(
          const ToolCallDeltaEvent(
            index: 0,
            id: 'call_a',
            name: 'web_',
            argumentsDelta: '{"q":',
          ),
        )
        ..addDelta(
          const ToolCallDeltaEvent(
            index: 1,
            id: 'call_b',
            name: 'get_current_time',
          ),
        )
        ..addDelta(
          const ToolCallDeltaEvent(
            index: 0,
            name: 'search',
            argumentsDelta: '"chinwag"}',
          ),
        );

      final records = accumulator.buildRecords();
      expect(records, hasLength(2));
      expect(
        records[0],
        const ToolCallRecord(
          id: 'call_a',
          name: 'web_search',
          argumentsJson: '{"q":"chinwag"}',
        ),
      );
      expect(
        records[1],
        const ToolCallRecord(
          id: 'call_b',
          name: 'get_current_time',
          argumentsJson: '{}',
        ),
      );
    });
  });

  group('OpenAiLlmClient', () {
    test(
      'fetchModels normalizes baseUrl, sends Bearer token, and parses models',
      () async {
        late http.Request captured;
        final mockClient = MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode(<String, Object?>{
              'data': <Map<String, Object?>>[
                <String, Object?>{'id': 'deepseek-r1', 'owned_by': 'deepseek'},
                <String, Object?>{'id': 'llama3.3', 'owned_by': 'meta'},
                <String, Object?>{'id': 'deepseek-r1', 'owned_by': 'dup'},
              ],
            }),
            200,
            headers: const <String, String>{'content-type': 'application/json'},
          );
        });

        final client = OpenAiLlmClient(httpClient: mockClient);
        final models = await client.fetchModels(_endpoint());

        expect(captured.url.toString(), 'https://api.example.com/v1/models');
        expect(captured.headers['Authorization'], 'Bearer sk-test-123');
        expect(models, const <RemoteModelInfo>[
          RemoteModelInfo(id: 'deepseek-r1', ownedBy: 'deepseek'),
          RemoteModelInfo(id: 'llama3.3', ownedBy: 'meta'),
        ]);
      },
    );

    test(
      'fetchModels omits Authorization header when apiKey is empty and throws on 401',
      () async {
        late http.Request captured;
        final mockClient = MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode(<String, Object?>{
              'error': <String, Object?>{'message': 'Invalid API key'},
            }),
            401,
          );
        });

        final client = OpenAiLlmClient(httpClient: mockClient);
        await expectLater(
          client.fetchModels(_endpoint(apiKey: '  ')),
          throwsA(
            isA<LlmException>()
                .having((e) => e.statusCode, 'statusCode', 401)
                .having((e) => e.message, 'message', 'Invalid API key'),
          ),
        );
        expect(captured.headers.containsKey('Authorization'), isFalse);
      },
    );

    test(
      'streamChatCompletion parses thinking, content, tool_calls, and usage',
      () async {
        final sseBody = [
          'data: {"choices":[{"delta":{"reasoning_content":"Think 1"}}]}\n\n',
          'data: {"choices":[{"delta":{"content":"<th"}}]}\n\n',
          'data: {"choices":[{"delta":{"content":"ink>Think 2</think>Hello"}}]}\n\n',
          'data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"c1","function":{"name":"web_search","arguments":"{\\"q\\":"}}]}}]}\n\n',
          'data: {"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"\\"dart\\"}"}}]},"finish_reason":"tool_calls"}]}\n\n',
          'data: {"choices":[],"usage":{"prompt_tokens":42,"completion_tokens":18}}\n\n',
          'data: [DONE]\n\n',
        ].join();

        final mockClient = MockClient.streaming((request, bodyStream) async {
          return http.StreamedResponse(
            Stream<List<int>>.value(utf8.encode(sseBody)),
            200,
            headers: const <String, String>{
              'content-type': 'text/event-stream',
            },
          );
        });

        final client = OpenAiLlmClient(httpClient: mockClient);
        final events = await client
            .streamChatCompletion(
              endpoint: _endpoint(),
              modelId: 'deepseek-r1',
              messages: <ChatMessage>[
                ChatMessage(
                  id: 'u1',
                  conversationId: 'c1',
                  role: MessageRole.user,
                  content: 'hi',
                  createdAt: DateTime.utc(2026, 1, 1),
                ),
              ],
            )
            .toList();

        expect(
          events.whereType<ThinkingDeltaEvent>().map((e) => e.delta).join(),
          'Think 1Think 2',
        );
        expect(
          events.whereType<ContentDeltaEvent>().map((e) => e.delta).join(),
          'Hello',
        );

        final accumulator = ToolCallDeltaAccumulator();
        for (final delta in events.whereType<ToolCallDeltaEvent>()) {
          accumulator.addDelta(delta);
        }
        expect(accumulator.buildRecords(), const <ToolCallRecord>[
          ToolCallRecord(
            id: 'c1',
            name: 'web_search',
            argumentsJson: '{"q":"dart"}',
          ),
        ]);

        expect(
          events.whereType<UsageEvent>().single,
          const UsageEvent(promptTokens: 42, completionTokens: 18),
        );
        expect(
          events.whereType<FinishEvent>().single,
          const FinishEvent('tool_calls'),
        );
      },
    );

    test(
      'retries automatically without stream_options on HTTP 400 and persists capability',
      () async {
        final requests = <Map<String, dynamic>>[];
        final repo = _RecordingEndpointRepository();

        final mockClient = MockClient.streaming((request, bodyStream) async {
          final rawBody = await bodyStream.bytesToString();
          final jsonBody = jsonDecode(rawBody) as Map<String, dynamic>;
          requests.add(jsonBody);

          if (jsonBody.containsKey('stream_options')) {
            return http.StreamedResponse(
              Stream<List<int>>.value(
                utf8.encode(
                  '{"error":{"message":"Unrecognized field: stream_options"}}',
                ),
              ),
              400,
              headers: const <String, String>{
                'content-type': 'application/json',
              },
            );
          }

          return http.StreamedResponse(
            Stream<List<int>>.value(
              utf8.encode(
                'data: {"choices":[{"delta":{"content":"Recovered!"},"finish_reason":"stop"}]}\n\ndata: [DONE]\n\n',
              ),
            ),
            200,
            headers: const <String, String>{
              'content-type': 'text/event-stream',
            },
          );
        });

        final client = OpenAiLlmClient(
          httpClient: mockClient,
          endpointRepository: repo,
        );

        final events = await client
            .streamChatCompletion(
              endpoint: _endpoint(),
              modelId: 'local-llama',
              messages: <ChatMessage>[
                ChatMessage(
                  id: 'u1',
                  conversationId: 'c1',
                  role: MessageRole.user,
                  content: 'test',
                  createdAt: DateTime.utc(2026, 1, 1),
                ),
              ],
            )
            .toList();

        expect(requests, hasLength(2));
        expect(requests[0].containsKey('stream_options'), isTrue);
        expect(requests[1].containsKey('stream_options'), isFalse);
        expect(repo.recordedCaps['ep-1']?.streamOptions, isFalse);
        expect(
          events.whereType<ContentDeltaEvent>().map((e) => e.delta).join(),
          'Recovered!',
        );
      },
    );

    test(
      'throws LlmException(isUnsupportedTools: true) when server rejects tools',
      () async {
        final repo = _RecordingEndpointRepository();
        final mockClient = MockClient.streaming((request, bodyStream) async {
          await bodyStream.drain<void>();
          return http.StreamedResponse(
            Stream<List<int>>.value(
              utf8.encode(
                '{"error":{"message":"This model does not support tools"}}',
              ),
            ),
            400,
            headers: const <String, String>{'content-type': 'application/json'},
          );
        });

        final client = OpenAiLlmClient(
          httpClient: mockClient,
          endpointRepository: repo,
        );

        await expectLater(
          client
              .streamChatCompletion(
                endpoint: _endpoint(),
                modelId: 'plain-model',
                messages: const <ChatMessage>[],
                tools: const <ToolDefinition>[
                  ToolDefinition(
                    name: 'web_search',
                    description: 'Search',
                    parametersSchema: <String, Object?>{'type': 'object'},
                  ),
                ],
              )
              .toList(),
          throwsA(
            isA<LlmException>()
                .having(
                  (e) => e.isUnsupportedTools,
                  'isUnsupportedTools',
                  isTrue,
                )
                .having((e) => e.statusCode, 'statusCode', 400),
          ),
        );

        // Should NOT falsely mark stream_options unsupported.
        expect(repo.recordedCaps, isEmpty);
      },
    );

    test(
      'aborts in-flight stream cleanly when CancellationToken is cancelled',
      () async {
        final chunkController = StreamController<List<int>>();
        final cancelToken = CancellationToken();

        final mockClient = MockClient.streaming((request, bodyStream) async {
          await bodyStream.drain<void>();
          return http.StreamedResponse(
            chunkController.stream,
            200,
            headers: const <String, String>{
              'content-type': 'text/event-stream',
            },
          );
        });

        final client = OpenAiLlmClient(httpClient: mockClient);
        final received = <LlmStreamEvent>[];
        Object? caughtError;
        final done = Completer<void>();

        client
            .streamChatCompletion(
              endpoint: _endpoint(),
              modelId: 'm1',
              messages: const <ChatMessage>[],
              cancelToken: cancelToken,
            )
            .listen(
              (event) {
                received.add(event);
                if (event is ContentDeltaEvent) {
                  cancelToken.cancel();
                }
              },
              onError: (Object error) {
                caughtError = error;
              },
              onDone: () {
                if (!done.isCompleted) done.complete();
              },
            );

        chunkController.add(
          utf8.encode(
            'data: {"choices":[{"delta":{"content":"Partial"}}]}\n\n',
          ),
        );

        await done.future;
        await chunkController.close();

        expect(received, const <LlmStreamEvent>[ContentDeltaEvent('Partial')]);
        expect(
          caughtError,
          isA<LlmException>().having(
            (e) => e.isCancelled,
            'isCancelled',
            isTrue,
          ),
        );
      },
    );

    test(
      'completeChat sends non-streaming POST with optional params and strips reasoning blocks',
      () async {
        late http.BaseRequest capturedRequest;
        late Map<String, dynamic> capturedBody;

        final mockClient = MockClient.streaming((request, bodyStream) async {
          capturedRequest = request;
          final rawBody = await bodyStream.bytesToString();
          capturedBody = jsonDecode(rawBody) as Map<String, dynamic>;
          return http.StreamedResponse(
            Stream<List<int>>.value(
              utf8.encode(
                jsonEncode(<String, Object?>{
                  'choices': <Map<String, Object?>>[
                    <String, Object?>{
                      'message': <String, Object?>{
                        'role': 'assistant',
                        'content':
                            '<think>Let me figure out a good title.\nLine 2</think>\n'
                            'Quantum <THOUGHT>maybe</THOUGHT>Tunneling '
                            '<reasoning>ok</reasoning>Basics',
                      },
                    },
                  ],
                }),
              ),
            ),
            200,
            headers: const <String, String>{'content-type': 'application/json'},
          );
        });

        final client = OpenAiLlmClient(httpClient: mockClient);
        final result = await client.completeChat(
          endpoint: _endpoint(),
          modelId: 'deepseek-r1',
          messages: const <Map<String, dynamic>>[
            <String, dynamic>{'role': 'system', 'content': 'Return title'},
            <String, dynamic>{'role': 'user', 'content': 'Quantum tunneling'},
          ],
          temperature: 0.2,
          maxTokens: 128,
        );

        expect(
          capturedRequest.url.toString(),
          'https://api.example.com/v1/chat/completions',
        );
        expect(capturedRequest.method, 'POST');
        expect(capturedRequest.headers['Authorization'], 'Bearer sk-test-123');
        expect(capturedBody['model'], 'deepseek-r1');
        expect(capturedBody['stream'], isFalse);
        expect(capturedBody['temperature'], 0.2);
        expect(capturedBody['max_tokens'], 128);
        expect(capturedBody['messages'], hasLength(2));
        expect(result, 'Quantum Tunneling Basics');
      },
    );

    test(
      'completeChat supports text-parts list content and omits optional fields when null',
      () async {
        late http.BaseRequest capturedRequest;
        late Map<String, dynamic> capturedBody;

        final mockClient = MockClient.streaming((request, bodyStream) async {
          capturedRequest = request;
          capturedBody =
              jsonDecode(await bodyStream.bytesToString())
                  as Map<String, dynamic>;
          return http.StreamedResponse(
            Stream<List<int>>.value(
              utf8.encode(
                jsonEncode(<String, Object?>{
                  'choices': <Map<String, Object?>>[
                    <String, Object?>{
                      'message': <String, Object?>{
                        'role': 'assistant',
                        'content': <Object?>[
                          <String, Object?>{
                            'type': 'thinking',
                            'text': 'hidden thoughts',
                          },
                          <String, Object?>{'type': 'text', 'text': 'Part 1 '},
                          <String, Object?>{'type': 'text', 'text': 'Part 2'},
                        ],
                      },
                    },
                  ],
                }),
              ),
            ),
            200,
          );
        });

        final client = OpenAiLlmClient(httpClient: mockClient);
        final result = await client.completeChat(
          endpoint: _endpoint(apiKey: null),
          modelId: 'qwen-small',
          messages: const <Map<String, dynamic>>[
            <String, dynamic>{'role': 'user', 'content': 'hi'},
          ],
        );

        expect(capturedRequest.headers.containsKey('Authorization'), isFalse);
        expect(capturedBody.containsKey('temperature'), isFalse);
        expect(capturedBody.containsKey('max_tokens'), isFalse);
        expect(result, 'Part 1 Part 2');
      },
    );

    test(
      'completeChat throws LlmException on HTTP error and aborts on CancellationToken',
      () async {
        final errorClient = MockClient.streaming((request, bodyStream) async {
          await bodyStream.drain<void>();
          return http.StreamedResponse(
            Stream<List<int>>.value(
              utf8.encode('{"error":{"message":"Rate limited"}}'),
            ),
            429,
          );
        });

        final client = OpenAiLlmClient(httpClient: errorClient);
        await expectLater(
          client.completeChat(
            endpoint: _endpoint(),
            modelId: 'm1',
            messages: const <Map<String, dynamic>>[],
          ),
          throwsA(
            isA<LlmException>()
                .having((e) => e.statusCode, 'statusCode', 429)
                .having((e) => e.message, 'message', 'Rate limited'),
          ),
        );

        // Pre-cancelled token should fail immediately without hitting HTTP.
        final preCancelled = CancellationToken()..cancel();
        await expectLater(
          client.completeChat(
            endpoint: _endpoint(),
            modelId: 'm1',
            messages: const <Map<String, dynamic>>[],
            cancelToken: preCancelled,
          ),
          throwsA(
            isA<LlmException>().having(
              (e) => e.isCancelled,
              'isCancelled',
              isTrue,
            ),
          ),
        );

        // Mid-flight cancellation while body stream is open.
        final bodyController = StreamController<List<int>>();
        final cancelToken = CancellationToken();
        final hangingClient = MockClient.streaming((request, bodyStream) async {
          await bodyStream.drain<void>();
          return http.StreamedResponse(bodyController.stream, 200);
        });
        final cancellingLlmClient = OpenAiLlmClient(httpClient: hangingClient);

        final future = cancellingLlmClient.completeChat(
          endpoint: _endpoint(),
          modelId: 'm1',
          messages: const <Map<String, dynamic>>[],
          cancelToken: cancelToken,
        );

        await Future<void>.delayed(const Duration(milliseconds: 10));
        cancelToken.cancel();

        await expectLater(
          future,
          throwsA(
            isA<LlmException>().having(
              (e) => e.isCancelled,
              'isCancelled',
              isTrue,
            ),
          ),
        );
        await bodyController.close();
      },
    );
  });
}
