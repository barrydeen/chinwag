import 'package:flutter/foundation.dart';

import 'message.dart';

const Object _unset = Object();

/// Low-level events emitted from a single OpenAI SSE chat completion stream.
@immutable
sealed class LlmStreamEvent {
  const LlmStreamEvent();
}

/// A delta belonging to the model's reasoning/thinking trace.
@immutable
final class ThinkingDeltaEvent extends LlmStreamEvent {
  const ThinkingDeltaEvent(this.delta);

  final String delta;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ThinkingDeltaEvent && other.delta == delta;

  @override
  int get hashCode => delta.hashCode;
}

/// A visible assistant answer text delta.
@immutable
final class ContentDeltaEvent extends LlmStreamEvent {
  const ContentDeltaEvent(this.delta);

  final String delta;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ContentDeltaEvent && other.delta == delta;

  @override
  int get hashCode => delta.hashCode;
}

/// A streamed OpenAI tool call delta chunk.
@immutable
final class ToolCallDeltaEvent extends LlmStreamEvent {
  const ToolCallDeltaEvent({
    required this.index,
    this.id,
    this.name,
    this.argumentsDelta,
  });

  final int index;
  final String? id;
  final String? name;
  final String? argumentsDelta;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is ToolCallDeltaEvent &&
            other.index == index &&
            other.id == id &&
            other.name == name &&
            other.argumentsDelta == argumentsDelta;
  }

  @override
  int get hashCode => Object.hash(index, id, name, argumentsDelta);
}

/// Usage metadata returned by the server (e.g. via `stream_options.include_usage`).
@immutable
final class UsageEvent extends LlmStreamEvent {
  const UsageEvent({
    this.promptTokens,
    this.completionTokens,
  });

  final int? promptTokens;
  final int? completionTokens;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is UsageEvent &&
            other.promptTokens == promptTokens &&
            other.completionTokens == completionTokens;
  }

  @override
  int get hashCode => Object.hash(promptTokens, completionTokens);
}

/// Stream finish notification.
@immutable
final class FinishEvent extends LlmStreamEvent {
  const FinishEvent(this.finishReason);

  final String? finishReason;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FinishEvent && other.finishReason == finishReason;

  @override
  int get hashCode => finishReason.hashCode;
}

/// Live or finalized token generation speed telemetry.
@immutable
class TokenTelemetry {
  const TokenTelemetry({
    this.completionTokens = 0,
    this.promptTokens,
    this.durationMs = 0,
    this.tokensPerSecond = 0.0,
    this.isEstimated = true,
  });

  static const TokenTelemetry zero = TokenTelemetry();

  final int completionTokens;
  final int? promptTokens;
  final int durationMs;
  final double tokensPerSecond;
  final bool isEstimated;

  TokenTelemetry copyWith({
    int? completionTokens,
    Object? promptTokens = _unset,
    int? durationMs,
    double? tokensPerSecond,
    bool? isEstimated,
  }) {
    return TokenTelemetry(
      completionTokens: completionTokens ?? this.completionTokens,
      promptTokens: identical(promptTokens, _unset)
          ? this.promptTokens
          : promptTokens as int?,
      durationMs: durationMs ?? this.durationMs,
      tokensPerSecond: tokensPerSecond ?? this.tokensPerSecond,
      isEstimated: isEstimated ?? this.isEstimated,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is TokenTelemetry &&
            other.completionTokens == completionTokens &&
            other.promptTokens == promptTokens &&
            other.durationMs == durationMs &&
            other.tokensPerSecond == tokensPerSecond &&
            other.isEstimated == isEstimated;
  }

  @override
  int get hashCode => Object.hash(
        completionTokens,
        promptTokens,
        durationMs,
        tokensPerSecond,
        isEstimated,
      );
}

/// OpenAI function-tool definition exposed to the LLM.
@immutable
class ToolDefinition {
  const ToolDefinition({
    required this.name,
    required this.description,
    required this.parametersSchema,
  });

  final String name;
  final String description;
  final Map<String, Object?> parametersSchema;

  Map<String, Object?> toOpenAiJson() {
    return <String, Object?>{
      'type': 'function',
      'function': <String, Object?>{
        'name': name,
        'description': description,
        'parameters': parametersSchema,
      },
    };
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is ToolDefinition &&
            other.name == name &&
            other.description == description &&
            mapEquals(other.parametersSchema, parametersSchema);
  }

  @override
  int get hashCode => Object.hash(name, description, parametersSchema.length);
}

/// A web citation or search result source returned by a tool.
@immutable
class ToolSource {
  const ToolSource({
    required this.title,
    required this.url,
    this.snippet = '',
  });

  final String title;
  final String url;
  final String snippet;

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'title': title,
      'url': url,
      'snippet': snippet,
    };
  }

  factory ToolSource.fromJson(Map<String, dynamic> json) {
    return ToolSource(
      title: (json['title'] as String?) ?? '',
      url: (json['url'] as String?) ?? '',
      snippet: (json['snippet'] as String?) ?? '',
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is ToolSource &&
            other.title == title &&
            other.url == url &&
            other.snippet == snippet;
  }

  @override
  int get hashCode => Object.hash(title, url, snippet);
}

