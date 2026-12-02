// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../app/theme.dart';
import '../../../core/models/models.dart';
import 'attachment_preview.dart';

/// Minimal rounded chat composer with attachment picker, web search toggle,
/// multiline input, and monochrome Send / Stop button.
class ChatComposer extends ConsumerStatefulWidget {
  const ChatComposer({
    super.key,
    required this.pendingAttachments,
    required this.isProcessingAttachment,
    required this.isStreaming,
    required this.toolsEnabled,
    required this.onSend,
    required this.onStop,
    required this.onToggleTools,
    required this.onAttachImage,
    required this.onAttachVideo,
    required this.onAttachPdf,
    required this.onRemoveAttachment,
    required this.onToggleRawVideo,
  });

  final List<ChatAttachment> pendingAttachments;
  final bool isProcessingAttachment;
  final bool isStreaming;
  final bool toolsEnabled;
  final ValueChanged<String> onSend;
  final VoidCallback onStop;
  final VoidCallback onToggleTools;
  final Future<void> Function(String path, {String? fileName}) onAttachImage;
  final Future<void> Function(String path, {String? fileName}) onAttachVideo;
  final Future<void> Function(String path, {String? fileName}) onAttachPdf;
  final ValueChanged<String> onRemoveAttachment;
  final ValueChanged<String> onToggleRawVideo;

  @override
  ConsumerState<ChatComposer> createState() => _ChatComposerState();
}

