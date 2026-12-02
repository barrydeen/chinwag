import '../../core/models/models.dart';

/// Streaming parser that separates reasoning/thinking content from visible
/// assistant text.
///
/// Supports BOTH:
/// 1. Structured SSE reasoning fields (`delta.reasoning_content`,
///    `delta.reasoning`, `delta.thought`) via [addStructuredThinking].
/// 2. Inline XML-style reasoning tags (`<think>...</think>`,
///    `<thought>...</thought>`, `<reasoning>...</reasoning>`, case-insensitive)
///    inside `delta.content`, including when opening or closing tags are split
///    across arbitrary chunk boundaries (even 1 character at a time).
class ThinkingStreamParser {
  ThinkingStreamParser({
    int Function()? nowMs,
    Stopwatch? stopwatch,
  }) : _nowMs = _buildClock(nowMs: nowMs, stopwatch: stopwatch);

  static const List<_TagPair> _tagPairs = <_TagPair>[
    _TagPair(open: '<think>', close: '</think>'),
    _TagPair(open: '<thought>', close: '</thought>'),
    _TagPair(open: '<reasoning>', close: '</reasoning>'),
  ];

  static const int _maxOpenTagLength = 11; // '<reasoning>'.length

  final int Function() _nowMs;

  String? _activeClosingTag;
  String _pendingBuffer = '';
  int _accumulatedThinkingMs = 0;
  int? _activeSegmentStartMs;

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

  /// Extracts a structured reasoning delta string from an OpenAI `delta` JSON
  /// map (`reasoning_content`, `reasoning`, or `thought`).
  static String? extractStructuredReasoning(Map<String, dynamic> delta) {
    for (final key in const <String>[
      'reasoning_content',
      'reasoning',
      'thought',
    ]) {
      final value = delta[key];
      if (value is String && value.isNotEmpty) {
        return value;
      }
    }
    return null;
  }

  /// Whether the parser is currently inside an active thinking segment.
  bool get isThinking => _activeSegmentStartMs != null;

  /// Total elapsed thinking duration in milliseconds across all thinking
  /// segments so far.
  int get thinkingDurationMs {
    final active = _activeSegmentStartMs;
    if (active == null) return _accumulatedThinkingMs;
    final delta = _nowMs() - active;
    return _accumulatedThinkingMs + (delta > 0 ? delta : 0);
  }

  /// Processes a structured reasoning delta (e.g. `delta.reasoning_content`).
  List<LlmStreamEvent> addStructuredThinking(String delta) {
    if (delta.isEmpty) return const <LlmStreamEvent>[];
    _startThinkingSegment();
    return <LlmStreamEvent>[ThinkingDeltaEvent(delta)];
  }

  /// Processes a `delta.content` text chunk, extracting any inline reasoning
  /// tag blocks even when split across multiple chunks.
  List<LlmStreamEvent> addContent(String chunk) {
    if (chunk.isEmpty) return const <LlmStreamEvent>[];

    final events = <LlmStreamEvent>[];
    final data = _pendingBuffer.isEmpty ? chunk : '$_pendingBuffer$chunk';
    _pendingBuffer = '';

    var pos = 0;
    while (pos < data.length) {
      final closingTag = _activeClosingTag;
      if (closingTag == null) {
        // Outside an inline thinking block: look for the earliest opening tag.
        final match = _findEarliestOpenTag(data, pos);
        if (match != null) {
          if (match.index > pos) {
            final visible = data.substring(pos, match.index);
            _endThinkingSegment();
            events.add(ContentDeltaEvent(visible));
          }
          _activeClosingTag = match.pair.close;
          _startThinkingSegment();
          pos = match.index + match.pair.open.length;
        } else {
          // Check if a trailing suffix starting with '<' could be a prefix of
          // any opening tag.
          final suffixStart = _findOpenTagPrefixStart(data, pos);
          if (suffixStart != null) {
            if (suffixStart > pos) {
              final visible = data.substring(pos, suffixStart);
              _endThinkingSegment();
              events.add(ContentDeltaEvent(visible));
            }
            _pendingBuffer = data.substring(suffixStart);
          } else {
            final visible = data.substring(pos);
            if (visible.isNotEmpty) {
              _endThinkingSegment();
              events.add(ContentDeltaEvent(visible));
            }
          }
          break;
        }
      } else {
        // Inside an inline thinking block: look for the matching closing tag.
        final closeIndex = _indexOfIgnoreAsciiCase(data, closingTag, pos);
        if (closeIndex != -1) {
          if (closeIndex > pos) {
            events.add(ThinkingDeltaEvent(data.substring(pos, closeIndex)));
          }
          _activeClosingTag = null;
          _endThinkingSegment();
          pos = closeIndex + closingTag.length;
        } else {
          // Hold back any trailing suffix that could be a prefix of closingTag.
          final suffixStart = _findSingleTagPrefixStart(data, pos, closingTag);
          if (suffixStart != null) {
            if (suffixStart > pos) {
              events.add(ThinkingDeltaEvent(data.substring(pos, suffixStart)));
            }
            _pendingBuffer = data.substring(suffixStart);
          } else {
            final thinking = data.substring(pos);
            if (thinking.isNotEmpty) {
              events.add(ThinkingDeltaEvent(thinking));
            }
          }
          break;
        }
      }
    }

    return events;
  }

