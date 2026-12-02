import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/interfaces/interfaces.dart';
import '../../core/models/models.dart';
import 'fetch_webpage_tool.dart';
import 'get_current_time_tool.dart';
import 'web_search_tool.dart';

/// Default [ToolRegistry] exposing Chinwag's built-in client-side tools
/// (`web_search`, `fetch_webpage`, `get_current_time`).
class DefaultToolRegistry implements ToolRegistry {
  DefaultToolRegistry({
    List<AgentTool>? tools,
    http.Client? httpClient,
    DateTime Function()? nowProvider,
  }) {
    final resolvedTools = tools ??
        <AgentTool>[
          WebSearchTool(httpClient: httpClient),
          FetchWebpageTool(httpClient: httpClient),
          GetCurrentTimeTool(nowProvider: nowProvider),
        ];

    for (final tool in resolvedTools) {
      _toolsByName[tool.definition.name] = tool;
    }
  }

  final Map<String, AgentTool> _toolsByName = <String, AgentTool>{};

  @override
  List<ToolDefinition> get definitions => List<ToolDefinition>.unmodifiable(
        _toolsByName.values.map((tool) => tool.definition),
      );

  @override
  AgentTool? findTool(String name) => _toolsByName[name];

  @override
  Future<ToolExecutionResult> executeToolCall(
    ToolCallRecord call, {
    required AppSettings settings,
  }) async {
    final tool = findTool(call.name);
    if (tool == null) {
      return ToolExecutionResult(
        toolCallId: call.id,
        toolName: call.name,
        outputText: 'Error: unknown tool "${call.name}".',
        displaySummary: 'Unknown tool "${call.name}"',
        isError: true,
      );
    }

    final parsedArgs = _parseArguments(call.argumentsJson);
    if (parsedArgs.error != null) {
      return ToolExecutionResult(
        toolCallId: call.id,
        toolName: call.name,
        outputText:
            'Error: invalid JSON arguments for "${call.name}": ${parsedArgs.error}',
        displaySummary: 'Invalid tool arguments',
        isError: true,
      );
    }

    try {
      return await tool.execute(
        call.id,
        parsedArgs.arguments,
        settings: settings,
      );
    } catch (e) {
      return ToolExecutionResult(
        toolCallId: call.id,
        toolName: call.name,
        outputText: 'Error executing tool "${call.name}": $e',
        displaySummary: 'Tool execution failed',
        isError: true,
      );
    }
  }

  static ({Map<String, dynamic> arguments, String? error}) _parseArguments(
    String rawJson,
  ) {
    final trimmed = rawJson.trim();
    if (trimmed.isEmpty) {
      return (arguments: <String, dynamic>{}, error: null);
    }

    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) {
        return (arguments: decoded, error: null);
      }
      if (decoded is Map) {
        return (
          arguments: decoded.map(
            (key, value) => MapEntry<String, dynamic>(key.toString(), value),
          ),
          error: null,
        );
      }
      return (
        arguments: <String, dynamic>{},
        error: 'Expected a JSON object.',
      );
    } on FormatException catch (e) {
      return (
        arguments: <String, dynamic>{},
        error: e.message,
      );
    }
  }
}
