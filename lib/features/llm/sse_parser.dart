import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

/// A single decoded Server-Sent Events (SSE) frame.
@immutable
class SseEvent {
  const SseEvent({
    this.event,
    required this.data,
    this.id,
  });

  final String? event;
  final String data;
  final String? id;

  /// Whether this event is the OpenAI stream terminator (`[DONE]`).
  bool get isDone => data.trim() == '[DONE]';

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is SseEvent &&
            other.event == event &&
            other.data == data &&
            other.id == id;
  }

  @override
  int get hashCode => Object.hash(event, data, id);

  @override
  String toString() => 'SseEvent(event: $event, id: $id, data: $data)';
}

/// Robust Server-Sent Events (SSE) decoder for OpenAI-compatible HTTP streams.
///
/// Handles arbitrary UTF-8 byte splits, `\r\n` / `\n` / `\r` line endings
/// (including `\r\n` split across chunk boundaries), multi-line `data:` events,
/// comment/heartbeat lines (`:`), `[DONE]` sentinels, and malformed JSON
/// resilience.
class SseParser {
  const SseParser();

  /// Decodes raw UTF-8 HTTP response chunks into [SseEvent] frames.
  ///
  /// When [stopOnDone] is `true` (default), encountering a `[DONE]` sentinel
  /// terminates the stream cleanly without emitting the sentinel frame.
  Stream<SseEvent> parseBytes(
    Stream<List<int>> byteStream, {
    bool stopOnDone = true,
  }) {
    final textStream = const Utf8Decoder(allowMalformed: true).bind(byteStream);
    return parseStrings(textStream, stopOnDone: stopOnDone);
  }

  /// Decodes arbitrary text chunks into [SseEvent] frames.
  Stream<SseEvent> parseStrings(
    Stream<String> textStream, {
    bool stopOnDone = true,
  }) async* {
    final lineBuffer = StringBuffer();
    final dataLines = <String>[];
    String? eventType;
    String? eventId;
    var pendingCarriageReturn = false;
    var isFirstChunk = true;

    SseEvent? flushEvent() {
      if (dataLines.isEmpty) {
        eventType = null;
        eventId = null;
        return null;
      }
      final event = SseEvent(
        event: eventType,
        data: dataLines.join('\n'),
        id: eventId,
      );
      dataLines.clear();
      eventType = null;
      eventId = null;
      return event;
    }

    // Returns events to emit (normally 0 or 1, or 2 if a server omits a blank
    // line right before `data: [DONE]`).
    List<SseEvent> processLine(String rawLine) {
      var line = rawLine;
      if (isFirstChunk) {
        isFirstChunk = false;
        if (line.startsWith('\uFEFF')) {
          line = line.substring(1);
        }
      }

      if (line.isEmpty) {
        final flushed = flushEvent();
        return flushed == null ? const <SseEvent>[] : <SseEvent>[flushed];
      }

      // SSE comment / keep-alive heartbeat line.
      if (line.startsWith(':')) {
        return const <SseEvent>[];
      }

      final colonIndex = line.indexOf(':');
      final String field;
      final String value;
      if (colonIndex == -1) {
        field = line;
        value = '';
      } else {
        field = line.substring(0, colonIndex);
        var rest = line.substring(colonIndex + 1);
        // Per SSE spec, strip at most one leading ASCII space after ':'.
        if (rest.startsWith(' ')) {
          rest = rest.substring(1);
        }
        value = rest;
      }

      switch (field) {
        case 'data':
          // Safeguard for non-compliant servers that emit `data: [DONE]`
          // immediately after a JSON data line without an intervening blank line.
          if (value.trim() == '[DONE]' && dataLines.isNotEmpty) {
            final previous = flushEvent();
            final doneEvent = SseEvent(
              event: eventType,
              data: value,
              id: eventId,
            );
            return <SseEvent>[
              ?previous,
              doneEvent,
            ];
          }
          dataLines.add(value);
        case 'event':
          eventType = value;
        case 'id':
          if (!value.contains('\u0000')) {
            eventId = value;
          }
        default:
          // Ignore `retry` and unknown fields per SSE spec.
          break;
      }

      return const <SseEvent>[];
    }

    await for (final chunk in textStream) {
      if (chunk.isEmpty) continue;

      var index = 0;
      if (pendingCarriageReturn) {
        pendingCarriageReturn = false;
        if (chunk.codeUnitAt(0) == 0x0A /* \n */) {
          index = 1;
        }
      }

      for (; index < chunk.length; index++) {
        final codeUnit = chunk.codeUnitAt(index);
        if (codeUnit == 0x0A /* \n */) {
          final events = processLine(lineBuffer.toString());
          lineBuffer.clear();
          for (final event in events) {
            if (stopOnDone && event.isDone) return;
            yield event;
          }
        } else if (codeUnit == 0x0D /* \r */) {
          final events = processLine(lineBuffer.toString());
          lineBuffer.clear();
          for (final event in events) {
            if (stopOnDone && event.isDone) return;
            yield event;
          }
          if (index + 1 < chunk.length &&
              chunk.codeUnitAt(index + 1) == 0x0A /* \n */) {
            index++;
          } else if (index + 1 == chunk.length) {
            pendingCarriageReturn = true;
          }
        } else {
          lineBuffer.writeCharCode(codeUnit);
        }
      }
    }

    // Flush any trailing line without a terminating newline.
    if (lineBuffer.isNotEmpty) {
      final events = processLine(lineBuffer.toString());
      lineBuffer.clear();
      for (final event in events) {
        if (stopOnDone && event.isDone) return;
        yield event;
      }
    }

    // Flush any remaining buffered event at EOF.
    final trailing = flushEvent();
    if (trailing != null) {
      if (stopOnDone && trailing.isDone) return;
      yield trailing;
    }
  }

  /// Decodes raw UTF-8 SSE bytes directly into JSON objects, stopping on
  /// `[DONE]` and gracefully skipping empty or malformed JSON frames.
  Stream<Map<String, dynamic>> parseJsonBytes(
    Stream<List<int>> byteStream, {
    void Function(String rawData, Object error)? onMalformedJson,
  }) {
    return _decodeJsonEvents(
      parseBytes(byteStream, stopOnDone: true),
      onMalformedJson: onMalformedJson,
    );
  }

  /// Decodes text SSE chunks directly into JSON objects, stopping on `[DONE]`
  /// and gracefully skipping empty or malformed JSON frames.
  Stream<Map<String, dynamic>> parseJsonStrings(
    Stream<String> textStream, {
    void Function(String rawData, Object error)? onMalformedJson,
  }) {
    return _decodeJsonEvents(
      parseStrings(textStream, stopOnDone: true),
      onMalformedJson: onMalformedJson,
    );
  }

  Stream<Map<String, dynamic>> _decodeJsonEvents(
    Stream<SseEvent> events, {
    void Function(String rawData, Object error)? onMalformedJson,
  }) async* {
    await for (final event in events) {
      final trimmed = event.data.trim();
      if (trimmed.isEmpty) continue;
      if (trimmed == '[DONE]') return;
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map<String, dynamic>) {
          yield decoded;
        } else if (decoded is Map) {
          yield Map<String, dynamic>.from(decoded);
        } else {
          onMalformedJson?.call(
            trimmed,
            const FormatException('SSE JSON payload is not an object.'),
          );
        }
      } catch (error) {
        onMalformedJson?.call(trimmed, error);
      }
    }
  }
}
