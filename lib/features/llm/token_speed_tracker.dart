import '../../core/models/models.dart';

/// Tracks live and final token generation speed (`tok/s`) for a streaming turn.
///
/// Timing starts on the first generated text delta (excluding TTFT). During
/// streaming, completion tokens are estimated from streamed characters
/// (`(chars / 4).ceil()`). If the server supplies exact `usage.completion_tokens`,
/// telemetry reconciles to exact counts (`isEstimated == false`).
class TokenSpeedTracker {
  TokenSpeedTracker({
    int Function()? nowMs,
    Stopwatch? stopwatch,
    this.minLiveWindowMs = 200,
    this.charsPerToken = 4.0,
  }) : assert(minLiveWindowMs >= 0),
       assert(charsPerToken > 0),
       _nowMs = _buildClock(nowMs: nowMs, stopwatch: stopwatch);

  /// Minimum elapsed generation duration before reporting a non-zero live
  /// `tok/s` rate, preventing wild early spikes on the first few tokens.
  final int minLiveWindowMs;

  /// Average characters per token used for live/fallback estimation.
  final double charsPerToken;

  final int Function() _nowMs;

  int? _firstTokenMs;
  int? _finalizedDurationMs;
  int _streamedChars = 0;
  int? _exactCompletionTokens;
  int? _promptTokens;

  static int Function() _buildClock({
    int Function()? nowMs,
    Stopwatch? stopwatch,
  }) {
    if (nowMs != null) return nowMs;
    if (stopwatch != null) {
      if (!stopwatch.isRunning) {
        stopwatch.start();
      }
      return () => stopwatch.elapsedMilliseconds;
    }
    final internal = Stopwatch()..start();
    return () => internal.elapsedMilliseconds;
  }

  /// Whether at least one generated token/delta has been observed.
  bool get hasStarted => _firstTokenMs != null;

  /// Whether [finalize] has been called.
  bool get isFinalized => _finalizedDurationMs != null;

  /// Records a generated text chunk (content, thinking, or tool call args).
  void recordText(String text) {
    if (text.isEmpty) return;
    _firstTokenMs ??= _nowMs();
    _streamedChars += text.length;
  }

  /// Records server-reported token usage metadata.
  void recordUsage({int? promptTokens, int? completionTokens}) {
    if (promptTokens != null && promptTokens >= 0) {
      _promptTokens = promptTokens;
    }
    if (completionTokens != null &&
        (completionTokens > 0 ||
            (completionTokens == 0 && _streamedChars == 0))) {
      _exactCompletionTokens = completionTokens;
      _firstTokenMs ??= _nowMs();
    }
  }

  /// Returns the current live [TokenTelemetry] snapshot without freezing timing.
  TokenTelemetry snapshot() {
    return _buildTelemetry(isFinal: isFinalized);
  }

  /// Freezes elapsed generation duration and returns the final [TokenTelemetry].
  TokenTelemetry finalize() {
    _finalizedDurationMs ??= _currentElapsedMs();
    return _buildTelemetry(isFinal: true);
  }

  /// Resets all counters and timestamps.
  void reset() {
    _firstTokenMs = null;
    _finalizedDurationMs = null;
    _streamedChars = 0;
    _exactCompletionTokens = null;
    _promptTokens = null;
  }

  int _currentElapsedMs() {
    if (_finalizedDurationMs != null) return _finalizedDurationMs!;
    final start = _firstTokenMs;
    if (start == null) return 0;
    final elapsed = _nowMs() - start;
    return elapsed > 0 ? elapsed : 0;
  }

  int _estimatedCompletionTokens() {
    if (_streamedChars <= 0) return 0;
    final est = (_streamedChars / charsPerToken).ceil();
    return est > 0 ? est : 1;
  }

  TokenTelemetry _buildTelemetry({required bool isFinal}) {
    final hasExact = _exactCompletionTokens != null;
    final completionTokens = hasExact
        ? _exactCompletionTokens!
        : _estimatedCompletionTokens();
    final durationMs = _currentElapsedMs();

    var tokPerSec = 0.0;
    if (completionTokens > 0 && durationMs > 0) {
      if (isFinal || durationMs >= minLiveWindowMs) {
        tokPerSec = completionTokens / (durationMs / 1000.0);
      }
    }

    return TokenTelemetry(
      completionTokens: completionTokens,
      promptTokens: _promptTokens,
      durationMs: durationMs,
      tokensPerSecond: tokPerSec,
      isEstimated: !hasExact,
    );
  }
}
