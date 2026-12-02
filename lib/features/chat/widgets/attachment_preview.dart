import 'dart:io';

import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../core/models/models.dart';

/// Formats milliseconds as `m:ss` (e.g., `0:14`).
String formatDurationMs(int? durationMs) {
  if (durationMs == null || durationMs <= 0) return '0:00';
  final totalSeconds = (durationMs / 1000).round();
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

/// Formats byte counts compactly (e.g., `1.4 MB`).
String formatFileSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

/// Horizontal strip of attachment thumbnails and document chips.
class AttachmentPreviewStrip extends StatelessWidget {
  const AttachmentPreviewStrip({
    super.key,
    required this.attachments,
    this.onRemove,
    this.onToggleRawVideo,
    this.compact = false,
  });

  final List<ChatAttachment> attachments;
  final void Function(String attachmentId)? onRemove;
  final void Function(String attachmentId)? onToggleRawVideo;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (attachments.isEmpty) return const SizedBox.shrink();

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: attachments.map((attachment) {
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: AttachmentThumbnailTile(
              attachment: attachment,
              compact: compact,
              onTap: () => showAttachmentPreviewModal(context, attachment),
              onRemove:
                  onRemove != null ? () => onRemove!(attachment.id) : null,
              onToggleRawVideo: onToggleRawVideo != null &&
                      attachment.type == AttachmentType.video
                  ? () => onToggleRawVideo!(attachment.id)
                  : null,
            ),
          );
        }).toList(),
      ),
    );
  }
}

/// A single image thumbnail, video thumbnail with duration badge, or PDF chip.
class AttachmentThumbnailTile extends StatelessWidget {
  const AttachmentThumbnailTile({
    super.key,
    required this.attachment,
    this.compact = false,
    this.onTap,
    this.onRemove,
    this.onToggleRawVideo,
  });

  final ChatAttachment attachment;
  final bool compact;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;
  final VoidCallback? onToggleRawVideo;

  @override
  Widget build(BuildContext context) {
    final colors = context.chinwag;
    final tileHeight = compact ? 58.0 : 72.0;

    Widget content;
    switch (attachment.type) {
      case AttachmentType.image:
        content = _buildImageBox(colors, tileHeight);
      case AttachmentType.video:
        content = _buildVideoBox(colors, tileHeight);
      case AttachmentType.pdf:
        content = _buildPdfChip(colors, tileHeight);
    }

    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        GestureDetector(
          onTap: onTap,
          child: content,
        ),
        if (onRemove != null)
          Positioned(
            top: -5,
            right: -5,
            child: GestureDetector(
              onTap: onRemove,
              child: Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  color: colors.ink,
                  shape: BoxShape.circle,
                  border: Border.all(color: colors.surface, width: 1.5),
                ),
                child: Icon(
                  Icons.close_rounded,
                  size: 12,
                  color: colors.accentInk,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildImageBox(ChinwagColors colors, double size) {
    final path = attachment.thumbnailPath ?? attachment.filePath;
    final file = File(path);
    final exists = path.isNotEmpty && file.existsSync();

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: colors.surfaceSubtle,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.hairline, width: 0.75),
      ),
      clipBehavior: Clip.antiAlias,
      child: exists
          ? Image.file(
              file,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _mediaPlaceholder(
                colors,
                Icons.image_outlined,
              ),
            )
          : _mediaPlaceholder(colors, Icons.image_outlined),
    );
  }