class _ChatComposerState extends ConsumerState<ChatComposer> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_handleTextChange);
  }

  @override
  void dispose() {
    _controller.removeListener(_handleTextChange);
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _handleTextChange() {
    final nextHasText = _controller.text.trim().isNotEmpty;
    if (nextHasText != _hasText) {
      setState(() => _hasText = nextHasText);
    }
  }

  void _submit() {
    if (widget.isStreaming) return;
    final text = _controller.text.trim();
    if (text.isEmpty && widget.pendingAttachments.isEmpty) return;
    _controller.clear();
    widget.onSend(text);
  }

  Future<void> _openAttachmentSheet() async {
    final picker = ref.read(mediaPickerProvider);
    final choice = await showModalBottomSheet<_AttachmentChoice>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final colors = sheetContext.chinwag;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 8),
                  child: Text(
                    'Attach',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: colors.inkSecondary,
                    ),
                  ),
                ),
                _AttachSheetOption(
                  icon: Icons.photo_library_outlined,
                  label: 'Photo Library',
                  onTap: () => Navigator.of(
                    sheetContext,
                  ).pop(_AttachmentChoice.photoLibrary),
                ),
                _AttachSheetOption(
                  icon: Icons.photo_camera_outlined,
                  label: 'Camera',
                  onTap: () =>
                      Navigator.of(sheetContext).pop(_AttachmentChoice.camera),
                ),
                _AttachSheetOption(
                  icon: Icons.videocam_outlined,
                  label: 'Video',
                  onTap: () =>
                      Navigator.of(sheetContext).pop(_AttachmentChoice.video),
                ),
                _AttachSheetOption(
                  icon: Icons.description_outlined,
                  label: 'PDF Document',
                  onTap: () =>
                      Navigator.of(sheetContext).pop(_AttachmentChoice.pdf),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (choice == null || !mounted) return;

    switch (choice) {
      case _AttachmentChoice.photoLibrary:
        final picked = await picker.pickImageFromGallery();
        if (picked != null) {
          await widget.onAttachImage(picked.path, fileName: picked.name);
        }
      case _AttachmentChoice.camera:
        final picked = await picker.pickImageFromCamera();
        if (picked != null) {
          await widget.onAttachImage(picked.path, fileName: picked.name);
        }
      case _AttachmentChoice.video:
        final picked = await picker.pickVideo();
        if (picked != null) {
          await widget.onAttachVideo(picked.path, fileName: picked.name);
        }
      case _AttachmentChoice.pdf:
        final picked = await picker.pickPdf();
        if (picked != null) {
          await widget.onAttachPdf(picked.path, fileName: picked.name);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chinwag;
    final canSend =
        !widget.isProcessingAttachment &&
        (_hasText || widget.pendingAttachments.isNotEmpty);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (widget.isProcessingAttachment)
              Padding(
                padding: const EdgeInsets.only(bottom: 8, left: 4, right: 4),
                child: Row(
                  children: <Widget>[
                    SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.5,
                        color: colors.inkMuted,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Processing attachment…',
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.inkSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            if (widget.pendingAttachments.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 10, left: 4, top: 4),
                child: AttachmentPreviewStrip(
                  attachments: widget.pendingAttachments,
                  compact: true,
                  onRemove: widget.onRemoveAttachment,
                  onToggleRawVideo: widget.onToggleRawVideo,
                ),
              ),
            Container(
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: colors.hairline, width: 0.9),
              ),
              padding: const EdgeInsets.fromLTRB(6, 5, 6, 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  IconButton(
                    key: const Key('attach_button'),
                    icon: Icon(
                      Icons.add_rounded,
                      size: 21,
                      color: colors.inkSecondary,
                    ),
                    tooltip: 'Attach media or PDF',
                    visualDensity: VisualDensity.compact,
                    onPressed: widget.isStreaming ? null : _openAttachmentSheet,
                  ),
                  IconButton(
                    key: const Key('web_search_toggle'),
                    icon: Icon(
                      Icons.public_rounded,
                      size: 19,
                      color: widget.toolsEnabled ? colors.ink : colors.inkMuted,
                    ),
                    style: widget.toolsEnabled
                        ? IconButton.styleFrom(
                            backgroundColor: colors.surfaceSubtle,
                          )
                        : null,
                    tooltip: widget.toolsEnabled
                        ? 'Web search on'
                        : 'Web search off',
                    visualDensity: VisualDensity.compact,
                    onPressed: widget.onToggleTools,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: TextField(
                      key: const Key('chat_input_field'),
                      controller: _controller,
                      focusNode: _focusNode,
                      minLines: 1,
                      maxLines: 6,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.newline,
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.4,
                        color: colors.ink,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Message Chinwag',
                        hintStyle: TextStyle(
                          fontSize: 15,
                          color: colors.inkMuted,
                        ),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: widget.isStreaming
                        ? _CircularActionButton(
                            key: const Key('send_or_stop_button'),
                            tooltip: 'Stop',
                            backgroundColor: colors.ink,
                            foregroundColor: colors.accentInk,
                            icon: Icons.stop_rounded,
                            onPressed: widget.onStop,
                          )
                        : _CircularActionButton(
                            key: const Key('send_or_stop_button'),
                            tooltip: 'Send',
                            backgroundColor: canSend
                                ? colors.accent
                                : colors.surfaceSubtle,
                            foregroundColor: canSend
                                ? colors.accentInk
                                : colors.inkMuted,
                            icon: Icons.arrow_upward_rounded,
                            onPressed: canSend ? _submit : null,
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _AttachmentChoice { photoLibrary, camera, video, pdf }

class _AttachSheetOption extends StatelessWidget {
  const _AttachSheetOption({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.chinwag;
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      leading: Icon(icon, size: 20, color: colors.ink),
      title: Text(label, style: TextStyle(fontSize: 14.5, color: colors.ink)),
      onTap: onTap,
    );
  }
}

class _CircularActionButton extends StatelessWidget {
  const _CircularActionButton({
    super.key,
    required this.tooltip,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final Color backgroundColor;
  final Color foregroundColor;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: backgroundColor,
        shape: const CircleBorder(),
        child: InkWell(
          onTap: onPressed,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 34,
            height: 34,
            child: Icon(icon, size: 18, color: foregroundColor),
          ),
        ),
      ),
    );
  }
}
