import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/theme.dart';
import '../../../core/models/models.dart';

/// Compact monochrome pill/card displaying a running or completed tool call.
class ToolCallCard extends StatefulWidget {
  const ToolCallCard({
    super.key,
    required this.status,
    this.onOpenUrl,
  });

  final ToolCallStatus status;
  final Future<void> Function(String url)? onOpenUrl;

  @override
  State<ToolCallCard> createState() => _ToolCallCardState();
}

class _ToolCallCardState extends State<ToolCallCard> {
  bool _expanded = false;

  IconData _iconForTool(String name) {
    return switch (name) {
      'web_search' => Icons.search_rounded,
      'fetch_webpage' => Icons.language_rounded,
      'get_current_time' => Icons.schedule_rounded,
      _ => Icons.build_outlined,
    };
  }

  String _labelText() {
    final summary = widget.status.summary?.trim();
    if (summary != null && summary.isNotEmpty) {
      return summary;
    }

    Map<String, dynamic>? args;
    try {
      final decoded = jsonDecode(widget.status.argumentsJson);
      if (decoded is Map<String, dynamic>) {
        args = decoded;
      }
    } catch (_) {
      args = null;
    }

    if (widget.status.name == 'web_search') {
      final query = (args?['query'] as String?)?.trim();
      if (query != null && query.isNotEmpty) {
        return widget.status.isRunning
            ? 'Searching: $query'
            : 'Searched: $query';
      }
      return widget.status.isRunning ? 'Searching web…' : 'Searched web';
    }

    if (widget.status.name == 'fetch_webpage') {
      final rawUrl = (args?['url'] as String?)?.trim();
      if (rawUrl != null && rawUrl.isNotEmpty) {
        final host = Uri.tryParse(rawUrl)?.host;
        final target = (host != null && host.isNotEmpty) ? host : rawUrl;
        return widget.status.isRunning
            ? 'Reading: $target'
            : 'Read: $target';
      }
      return widget.status.isRunning ? 'Reading webpage…' : 'Read webpage';
    }

    if (widget.status.name == 'get_current_time') {
      return widget.status.isRunning ? 'Checking time…' : 'Checked time';
    }

    return widget.status.isRunning
        ? 'Running ${widget.status.name}…'
        : 'Ran ${widget.status.name}';
  }

  Future<void> _openUrl(String url) async {
    if (widget.onOpenUrl != null) {
      await widget.onOpenUrl!(url);
      return;
    }
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chinwag;
    final status = widget.status;
    final hasDetails = status.sources.isNotEmpty ||
        (status.outputText != null && status.outputText!.trim().isNotEmpty);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: status.isError ? colors.danger : colors.hairline,
          width: 0.75,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          InkWell(
            onTap: hasDetails
                ? () => setState(() => _expanded = !_expanded)
                : null,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              child: Row(
                children: <Widget>[
                  Icon(
                    _iconForTool(status.name),
                    size: 14,
                    color: status.isError ? colors.danger : colors.inkSecondary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _labelText(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: status.isError ? colors.danger : colors.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (status.isRunning)
                    SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.5,
                        color: colors.inkMuted,
                      ),
                    )
                  else if (hasDetails)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (status.sources.isNotEmpty)
                          Text(
                            '${status.sources.length}',
                            style: ChinwagTheme.tabularStyle(
                              TextStyle(
                                fontSize: 11.5,
                                color: colors.inkMuted,
                              ),
                            ),
                          ),
                        const SizedBox(width: 2),
                        Icon(
                          _expanded
                              ? Icons.keyboard_arrow_up_rounded
                              : Icons.keyboard_arrow_down_rounded,
                          size: 16,
                          color: colors.inkMuted,
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 160),
            crossFadeState: _expanded && hasDetails
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            firstChild: const SizedBox.shrink(),
            secondChild: Container(
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: colors.hairline, width: 0.75),
                ),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              child: status.sources.isNotEmpty
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: status.sources.map((source) {
                        final host = Uri.tryParse(source.url)?.host;
                        return InkWell(
                          onTap: () => _openUrl(source.url),
                          borderRadius: BorderRadius.circular(6),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Icon(
                                    Icons.north_east_rounded,
                                    size: 13,
                                    color: colors.inkMuted,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        source.title.isNotEmpty
                                            ? source.title
                                            : source.url,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w500,
                                          color: colors.ink,
                                        ),
                                      ),
                                      Text(
                                        (host != null && host.isNotEmpty)
                                            ? host
                                            : source.url,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: colors.inkMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    )
                  : SelectableText(
                      (status.outputText ?? '').trim(),
                      maxLines: 6,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11.5,
                        height: 1.45,
                        color: colors.inkSecondary,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
