// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../../app/theme.dart';

/// Collapsible calm reasoning block showing live or completed thinking time.
class ThinkingBlock extends StatefulWidget {
  const ThinkingBlock({
    super.key,
    required this.text,
    required this.durationMs,
    this.isThinking = false,
    this.initiallyExpanded = false,
  });

  final String text;
  final int durationMs;
  final bool isThinking;
  final bool initiallyExpanded;

  @override
  State<ThinkingBlock> createState() => _ThinkingBlockState();
}

class _ThinkingBlockState extends State<ThinkingBlock> {
  late bool _expanded;

  @override
  void initState() {
    super.initState();
    _expanded = widget.initiallyExpanded;
  }

  String _formatLabel() {
    final secondsText = (widget.durationMs / 1000.0).toStringAsFixed(1);
    if (widget.isThinking) {
      if (widget.durationMs > 0) {
        return 'Thinking… ${secondsText}s';
      }
      return 'Thinking…';
    }
    if (widget.durationMs > 0) {
      return 'Thought for ${secondsText}s';
    }
    return 'Thought';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chinwag;
    final hasContent = widget.text.trim().isNotEmpty;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          InkWell(
            onTap: hasContent
                ? () => setState(() => _expanded = !_expanded)
                : null,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (widget.isThinking) ...<Widget>[
                    SizedBox(
                      width: 11,
                      height: 11,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.5,
                        color: colors.inkMuted,
                      ),
                    ),
                    const SizedBox(width: 7),
                  ] else ...<Widget>[
                    Icon(
                      Icons.auto_awesome_outlined,
                      size: 13.5,
                      color: colors.inkMuted,
                    ),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    _formatLabel(),
                    style: ChinwagTheme.tabularStyle(
                      TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: colors.inkSecondary,
                      ),
                    ),
                  ),
                  if (hasContent) ...<Widget>[
                    const SizedBox(width: 4),
                    Icon(
                      _expanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 16,
                      color: colors.inkMuted,
                    ),
                  ],
                ],
              ),
            ),
          ),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 180),
            crossFadeState: _expanded && hasContent
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            firstChild: const SizedBox.shrink(),
            secondChild: Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              decoration: BoxDecoration(
                color: colors.surfaceSubtle,
                borderRadius: BorderRadius.circular(8),
                border: Border(
                  left: BorderSide(color: colors.hairline, width: 2),
                ),
              ),
              child: SelectableText(
                widget.text.trim(),
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12.5,
                  height: 1.5,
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
