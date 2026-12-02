import 'dart:convert';

import 'package:chinwag/features/llm/llm.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const parser = SseParser();

  group('SseParser', () {
    test(
      'decodes standard LF and CRLF SSE events and stops on [DONE]',
      () async {
        final raw = [
          ': keep-alive comment\r\n',
          'data: {"id": 1, "text": "hello"}\r\n',
          '\r\n',
          'event: delta\n',
          'id: evt-2\n',
          'data: {"id": 2, "text": "world"}\n',
          '\n',
          'data: [DONE]\n',
          '\n',
          'data: {"id": 3, "text": "should be ignored"}\n\n',
        ].join();

        final events = await parser
            .parseBytes(Stream<List<int>>.value(utf8.encode(raw)))
            .toList();

        expect(events, hasLength(2));
        expect(events[0].data, '{"id": 1, "text": "hello"}');
        expect(events[0].event, isNull);
        expect(events[1].event, 'delta');
        expect(events[1].id, 'evt-2');
        expect(events[1].data, '{"id": 2, "text": "world"}');
      },
    );

    test(
      'handles arbitrary 1-byte UTF-8 splits including emoji, CJK, and CRLF',
      () async {
        const payload =
            'data: {"delta":"Hello 🌍 世界"}\r\n\r\ndata: [DONE]\r\n\r\n';
        final bytes = utf8.encode(payload);
        // Emit 1 byte per chunk to stress UTF-8 multi-byte & \r\n boundaries.
        final singleByteChunks = bytes.map((b) => <int>[b]);

        final jsonObjects = await parser
            .parseJsonBytes(Stream<List<int>>.fromIterable(singleByteChunks))
            .toList();

        expect(jsonObjects, hasLength(1));
        expect(jsonObjects.first['delta'], 'Hello 🌍 世界');
      },
    );

    test('joins multi-line data fields into a single JSON event', () async {
      const raw = '''
: comment line
data: {
data:   "choices": [{"delta": {"content": "multi"}}]
data: }

data: [DONE]
''';

      final jsonObjects = await parser
          .parseJsonStrings(Stream<String>.value(raw))
          .toList();

      expect(jsonObjects, hasLength(1));
      final choices = jsonObjects.first['choices'] as List<dynamic>;
      expect(((choices.first as Map)['delta'] as Map)['content'], 'multi');
    });

    test(
      'strips UTF-8 BOM on first line and flushes trailing frame at EOF',
      () async {
        const raw = '\uFEFFdata: {"ok": true}';
        final jsonObjects = await parser
            .parseJsonBytes(Stream<List<int>>.value(utf8.encode(raw)))
            .toList();

        expect(jsonObjects, hasLength(1));
        expect(jsonObjects.first['ok'], isTrue);
      },
    );

    test('handles missing blank line before [DONE]', () async {
      const raw = 'data: {"n":1}\ndata: [DONE]\n';
      final jsonObjects = await parser
          .parseJsonStrings(Stream<String>.value(raw))
          .toList();

      expect(jsonObjects, hasLength(1));
      expect(jsonObjects.first['n'], 1);
    });

    test(
      'skips malformed JSON frames resiliently without aborting stream',
      () async {
        const raw = '''
data: {"n": 1}

data: {not valid json

data: [1, 2, 3]

data: {"n": 2}

data: [DONE]

''';

        final malformed = <String>[];
        final jsonObjects = await parser
            .parseJsonStrings(
              Stream<String>.value(raw),
              onMalformedJson: (rawData, _) => malformed.add(rawData),
            )
            .toList();

        expect(jsonObjects, hasLength(2));
        expect(jsonObjects[0]['n'], 1);
        expect(jsonObjects[1]['n'], 2);
        expect(malformed, hasLength(2));
        expect(malformed[0], '{not valid json');
        expect(malformed[1], '[1, 2, 3]');
      },
    );
  });
}
