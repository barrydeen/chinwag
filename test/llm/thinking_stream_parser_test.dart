import 'package:chinwag/core/models/models.dart';
import 'package:chinwag/features/llm/llm.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ThinkingStreamParser', () {
    test(
      'extracts structured reasoning from reasoning_content, reasoning, thought',
      () {
        expect(
          ThinkingStreamParser.extractStructuredReasoning(<String, dynamic>{
            'reasoning_content': 'step 1',
          }),
          'step 1',
        );
        expect(
          ThinkingStreamParser.extractStructuredReasoning(<String, dynamic>{
            'reasoning': 'step 2',
          }),
          'step 2',
        );
        expect(
          ThinkingStreamParser.extractStructuredReasoning(<String, dynamic>{
            'thought': 'step 3',
          }),
          'step 3',
        );
        expect(
          ThinkingStreamParser.extractStructuredReasoning(<String, dynamic>{
            'content': 'answer',
          }),
          isNull,
        );
      },
    );

    test(
      'tracks duration across structured thinking followed by visible content',
      () {
        var clockMs = 1000;
        final parser = ThinkingStreamParser(nowMs: () => clockMs);

        final e1 = parser.addDelta(reasoning: 'First thought. ', content: '');
        expect(e1, const <LlmStreamEvent>[
          ThinkingDeltaEvent('First thought. '),
        ]);
        expect(parser.isThinking, isTrue);

        clockMs = 1650;
        final e2 = parser.addDelta(reasoning: 'Second thought.');
        expect(e2, const <LlmStreamEvent>[
          ThinkingDeltaEvent('Second thought.'),
        ]);
        expect(parser.thinkingDurationMs, 650);

        clockMs = 2200;
        final e3 = parser.addDelta(content: 'Final answer.');
        expect(e3, const <LlmStreamEvent>[ContentDeltaEvent('Final answer.')]);
        expect(parser.isThinking, isFalse);
        expect(parser.thinkingDurationMs, 1200);

        // Duration remains frozen after thinking ends.
        clockMs = 5000;
        expect(parser.thinkingDurationMs, 1200);
      },
    );

    test('parses inline <think> tags split across chunks', () {
      var clockMs = 100;
      final parser = ThinkingStreamParser(nowMs: () => clockMs);

      final allEvents = <LlmStreamEvent>[];
      allEvents.addAll(parser.addContent('<th'));
      expect(parser.isThinking, isFalse);

      clockMs = 200;
      allEvents.addAll(parser.addContent('ink>abc'));
      expect(parser.isThinking, isTrue);

      clockMs = 550;
      allEvents.addAll(parser.addContent('</thi'));
      allEvents.addAll(parser.addContent('nk>hello'));
      expect(parser.isThinking, isFalse);
      expect(parser.thinkingDurationMs, 350);

      allEvents.addAll(parser.flush());

      final thinking = allEvents
          .whereType<ThinkingDeltaEvent>()
          .map((e) => e.delta)
          .join();
      final content = allEvents
          .whereType<ContentDeltaEvent>()
          .map((e) => e.delta)
          .join();

      expect(thinking, 'abc');
      expect(content, 'hello');
    });

    test(
      'parses <thought> and <reasoning> tags 1 character at a time (case-insensitive)',
      () {
        const fullInput =
            'Prefix <THOUGHT>deep plan</Thought> mid <Reasoning>step A & B</REASONING> suffix';
        final parser = ThinkingStreamParser(nowMs: () => 0);

        final events = <LlmStreamEvent>[];
        for (var i = 0; i < fullInput.length; i++) {
          events.addAll(parser.addContent(fullInput[i]));
        }
        events.addAll(parser.flush());

        final thinking = events
            .whereType<ThinkingDeltaEvent>()
            .map((e) => e.delta)
            .join();
        final content = events
            .whereType<ContentDeltaEvent>()
            .map((e) => e.delta)
            .join();

        expect(thinking, 'deep planstep A & B');
        expect(content, 'Prefix  mid  suffix');
      },
    );

    test(
      'preserves ordinary angle brackets and Unicode characters cleanly',
      () {
        const input =
            'İstanbul: a < b && x < 5 <think>check 1 < 2</think> <div>ok</div>';
        final parser = ThinkingStreamParser(nowMs: () => 0);

        final events = <LlmStreamEvent>[
          ...parser.addContent(input),
          ...parser.flush(),
        ];

        final thinking = events
            .whereType<ThinkingDeltaEvent>()
            .map((e) => e.delta)
            .join();
        final content = events
            .whereType<ContentDeltaEvent>()
            .map((e) => e.delta)
            .join();

        expect(thinking, 'check 1 < 2');
        expect(content, 'İstanbul: a < b && x < 5  <div>ok</div>');
      },
    );

    test('flushes partial tag prefixes safely on stream end', () {
      final parserOutside = ThinkingStreamParser(nowMs: () => 0);
      final outEvents = <LlmStreamEvent>[
        ...parserOutside.addContent('Value is <th'),
        ...parserOutside.flush(),
      ];
      expect(
        outEvents.whereType<ContentDeltaEvent>().map((e) => e.delta).join(),
        'Value is <th',
      );

      final parserInside = ThinkingStreamParser(nowMs: () => 0);
      final inEvents = <LlmStreamEvent>[
        ...parserInside.addContent('<think>still thinking </thi'),
        ...parserInside.flush(),
      ];
      expect(
        inEvents.whereType<ThinkingDeltaEvent>().map((e) => e.delta).join(),
        'still thinking </thi',
      );
      expect(parserInside.isThinking, isFalse);
    });
  });
}
