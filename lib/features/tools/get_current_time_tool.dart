import '../../core/interfaces/interfaces.dart';
import '../../core/models/models.dart';

/// Client-side `get_current_time` tool returning local ISO-8601 date/time,
/// day of week, and timezone offset.
class GetCurrentTimeTool implements AgentTool {
  GetCurrentTimeTool({
    DateTime Function()? nowProvider,
  }) : _nowProvider = nowProvider ?? DateTime.now;

  static const String toolName = 'get_current_time';

  static const ToolDefinition toolDefinition = ToolDefinition(
    name: toolName,
    description:
        'Get the current local date, time, day of the week, and timezone offset.',
    parametersSchema: <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{},
    },
  );

  static const List<String> _weekdays = <String>[
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  final DateTime Function() _nowProvider;

  @override
  ToolDefinition get definition => toolDefinition;

  @override
  Future<ToolExecutionResult> execute(
    String toolCallId,
    Map<String, dynamic> arguments, {
    required AppSettings settings,
  }) async {
    final now = _nowProvider();
    final offset = formatTimezoneOffset(now.timeZoneOffset);
    final localIso = formatIso8601WithOffset(now);
    final utcIso = now.toUtc().toIso8601String();
    final dayOfWeek = _weekdays[now.weekday - 1];
    final tzName = now.timeZoneName;

    final outputText = StringBuffer()
      ..writeln('Local ISO-8601: $localIso')
      ..writeln('Day of week: $dayOfWeek')
      ..writeln('Timezone: $tzName ($offset)')
      ..write('UTC ISO-8601: $utcIso');

    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    final datePart =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

    return ToolExecutionResult(
      toolCallId: toolCallId,
      toolName: toolName,
      outputText: outputText.toString(),
      displaySummary: '$dayOfWeek, $datePart $hh:$mm ($offset)',
    );
  }

  /// Formats a [Duration] timezone offset as `+HH:MM` or `-HH:MM`.
  static String formatTimezoneOffset(Duration offset) {
    final sign = offset.isNegative ? '-' : '+';
    final totalMinutes = offset.inMinutes.abs();
    final hours = (totalMinutes ~/ 60).toString().padLeft(2, '0');
    final minutes = (totalMinutes % 60).toString().padLeft(2, '0');
    return '$sign$hours:$minutes';
  }

  /// Formats a [DateTime] as an ISO-8601 string including its timezone offset.
  static String formatIso8601WithOffset(DateTime dt) {
    final yyyy = dt.year.toString().padLeft(4, '0');
    final mo = dt.month.toString().padLeft(2, '0');
    final dd = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mi = dt.minute.toString().padLeft(2, '0');
    final ss = dt.second.toString().padLeft(2, '0');
    final offset = dt.isUtc ? 'Z' : formatTimezoneOffset(dt.timeZoneOffset);
    return '$yyyy-$mo-${dd}T$hh:$mi:$ss$offset';
  }
}
