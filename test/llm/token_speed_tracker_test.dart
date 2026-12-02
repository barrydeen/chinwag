import 'package:chinwag/features/llm/llm.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeStopwatch implements Stopwatch {
  int _elapsedMs = 0;
  bool _running = false;

  void advanceMs(int ms) {
    if (_running) {
      _elapsedMs += ms;
    }
  }

  @override
  int get elapsedMilliseconds => _elapsedMs;

  @override
  int get elapsedMicroseconds => _elapsedMs * 1000;

  @override
  Duration get elapsed => Duration(milliseconds: _elapsedMs);

  @override
  int get elapsedTicks => _elapsedMs;

  @override
  int get frequency => 1000;

  @override
  bool get isRunning => _running;

  @override
  void reset() {
    _elapsedMs = 0;
  }

  @override
  void start() {
    _running = true;
  }

  @override
  void stop() {
    _running = false;
  }
}

void main() {
  group('TokenSpeedTracker', () {
    test(
      'excludes TTFT and avoids early live spikes before minLiveWindowMs',
      () {
        var nowMs = 5000; // Simulate 5s TTFT before first token arrives.
        final tracker = TokenSpeedTracker(
          nowMs: () => nowMs,
          minLiveWindowMs: 200,
        );

        expect(tracker.hasStarted, isFalse);
        expect(tracker.snapshot().tokensPerSecond, 0.0);

        // Empty text does not start timing.
        tracker.recordText('');
        expect(tracker.hasStarted, isFalse);

        // First token arrives at t = 5000ms (8 chars -> 2 estimated tokens).
        tracker.recordText('12345678');
        expect(tracker.hasStarted, isTrue);

        // 50ms later: still below 200ms min window -> no wild spike!
        nowMs = 5050;
        final early = tracker.snapshot();
        expect(early.completionTokens, 2);
        expect(early.durationMs, 50);
        expect(early.tokensPerSecond, 0.0);
        expect(early.isEstimated, isTrue);

        // 500ms after first token, total 80 chars -> 20 tokens -> 40.0 tok/s.
        tracker.recordText('a' * 72);
        nowMs = 5500;
        final mid = tracker.snapshot();
        expect(mid.completionTokens, 20);
        expect(mid.durationMs, 500);
        expect(mid.tokensPerSecond, closeTo(40.0, 0.001));
        expect(mid.isEstimated, isTrue);
      },
    );

    test('reconciles to exact server usage counts when provided', () {
      var nowMs = 1000;
      final tracker = TokenSpeedTracker(nowMs: () => nowMs);

      tracker.recordText('Thinking text ');
      nowMs = 1500;
      tracker.recordText('Final response text');
      nowMs = 2000;

      tracker.recordUsage(promptTokens: 120, completionTokens: 64);
      final finalTelemetry = tracker.finalize();

      expect(finalTelemetry.promptTokens, 120);
      expect(finalTelemetry.completionTokens, 64);
      expect(finalTelemetry.durationMs, 1000);
      expect(finalTelemetry.tokensPerSecond, closeTo(64.0, 0.001));
      expect(finalTelemetry.isEstimated, isFalse);

      // Advancing clock after finalize does not alter frozen duration.
      nowMs = 9999;
      expect(tracker.snapshot().durationMs, 1000);
      expect(tracker.snapshot().tokensPerSecond, closeTo(64.0, 0.001));
    });

    test('handles zero elapsed time safely without division by zero', () {
      const fixedNow = 100;
      final tracker = TokenSpeedTracker(nowMs: () => fixedNow);
      tracker.recordText('instant response');

      final finalized = tracker.finalize();
      expect(finalized.durationMs, 0);
      expect(finalized.tokensPerSecond, 0.0);
      expect(finalized.completionTokens, 4);
      expect(finalized.isEstimated, isTrue);
    });

    test(
      'computes final tok/s for fast responses shorter than minLiveWindowMs',
      () {
        var nowMs = 100;
        final tracker = TokenSpeedTracker(
          nowMs: () => nowMs,
          minLiveWindowMs: 200,
        );

        tracker.recordText('a' * 40); // 10 estimated tokens
        nowMs = 150; // 50ms total
        expect(tracker.snapshot().tokensPerSecond, 0.0);

        final finalized = tracker.finalize();
        expect(finalized.durationMs, 50);
        expect(finalized.tokensPerSecond, closeTo(200.0, 0.001));
      },
    );

    test('supports injectable Stopwatch and reset()', () {
      final sw = _FakeStopwatch();
      final tracker = TokenSpeedTracker(stopwatch: sw);

      expect(sw.isRunning, isTrue);
      tracker.recordText('abcd' * 5); // 5 tokens
      sw.advanceMs(250);
      expect(tracker.snapshot().tokensPerSecond, closeTo(20.0, 0.001));

      tracker.reset();
      expect(tracker.hasStarted, isFalse);
      expect(tracker.isFinalized, isFalse);
      expect(tracker.snapshot().completionTokens, 0);
    });
  });
}
