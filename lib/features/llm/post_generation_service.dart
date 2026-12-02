import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/interfaces/interfaces.dart';
import '../../core/models/models.dart';
import 'openai_llm_client.dart';

/// Default implementation of [PostGenerationService] backed by [LlmClient].
///
/// Routes auxiliary post-generation tasks (chat title generation, 3 follow-up
/// question suggestions, and selective local user memory updates) to the user's
/// configured auxiliary endpoint/model, falling back seamlessly to the active
/// chat model when no auxiliary model is set or the auxiliary endpoint has been
/// deleted.
class PostGenerationServiceImpl implements PostGenerationService {
  PostGenerationServiceImpl({
    required this._llmClient,
    required this._endpointRepository,
    required this._settingsRepository,
    required this._memoryRepository,
  });

  static const int _maxTitleChars = 60;
  static const int _maxTitleInputChars = 1000;
  static const int _maxFollowUpContextMessages = 6;
  static const int _maxFollowUpMessageChars = 1500;
  static const int _maxFollowUpCount = 3;
  static const int _maxMemoryUserChars = 2500;
  static const int _maxMemoryAssistantChars = 1500;

  static final RegExp _codeFenceRegex = RegExp(
    r'```(?:[a-zA-Z0-9_-]+)?\s*\n?([\s\S]*?)```',
  );
  static final RegExp _titlePrefixRegex = RegExp(
    r'^(?:chat\s+title|title|topic|subject)\s*:\s*',
    caseSensitive: false,
  );
  static final RegExp _leadingListMarkerRegex = RegExp(
    r'^\s*(?:[-*•]+|\d+[.)]|\(\d+\)|Q\d+[:.)]?)\s+',
    caseSensitive: false,
  );
  static final RegExp _numberedOrBulletedLineRegex = RegExp(
    r'^\s*(?:[-*•]+|\d+[.)]|\(\d+\)|Q\d+[:.)]?)\s+\S',
    caseSensitive: false,
  );

  final LlmClient _llmClient;
  final EndpointRepository _endpointRepository;
  final SettingsRepository _settingsRepository;
  final MemoryRepository _memoryRepository;

  Future<AuxModelTarget> _resolveTarget({
    required AppSettings settings,
    required EndpointConfig fallbackEndpoint,
    required String fallbackModelId,
  }) async {
    if (settings.hasAuxModel) {
      final auxEndpointId = settings.auxEndpointId!.trim();
      final auxModelId = settings.auxModelId!.trim();
      try {
        final auxEndpoint = await _endpointRepository.getEndpoint(auxEndpointId);
        if (auxEndpoint != null) {
          return AuxModelTarget(
            endpoint: auxEndpoint,
            modelId: auxModelId,
          );
        }
      } catch (_) {
        // Fall back seamlessly to the active conversation endpoint/model.
      }
    }

    return AuxModelTarget(
      endpoint: fallbackEndpoint,
      modelId: fallbackModelId,
    );
  }