  Widget _buildVideoBox(ChinwagColors colors, double size) {
    final thumbPath = attachment.thumbnailPath;
    final file = thumbPath != null ? File(thumbPath) : null;
    final exists =
        thumbPath != null && thumbPath.isNotEmpty && file!.existsSync();

    return Container(
      width: size + 16,
      height: size,
      decoration: BoxDecoration(
        color: colors.surfaceSubtle,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.hairline, width: 0.75),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (exists)
            Image.file(
              file,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _mediaPlaceholder(
                colors,
                Icons.videocam_outlined,
              ),
            )
          else
            _mediaPlaceholder(colors, Icons.videocam_outlined),
          Center(
            child: Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.65),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.play_arrow_rounded,
                size: 15,
                color: Colors.white,
              ),
            ),
          ),
          Positioned(
            left: 4,
            bottom: 4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                formatDurationMs(attachment.durationMs),
                style: ChinwagTheme.tabularStyle(
                  const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
          if (onToggleRawVideo != null)
            Positioned(
              right: 4,
              bottom: 4,
              child: GestureDetector(
                onTap: onToggleRawVideo,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    attachment.sendRawVideo ? 'RAW' : 'FRAMES',
                    style: const TextStyle(
                      fontSize: 8.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPdfChip(ChinwagColors colors, double height) {
    final pageLabel = attachment.pageCount != null
        ? '${attachment.pageCount}p'
        : formatFileSize(attachment.fileSizeBytes);

    return Container(
      height: height,
      constraints: const BoxConstraints(minWidth: 124, maxWidth: 185),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.hairline, width: 0.75),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            Icons.description_outlined,
            size: 18,
            color: colors.inkSecondary,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  attachment.fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: colors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'PDF · $pageLabel',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ChinwagTheme.tabularStyle(
                    TextStyle(
                      fontSize: 11,
                      color: colors.inkMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _mediaPlaceholder(ChinwagColors colors, IconData icon) {
    return Center(
      child: Icon(icon, size: 22, color: colors.inkMuted),
    );
  }
}

/// Opens a clean full-screen preview modal for an image, video, or PDF.
Future<void> showAttachmentPreviewModal(
  BuildContext context,
  ChatAttachment attachment,
) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.85),
    builder: (context) => _AttachmentPreviewModal(attachment: attachment),
  );
}

class _AttachmentPreviewModal extends StatelessWidget {
  const _AttachmentPreviewModal({required this.attachment});

  final ChatAttachment attachment;

  @override
  Widget build(BuildContext context) {
    final colors = context.chinwag;
    return Dialog.fullscreen(
      backgroundColor: colors.scaffold,
      child: Scaffold(
        backgroundColor: colors.scaffold,
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.close_rounded),
            tooltip: 'Close preview',
            onPressed: () => Navigator.of(context).pop(),
          ),
          title: Text(
            attachment.fileName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
          ),
        ),
        body: switch (attachment.type) {
          AttachmentType.image => _buildImagePreview(colors),
          AttachmentType.video => _buildVideoPreview(colors),
          AttachmentType.pdf => _buildPdfPreview(colors),
        },
      ),
    );
  }

  Widget _buildImagePreview(ChinwagColors colors) {
    final file = File(attachment.filePath);
    final exists = attachment.filePath.isNotEmpty && file.existsSync();

    if (!exists) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.image_outlined, size: 48, color: colors.inkMuted),
            const SizedBox(height: 12),
            Text(
              attachment.fileName,
              style: TextStyle(color: colors.inkSecondary),
            ),
          ],
        ),
      );
    }

    return InteractiveViewer(
      minScale: 0.8,
      maxScale: 4.0,
      child: Center(
        child: Image.file(file, fit: BoxFit.contain),
      ),
    );
  }

  Widget _buildVideoPreview(ChinwagColors colors) {
    final thumbPath = attachment.thumbnailPath;
    final thumbFile = thumbPath != null ? File(thumbPath) : null;
    final thumbExists =
        thumbPath != null && thumbPath.isNotEmpty && thumbFile!.existsSync();

    return ListView(
      padding: const EdgeInsets.all(20),
      children: <Widget>[
        AspectRatio(
          aspectRatio: 16 / 9,
          child: Container(
            decoration: BoxDecoration(
              color: colors.surfaceSubtle,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.hairline, width: 0.75),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                if (thumbExists)
                  Image.file(thumbFile, fit: BoxFit.cover)
                else
                  Center(
                    child: Icon(
                      Icons.videocam_outlined,
                      size: 44,
                      color: colors.inkMuted,
                    ),
                  ),
                Positioned(
                  right: 12,
                  bottom: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      formatDurationMs(attachment.durationMs),
                      style: ChinwagTheme.tabularStyle(
                        const TextStyle(
                          fontSize: 12,
                          color: Colors.white,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          '${attachment.sendRawVideo ? 'Native raw video' : 'Extracted keyframes'} · ${formatFileSize(attachment.fileSizeBytes)}',
          style: TextStyle(fontSize: 13, color: colors.inkSecondary),
        ),
        if (attachment.framePaths.isNotEmpty) ...<Widget>[
          const SizedBox(height: 16),
          Text(
            'Keyframes (${attachment.framePaths.length})',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: colors.ink,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 88,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: attachment.framePaths.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final frameFile = File(attachment.framePaths[index]);
                final frameExists = frameFile.existsSync();
                return Container(
                  width: 120,
                  decoration: BoxDecoration(
                    color: colors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: colors.hairline, width: 0.75),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: frameExists
                      ? Image.file(frameFile, fit: BoxFit.cover)
                      : Center(
                          child: Text(
                            'Frame ${index + 1}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: colors.inkMuted,
                            ),
                          ),
                        ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPdfPreview(ChinwagColors colors) {
    final pageText = attachment.pageCount != null
        ? '${attachment.pageCount} pages'
        : 'PDF document';
    final extracted = attachment.extractedText?.trim();

    return ListView(
      padding: const EdgeInsets.all(20),
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(
              Icons.description_outlined,
              size: 20,
              color: colors.inkSecondary,
            ),
            const SizedBox(width: 8),
            Text(
              '$pageText · ${formatFileSize(attachment.fileSizeBytes)}',
              style: TextStyle(fontSize: 13, color: colors.inkSecondary),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (extracted != null && extracted.isNotEmpty)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.hairline, width: 0.75),
            ),
            child: SelectableText(
              extracted,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.55,
                color: colors.ink,
              ),
            ),
          )
        else
          Text(
            'No extracted text preview available for this PDF.',
            style: TextStyle(fontSize: 13.5, color: colors.inkMuted),
          ),
      ],
    );
  }
}