/// Output produced by executing a single client-side tool call.
@immutable
class ToolExecutionResult {
  const ToolExecutionResult({
    required this.toolCallId,
    required this.toolName,
    required this.outputText,
    required this.displaySummary,
    this.sources = const <ToolSource>[],
    this.isError = false,
  });

  final String toolCallId;
  final String toolName;

  /// Payload fed back to the LLM in the `role: "tool"` message.
  final String outputText;

  /// Compact single-line summary shown in the minimal UI chip.
  final String displaySummary;

  final List<ToolSource> sources;
  final bool isError;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is ToolExecutionResult &&
            other.toolCallId == toolCallId &&
            other.toolName == toolName &&
            other.outputText == outputText &&
            other.displaySummary == displaySummary &&
            listEquals(other.sources, sources) &&
            other.isError == isError;
  }

  @override
  int get hashCode => Object.hash(
        toolCallId,
        toolName,
        outputText,
        displaySummary,
        Object.hashAll(sources),
        isError,
      );
}

/// Live UI representation of a tool call running or completed during a turn.
@immutable
class ToolCallStatus {
  const ToolCallStatus({
    required this.id,
    required this.name,
    required this.argumentsJson,
    this.isRunning = true,
    this.summary,
    this.outputText,
    this.sources = const <ToolSource>[],
    this.isError = false,
  });

  final String id;
  final String name;
  final String argumentsJson;
  final bool isRunning;
  final String? summary;
  final String? outputText;
  final List<ToolSource> sources;
  final bool isError;

  ToolCallStatus copyWith({
    String? id,
    String? name,
    String? argumentsJson,
    bool? isRunning,
    Object? summary = _unset,
    Object? outputText = _unset,
    List<ToolSource>? sources,
    bool? isError,
  }) {
    return ToolCallStatus(
      id: id ?? this.id,
      name: name ?? this.name,
      argumentsJson: argumentsJson ?? this.argumentsJson,
      isRunning: isRunning ?? this.isRunning,
      summary: identical(summary, _unset) ? this.summary : summary as String?,
      outputText: identical(outputText, _unset)
          ? this.outputText
          : outputText as String?,
      sources: sources ?? this.sources,
      isError: isError ?? this.isError,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is ToolCallStatus &&
            other.id == id &&
            other.name == name &&
            other.argumentsJson == argumentsJson &&
            other.isRunning == isRunning &&
            other.summary == summary &&
            other.outputText == outputText &&
            listEquals(other.sources, sources) &&
            other.isError == isError;
  }

  @override
  int get hashCode => Object.hash(
        id,
        name,
        argumentsJson,
        isRunning,
        summary,
        outputText,
        Object.hashAll(sources),
        isError,
      );
}

/// High-level streaming snapshot emitted by `ChatOrchestrator` for the active turn.
@immutable
class LlmTurnUpdate {
  const LlmTurnUpdate({
    this.thinkingText = '',
    this.thinkingDurationMs = 0,
    this.isThinking = false,
    this.contentText = '',
    this.activeToolCalls = const <ToolCallStatus>[],
    this.telemetry = TokenTelemetry.zero,
    this.noticeMessage,
    this.isDone = false,
    this.errorMessage,
    this.persistedMessages = const <ChatMessage>[],
  });

  final String thinkingText;
  final int thinkingDurationMs;
  final bool isThinking;
  final String contentText;
  final List<ToolCallStatus> activeToolCalls;
  final TokenTelemetry telemetry;

  /// Non-fatal informational notice (e.g. tools unsupported fallback).
  final String? noticeMessage;

  final bool isDone;
  final String? errorMessage;

  /// Updated list of conversation messages after persistence milestones.
  final List<ChatMessage> persistedMessages;

  LlmTurnUpdate copyWith({
    String? thinkingText,
    int? thinkingDurationMs,
    bool? isThinking,
    String? contentText,
    List<ToolCallStatus>? activeToolCalls,
    TokenTelemetry? telemetry,
    Object? noticeMessage = _unset,
    bool? isDone,
    Object? errorMessage = _unset,
    List<ChatMessage>? persistedMessages,
  }) {
    return LlmTurnUpdate(
      thinkingText: thinkingText ?? this.thinkingText,
      thinkingDurationMs: thinkingDurationMs ?? this.thinkingDurationMs,
      isThinking: isThinking ?? this.isThinking,
      contentText: contentText ?? this.contentText,
      activeToolCalls: activeToolCalls ?? this.activeToolCalls,
      telemetry: telemetry ?? this.telemetry,
      noticeMessage: identical(noticeMessage, _unset)
          ? this.noticeMessage
          : noticeMessage as String?,
      isDone: isDone ?? this.isDone,
      errorMessage: identical(errorMessage, _unset)
          ? this.errorMessage
          : errorMessage as String?,
      persistedMessages: persistedMessages ?? this.persistedMessages,
    );
  }
}