  @override
  Future<String?> generateTitle({
    required EndpointConfig fallbackEndpoint,
    required String fallbackModelId,
    required String userPrompt,
    required String assistantResponse,
    CancellationToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return null;
    }

    final clippedUser = _truncate(userPrompt.trim(), _maxTitleInputChars);
    final clippedAssistant =
        _truncate(assistantResponse.trim(), _maxTitleInputChars);
    if (clippedUser.isEmpty && clippedAssistant.isEmpty) {
      return null;
    }

    try {
      final settings = await _settingsRepository.loadSettings();
      if (cancelToken?.isCancelled ?? false) return null;

      final target = await _resolveTarget(
        settings: settings,
        fallbackEndpoint: fallbackEndpoint,
        fallbackModelId: fallbackModelId,
      );
      if (cancelToken?.isCancelled ?? false) return null;

      final messages = <Map<String, dynamic>>[
        <String, dynamic>{
          'role': 'system',
          'content':
              'Generate a crisp, descriptive 3 to 6 word title capturing the '
              'topic of the conversation below.\n'
              'Output ONLY the plain text title — no quotation marks, no '
              'markdown, no prefixes like "Title:", and no trailing period.',
        },
        <String, dynamic>{
          'role': 'user',
          'content':
              'User: $clippedUser\n\nAssistant: $clippedAssistant',
        },
      ];

      final raw = await _llmClient.completeChat(
        endpoint: target.endpoint,
        modelId: target.modelId,
        messages: messages,
        temperature: 0.3,
        maxTokens: 256,
        cancelToken: cancelToken,
      );

      if (cancelToken?.isCancelled ?? false) return null;
      return cleanTitle(raw);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<String>> generateFollowUps({
    required EndpointConfig fallbackEndpoint,
    required String fallbackModelId,
    required List<ChatMessage> recentMessages,
    CancellationToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const <String>[];
    }

    try {
      final settings = await _settingsRepository.loadSettings();
      if (!settings.followUpsEnabled || (cancelToken?.isCancelled ?? false)) {
        return const <String>[];
      }

      final transcript = _buildFollowUpTranscript(recentMessages);
      if (transcript.isEmpty) {
        return const <String>[];
      }

      final target = await _resolveTarget(
        settings: settings,
        fallbackEndpoint: fallbackEndpoint,
        fallbackModelId: fallbackModelId,
      );
      if (cancelToken?.isCancelled ?? false) {
        return const <String>[];
      }

      final messages = <Map<String, dynamic>>[
        <String, dynamic>{
          'role': 'system',
          'content':
              'You suggest helpful next questions for an ongoing conversation.\n'
              'Based on the recent conversation, generate exactly 3 concise, '
              'distinct, high-value follow-up questions the user might '
              'naturally ask next.\n'
              'Keep each question short, specific to the topic, and directly '
              'actionable.\n'
              'Respond with ONLY strict JSON in this exact schema and nothing '
              'else:\n'
              '{"questions": ["Question 1?", "Question 2?", "Question 3?"]}',
        },
        <String, dynamic>{
          'role': 'user',
          'content': transcript,
        },
      ];

      final raw = await _llmClient.completeChat(
        endpoint: target.endpoint,
        modelId: target.modelId,
        messages: messages,
        temperature: 0.5,
        maxTokens: 512,
        cancelToken: cancelToken,
      );

      if (cancelToken?.isCancelled ?? false) {
        return const <String>[];
      }

      return parseFollowUpsResponse(raw);
    } catch (_) {
      return const <String>[];
    }
  }

  @override
  Future<MemoryUpdateResult> maybeUpdateMemory({
    required EndpointConfig fallbackEndpoint,
    required String fallbackModelId,
    required String userPrompt,
    required String assistantResponse,
    CancellationToken? cancelToken,
  }) async {
    final settings = await _settingsRepository.loadSettings();
    final existing = await _memoryRepository.readMemory();

    if (!settings.memoryEnabled) {
      return MemoryUpdateResult(
        updated: false,
        memory: existing,
        reason: 'Memory disabled',
      );
    }

    if (cancelToken?.isCancelled ?? false) {
      return MemoryUpdateResult(
        updated: false,
        memory: existing,
        reason: 'Cancelled',
      );
    }

    final clippedUser = _truncate(userPrompt.trim(), _maxMemoryUserChars);
    if (clippedUser.isEmpty) {
      return MemoryUpdateResult(
        updated: false,
        memory: existing,
        reason: 'Empty user prompt',
      );
    }
    final clippedAssistant =
        _truncate(assistantResponse.trim(), _maxMemoryAssistantChars);

    final maxChars = AppSettings.clampMemoryMaxChars(settings.memoryMaxChars);

    try {
      final target = await _resolveTarget(
        settings: settings,
        fallbackEndpoint: fallbackEndpoint,
        fallbackModelId: fallbackModelId,
      );
      if (cancelToken?.isCancelled ?? false) {
        return MemoryUpdateResult(
          updated: false,
          memory: existing,
          reason: 'Cancelled',
        );
      }

      final existingSection = existing.trim().isEmpty
          ? '(empty)'
          : existing.trim();

      final messages = <Map<String, dynamic>>[
        <String, dynamic>{
          'role': 'system',
          'content':
              'You maintain a concise, high-signal local memory file about the '
              'user across conversations.\n\n'
              'STRICT SELECTIVITY RULES:\n'
              '- Most exchanges should NOT save or modify memory '
              '("should_update": false). Be conservative.\n'
              '- ONLY update when the user shares durable, personally '
              'relevant, reusable facts: e.g., name, role/work, ongoing '
              'projects, preferred tech stack, strong formatting/workflow '
              'preferences, recurring constraints, or an explicit "remember '
              'that..." instruction.\n'
              '- NEVER save transient questions, one-off debugging snippets, '
              'general world knowledge, greetings, chit-chat, or facts already '
              'present in the existing memory.\n'
              '- When updating, output the COMPLETE updated memory document as '
              'concise markdown bullet points ("- ..."), merging duplicates '
              'and consolidating or pruning older lower-value entries if '
              'needed so the entire document fits strictly within $maxChars '
              'characters.\n\n'
              'Respond with ONLY strict JSON and nothing else:\n'
              '- If no update is warranted: {"should_update": false}\n'
              '- If an update is warranted: '
              '{"should_update": true, "memory": "- Fact 1\\n- Fact 2", '
              '"reason": "Short explanation"}',
        },
        <String, dynamic>{
          'role': 'user',
          'content':
              'Existing memory (limit: $maxChars chars):\n'
              '$existingSection\n\n'
              'Latest exchange:\n'
              'User: $clippedUser\n\n'
              'Assistant: $clippedAssistant',
        },
      ];

      final raw = await _llmClient.completeChat(
        endpoint: target.endpoint,
        modelId: target.modelId,
        messages: messages,
        temperature: 0.1,
        cancelToken: cancelToken,
      );

      if (cancelToken?.isCancelled ?? false) {
        return MemoryUpdateResult(
          updated: false,
          memory: existing,
          reason: 'Cancelled',
        );
      }

      final parsed = parseMemoryUpdateResponse(raw);
      if (parsed == null || !parsed.shouldUpdate) {
        return MemoryUpdateResult(
          updated: false,
          memory: existing,
          reason: parsed?.reason,
        );
      }

      final candidate = _normalizeMultiline(parsed.memory ?? '');
      final normalizedExisting = _normalizeMultiline(existing);
      if (candidate.isEmpty || candidate == normalizedExisting) {
        return MemoryUpdateResult(
          updated: false,
          memory: existing,
          reason: parsed.reason,
        );
      }

      final saved = await _memoryRepository.writeMemory(
        candidate,
        maxChars: maxChars,
      );
      if (_normalizeMultiline(saved) == normalizedExisting) {
        return MemoryUpdateResult(
          updated: false,
          memory: existing,
          reason: parsed.reason,
        );
      }

      return MemoryUpdateResult(
        updated: true,
        memory: saved,
        reason: parsed.reason,
      );
    } catch (_) {
      return MemoryUpdateResult(
        updated: false,
        memory: existing,
      );
    }
  }

  /// Cleans and normalizes a model-generated conversation title.
  @visibleForTesting
  static String? cleanTitle(String raw) {
    var text = OpenAiLlmClient.stripReasoningBlocks(raw).trim();
    if (text.isEmpty) return null;

    text = _unwrapCodeFence(text).trim();
    if (text.isEmpty) return null;

    // Take the first non-empty line to discard any trailing commentary.
    final lines = text
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    if (lines.isEmpty) return null;
    text = lines.first;

    text = text.replaceFirst(_titlePrefixRegex, '').trim();
    text = text.replaceFirst(RegExp(r'^[#>*\-•\s]+'), '').trim();
    text = text.replaceAll('**', '').replaceAll('__', '').trim();
    text = _stripSurroundingQuotes(text);
    text = text.replaceFirst(_titlePrefixRegex, '').trim();
    text = _stripSurroundingQuotes(text);
    text = text.replaceAll(RegExp(r'\s+'), ' ').trim();

    if (text.endsWith('.') && !text.endsWith('...')) {
      text = text.substring(0, text.length - 1).trimRight();
    }

    if (text.isEmpty) return null;

    if (text.length <= _maxTitleChars) {
      return text;
    }

    final clipped = text.substring(0, _maxTitleChars);
    final lastSpace = clipped.lastIndexOf(' ');
    if (lastSpace >= (_maxTitleChars * 0.5).floor()) {
      return clipped.substring(0, lastSpace).trimRight();
    }
    return clipped.trimRight();
  }

  /// Resiliently parses up to 3 follow-up questions from JSON (`{"questions":
  /// [...]}`, top-level JSON array) or numbered/bulleted plain-text fallback.
  @visibleForTesting
  static List<String> parseFollowUpsResponse(String raw) {
    var text = OpenAiLlmClient.stripReasoningBlocks(raw).trim();
    if (text.isEmpty) return const <String>[];

    text = _unwrapCodeFence(text).trim();
    if (text.isEmpty) return const <String>[];

    final jsonCandidates = _tryParseFollowUpJson(text);
    if (jsonCandidates != null) {
      final cleaned = _dedupeAndCapQuestions(jsonCandidates);
      if (cleaned.isNotEmpty) {
        return cleaned;
      }
    }

    // Fallback: parse numbered or bulleted lines for smaller local models that
    // ignore JSON formatting instructions.
    final rawLines = text
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();

    final markedLines = rawLines
        .where((line) => _numberedOrBulletedLineRegex.hasMatch(line))
        .map((line) => line.replaceFirst(_leadingListMarkerRegex, '').trim())
        .toList();

    if (markedLines.isNotEmpty) {
      return _dedupeAndCapQuestions(markedLines);
    }

    final fallbackLines = rawLines.where((line) {
      if (line == '{' || line == '}' || line == '[' || line == ']') {
        return false;
      }
      if (line.endsWith(':') && !line.contains('?')) {
        return false;
      }
      return true;
    });

    return _dedupeAndCapQuestions(fallbackLines);
  }

  /// Resiliently parses a selective memory decision JSON object.
  @visibleForTesting
  static ({bool shouldUpdate, String? memory, String? reason})?
      parseMemoryUpdateResponse(String raw) {
    var text = OpenAiLlmClient.stripReasoningBlocks(raw).trim();
    if (text.isEmpty) return null;

    text = _unwrapCodeFence(text).trim();
    if (text.isEmpty) return null;

    final decoded = _tryDecodeJsonObject(text);
    if (decoded == null) return null;

    final rawShouldUpdate = decoded['should_update'];
    if (rawShouldUpdate is! bool) return null;

    final rawReason = decoded['reason'];
    final reason = rawReason is String && rawReason.trim().isNotEmpty
        ? rawReason.trim()
        : null;

    if (!rawShouldUpdate) {
      return (shouldUpdate: false, memory: null, reason: reason);
    }

    final rawMemory = decoded['memory'];
    String? memoryText;
    if (rawMemory is String) {
      memoryText = rawMemory;
    } else if (rawMemory is List) {
      final bullets = rawMemory
          .whereType<String>()
          .map((item) => item.trim())
          .where((item) => item.isNotEmpty)
          .map((item) => item.startsWith('-') ? item : '- $item')
          .toList();
      if (bullets.isNotEmpty) {
        memoryText = bullets.join('\n');
      }
    }

    if (memoryText == null) return null;
    return (shouldUpdate: true, memory: memoryText, reason: reason);
  }

  String _buildFollowUpTranscript(List<ChatMessage> recentMessages) {
    final relevant = recentMessages.where((message) {
      if (message.role != MessageRole.user &&
          message.role != MessageRole.assistant) {
        return false;
      }
      if (message.status == MessageStatus.error &&
          message.content.trim().isEmpty) {
        return false;
      }
      return message.content.trim().isNotEmpty;
    }).toList();

    if (relevant.isEmpty) return '';

    final startIndex = relevant.length > _maxFollowUpContextMessages
        ? relevant.length - _maxFollowUpContextMessages
        : 0;
    final window = relevant.sublist(startIndex);

    final buffer = StringBuffer();
    for (var i = 0; i < window.length; i++) {
      final msg = window[i];
      final speaker = msg.role == MessageRole.user ? 'User' : 'Assistant';
      final content = _truncate(msg.content.trim(), _maxFollowUpMessageChars);
      if (i > 0) {
        buffer.write('\n\n');
      }
      buffer.write('$speaker: $content');
    }
    return buffer.toString();
  }

  static List<String>? _tryParseFollowUpJson(String text) {
    Object? decoded = _tryJsonDecode(text);
    decoded ??= _tryExtractJsonStructure(text);
    if (decoded == null) return null;

    if (decoded is List) {
      return decoded
          .whereType<String>()
          .toList(growable: false);
    }

    if (decoded is Map) {
      for (final key in const <String>[
        'questions',
        'follow_ups',
        'followUps',
        'suggestions',
      ]) {
        final value = decoded[key];
        if (value is List) {
          return value.whereType<String>().toList(growable: false);
        }
      }
    }

    return null;
  }

  static Map<String, dynamic>? _tryDecodeJsonObject(String text) {
    final direct = _tryJsonDecode(text);
    if (direct is Map) {
      return Map<String, dynamic>.from(direct);
    }

    final firstBrace = text.indexOf('{');
    final lastBrace = text.lastIndexOf('}');
    if (firstBrace != -1 && lastBrace > firstBrace) {
      final slice = text.substring(firstBrace, lastBrace + 1);
      final extracted = _tryJsonDecode(slice);
      if (extracted is Map) {
        return Map<String, dynamic>.from(extracted);
      }
    }
    return null;
  }

  static Object? _tryExtractJsonStructure(String text) {
    final firstBrace = text.indexOf('{');
    final lastBrace = text.lastIndexOf('}');
    if (firstBrace != -1 && lastBrace > firstBrace) {
      final decoded = _tryJsonDecode(text.substring(firstBrace, lastBrace + 1));
      if (decoded != null) return decoded;
    }

    final firstBracket = text.indexOf('[');
    final lastBracket = text.lastIndexOf(']');
    if (firstBracket != -1 && lastBracket > firstBracket) {
      final decoded =
          _tryJsonDecode(text.substring(firstBracket, lastBracket + 1));
      if (decoded != null) return decoded;
    }

    return null;
  }

  static Object? _tryJsonDecode(String source) {
    try {
      return jsonDecode(source);
    } catch (_) {
      return null;
    }
  }

  static List<String> _dedupeAndCapQuestions(Iterable<String> rawItems) {
    final seen = <String>{};
    final result = <String>[];

    for (final raw in rawItems) {
      var item = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
      item = item.replaceFirst(_leadingListMarkerRegex, '').trim();
      item = _stripSurroundingQuotes(item);
      item = item.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (item.length < 3) continue;

      final key = item.toLowerCase();
      if (seen.add(key)) {
        result.add(item);
        if (result.length >= _maxFollowUpCount) {
          break;
        }
      }
    }

    return List<String>.unmodifiable(result);
  }

  static String _unwrapCodeFence(String text) {
    final match = _codeFenceRegex.firstMatch(text);
    if (match != null) {
      final inner = match.group(1);
      if (inner != null && inner.trim().isNotEmpty) {
        return inner.trim();
      }
    }
    return text;
  }

  static String _stripSurroundingQuotes(String input) {
    var value = input.trim();
    const quotePairs = <(String, String)>[
      ('"', '"'),
      ("'", "'"),
      ('`', '`'),
      ('“', '”'),
      ('‘', '’'),
    ];
    var changed = true;
    while (changed && value.length >= 2) {
      changed = false;
      for (final (open, close) in quotePairs) {
        if (value.startsWith(open) && value.endsWith(close)) {
          value = value.substring(open.length, value.length - close.length).trim();
          changed = true;
          break;
        }
      }
    }
    return value;
  }

  static String _truncate(String text, int maxChars) {
    if (text.length <= maxChars) return text;
    return '${text.substring(0, maxChars - 1).trimRight()}…';
  }

  static String _normalizeMultiline(String text) {
    return text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();
  }
}