  /// Convenience helper that processes both structured reasoning and content
  /// from a single SSE delta payload.
  List<LlmStreamEvent> addDelta({String? reasoning, String? content}) {
    final events = <LlmStreamEvent>[];
    if (reasoning != null && reasoning.isNotEmpty) {
      events.addAll(addStructuredThinking(reasoning));
    }
    if (content != null && content.isNotEmpty) {
      events.addAll(addContent(content));
    }
    return events;
  }

  /// Marks any active thinking segment as completed (e.g. when a tool call
  /// begins immediately after structured thinking).
  void markThinkingComplete() {
    if (_activeClosingTag == null) {
      _endThinkingSegment();
    }
  }

  /// Flushes any partial tag prefix buffer safely at the end of a stream and
  /// stops any active thinking timer.
  List<LlmStreamEvent> flush() {
    final events = <LlmStreamEvent>[];
    if (_pendingBuffer.isNotEmpty) {
      final remainder = _pendingBuffer;
      _pendingBuffer = '';
      if (_activeClosingTag != null) {
        events.add(ThinkingDeltaEvent(remainder));
      } else {
        _endThinkingSegment();
        events.add(ContentDeltaEvent(remainder));
      }
    }
    _activeClosingTag = null;
    _endThinkingSegment();
    return events;
  }

  void _startThinkingSegment() {
    _activeSegmentStartMs ??= _nowMs();
  }

  void _endThinkingSegment() {
    final start = _activeSegmentStartMs;
    if (start != null) {
      final elapsed = _nowMs() - start;
      if (elapsed > 0) {
        _accumulatedThinkingMs += elapsed;
      }
      _activeSegmentStartMs = null;
    }
  }

  static _OpenTagMatch? _findEarliestOpenTag(String data, int start) {
    _OpenTagMatch? best;
    for (final pair in _tagPairs) {
      final index = _indexOfIgnoreAsciiCase(data, pair.open, start);
      if (index != -1 && (best == null || index < best.index)) {
        best = _OpenTagMatch(index: index, pair: pair);
      }
    }
    return best;
  }

  static int? _findOpenTagPrefixStart(String data, int start) {
    final tailStart = data.length - (_maxOpenTagLength - 1);
    var searchFrom = tailStart > start ? tailStart : start;
    while (searchFrom < data.length) {
      final ltIndex = data.indexOf('<', searchFrom);
      if (ltIndex == -1) return null;
      final suffix = data.substring(ltIndex);
      for (final pair in _tagPairs) {
        if (suffix.length < pair.open.length &&
            _startsWithIgnoreAsciiCase(pair.open, suffix)) {
          return ltIndex;
        }
      }
      searchFrom = ltIndex + 1;
    }
    return null;
  }

  static int? _findSingleTagPrefixStart(String data, int start, String tag) {
    final tailStart = data.length - (tag.length - 1);
    var searchFrom = tailStart > start ? tailStart : start;
    while (searchFrom < data.length) {
      final ltIndex = data.indexOf('<', searchFrom);
      if (ltIndex == -1) return null;
      final suffix = data.substring(ltIndex);
      if (suffix.length < tag.length &&
          _startsWithIgnoreAsciiCase(tag, suffix)) {
        return ltIndex;
      }
      searchFrom = ltIndex + 1;
    }
    return null;
  }

  static int _indexOfIgnoreAsciiCase(
    String haystack,
    String lowerNeedle,
    int start,
  ) {
    final needleLen = lowerNeedle.length;
    final limit = haystack.length - needleLen;
    if (needleLen == 0 || start > limit) return -1;

    final firstChar = lowerNeedle.codeUnitAt(0);
    for (var i = start; i <= limit; i++) {
      if (_toAsciiLower(haystack.codeUnitAt(i)) != firstChar) continue;
      var matched = true;
      for (var j = 1; j < needleLen; j++) {
        if (_toAsciiLower(haystack.codeUnitAt(i + j)) !=
            lowerNeedle.codeUnitAt(j)) {
          matched = false;
          break;
        }
      }
      if (matched) return i;
    }
    return -1;
  }

  static bool _startsWithIgnoreAsciiCase(String lowerFull, String prefix) {
    if (prefix.length > lowerFull.length) return false;
    for (var i = 0; i < prefix.length; i++) {
      if (_toAsciiLower(prefix.codeUnitAt(i)) != lowerFull.codeUnitAt(i)) {
        return false;
      }
    }
    return true;
  }

  static int _toAsciiLower(int codeUnit) {
    if (codeUnit >= 0x41 && codeUnit <= 0x5A) {
      return codeUnit + 32;
    }
    return codeUnit;
  }
}

class _TagPair {
  const _TagPair({required this.open, required this.close});

  final String open;
  final String close;
}

class _OpenTagMatch {
  const _OpenTagMatch({required this.index, required this.pair});

  final int index;
  final _TagPair pair;
}
