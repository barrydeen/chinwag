import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/theme.dart';
import '../../../core/models/models.dart';
import 'attachment_preview.dart';
import 'markdown_view.dart';
import 'thinking_block.dart';
import 'tool_call_card.dart';

/// Formats tokens-per-second cleanly with `~` prefix when estimated.
String formatTokensPerSecond(double? tokensPerSecond, {required bool estimated}) {
  if (tokensPerSecond == null || tokensPerSecond <= 0) return '';
  final prefix = estimated ? '~' : '';
  return '$prefix${tokensPerSecond.toStringAsFixed(1)} tok/s';
}

/// Editorial minimal message renderer for user and assistant messages.
class MessageBubble extends StatefulWidget {
  const MessageBubble({
    super.key,
    required this.role,
    required this.content,
    this.thinkingContent,
    this.thinkingDurationMs,
    this.isThinking = false,
    this.toolCalls = const <ToolCallStatus>[],
    this.attachments = const <ChatAttachment>[],
    this.modelLabel,
    this.tokensPerSecond,
    this.tokensEstimated = false,
    this.isStreaming = false,
    this.showFooter = true,
    this.compactSpacing = false,
    this.status = MessageStatus.complete,
    this.errorMessage,
    this.onRegenerate,
    this.onOpenUrl,
  });

  final MessageRole role;
  final String content;
  final String? thinkingContent;
  final int? thinkingDurationMs;
  final bool isThinking;
  final List<ToolCallStatus> toolCalls;
  final List<ChatAttachment> attachments;
  final String? modelLabel;
  final double? tokensPerSecond;
  final bool tokensEstimated;
  final bool isStreaming;
  final bool showFooter;
  final bool compactSpacing;
  final MessageStatus status;
  final String? errorMessage;
  final VoidCallback? onRegenerate;
  final Future<void> Function(String url)? onOpenUrl;

  @override
  State<MessageBubble> createState() => _MessageBubbleState();
}

class _MessageBubbleState extends State<MessageBubble> {
  bool _copied = false;
  Timer? _copiedTimer;

  @override
  void dispose() {
    _copiedTimer?.cancel();
    super.dispose();
  }

  Future<void> _copyMessage() async {
    if (widget.content.trim().isEmpty) return;
    await Clipboard.setData(ClipboardData(text: widget.content));
    if (!mounted) return;
    setState(() => _copied = true);
    _copiedTimer?.cancel();
    _copiedTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) {
        setState(() => _copied = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.role == MessageRole.user) {
      return _buildUserBubble(context);
    }
    return _buildAssistantEditorial(context);
  }

  Widget _buildUserBubble(BuildContext context) {
    final colors = context.chinwag;
    final maxWidth = MediaQuery.sizeOf(context).width * 0.82;

    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Align(
        alignment: Alignment.centerRight,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              if (widget.attachments.isNotEmpty) ...<Widget>[
                AttachmentPreviewStrip(attachments: widget.attachments),
                if (widget.content.trim().isNotEmpty)
                  const SizedBox(height: 8),
              ],
              if (widget.content.trim().isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: colors.hairline, width: 0.75),
                  ),
                  child: SelectableText(
                    widget.content,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.48,
                      color: colors.ink,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAssistantEditorial(BuildContext context) {
    final colors = context.chinwag;
    final showThinking = widget.isThinking ||
        (widget.thinkingContent != null &&
            widget.thinkingContent!.trim().isNotEmpty);
    final speedLabel = formatTokensPerSecond(
      widget.tokensPerSecond,
      estimated: widget.tokensEstimated,
    );
    final hasFooterInfo = widget.showFooter &&
        ((widget.modelLabel != null && widget.modelLabel!.isNotEmpty) ||
            speedLabel.isNotEmpty ||
            (!widget.isStreaming && widget.content.trim().isNotEmpty) ||
            (!widget.isStreaming && widget.onRegenerate != null));
    final bottomPadding = widget.compactSpacing
        ? (widget.content.isNotEmpty ? 10.0 : 4.0)
        : 24.0;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (showThinking)
            ThinkingBlock(
              text: widget.thinkingContent ?? '',
              durationMs: widget.thinkingDurationMs ?? 0,
              isThinking: widget.isThinking,
            ),
          if (widget.toolCalls.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(
                bottom: widget.content.isNotEmpty ? 6 : 0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: widget.toolCalls
                    .map(
                      (tool) => ToolCallCard(
                        status: tool,
                        onOpenUrl: widget.onOpenUrl,
                      ),
                    )
                    .toList(),
              ),
            ),
          if (widget.content.isNotEmpty)
            MarkdownView(
              data: widget.content,
              onTapUrl: widget.onOpenUrl,
            )
          else if (widget.isStreaming &&
              !showThinking &&
              widget.toolCalls.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.5,
                      color: colors.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
          if (widget.status == MessageStatus.error &&
              widget.errorMessage != null &&
              widget.errorMessage!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                widget.errorMessage!,
                style: TextStyle(fontSize: 13, color: colors.danger),
              ),
            ),
          if (widget.status == MessageStatus.cancelled)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Stopped',
                style: TextStyle(fontSize: 11.5, color: colors.inkMuted),
              ),
            ),
          if (hasFooterInfo) ...<Widget>[
            const SizedBox(height: 6),
            Row(
              children: <Widget>[
                if (widget.modelLabel != null &&
                    widget.modelLabel!.isNotEmpty) ...<Widget>[
                  Flexible(
                    child: Text(
                      widget.modelLabel!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.inkMuted,
                      ),
                    ),
                  ),
                ],
                if (widget.modelLabel != null &&
                    widget.modelLabel!.isNotEmpty &&
                    speedLabel.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                      '·',
                      style: TextStyle(fontSize: 11.5, color: colors.inkMuted),
                    ),
                  ),
                if (speedLabel.isNotEmpty)
                  Text(
                    speedLabel,
                    style: ChinwagTheme.tabularStyle(
                      TextStyle(
                        fontSize: 11.5,
                        color: colors.inkSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                const Spacer(),
                if (!widget.isStreaming && widget.content.trim().isNotEmpty)
                  IconButton(
                    icon: Icon(
                      _copied ? Icons.check_rounded : Icons.copy_rounded,
                      size: 15,
                      color: _copied ? colors.ink : colors.inkMuted,
                    ),
                    tooltip: _copied ? 'Copied' : 'Copy message',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 30,
                      minHeight: 30,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: _copyMessage,
                  ),
                if (!widget.isStreaming && widget.onRegenerate != null)
                  IconButton(
                    icon: Icon(
                      Icons.refresh_rounded,
                      size: 15,
                      color: colors.inkMuted,
                    ),
                    tooltip: 'Regenerate',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 30,
                      minHeight: 30,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: widget.onRegenerate,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
