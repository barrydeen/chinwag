import '../models/models.dart';

/// Contract for a single client-side callable tool exposed to the LLM.
abstract interface class AgentTool {
  ToolDefinition get definition;

  Future<ToolExecutionResult> execute(
    String toolCallId,
    Map<String, dynamic> arguments, {
    required AppSettings settings,
  });
}

/// Registry and dispatcher for client-side tools.
abstract interface class ToolRegistry {
  List<ToolDefinition> get definitions;

  AgentTool? findTool(String name);

  Future<ToolExecutionResult> executeToolCall(
    ToolCallRecord call, {
    required AppSettings settings,
  });
}

/// Contract for keyless web search (DuckDuckGo HTML/Lite + optional SearXNG).
abstract interface class WebSearchService {
  Future<List<ToolSource>> search(
    String query, {
    int maxResults = 5,
    String? searxngBaseUrl,
  });
}
