// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../core/models/models.dart';

/// Formats integer character counts with thousands separators (e.g. `2,000`).
String formatCharCount(int value) {
  final raw = value.toString();
  if (raw.length <= 3) return raw;
  final buffer = StringBuffer();
  final firstGroup = raw.length % 3;
  if (firstGroup > 0) {
    buffer.write(raw.substring(0, firstGroup));
  }
  for (var i = firstGroup; i < raw.length; i += 3) {
    if (buffer.isNotEmpty) buffer.write(',');
    buffer.write(raw.substring(i, i + 3));
  }
  return buffer.toString();
}

/// Minimal editor screen for inspecting, editing, saving, and clearing `memory.md`.
class MemoryEditorScreen extends ConsumerStatefulWidget {
  const MemoryEditorScreen({super.key});

  @override
  ConsumerState<MemoryEditorScreen> createState() => _MemoryEditorScreenState();
}

class _MemoryEditorScreenState extends ConsumerState<MemoryEditorScreen> {
  final TextEditingController _controller = TextEditingController();
  bool _hydrated = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_onTextChanged);
    _controller.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _hydrateOnce(MemoryState memoryState) {
    if (_hydrated) return;
    _hydrated = true;
    _controller.text = memoryState.content;
  }

  Future<void> _save(int maxChars) async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      final rawText = _controller.text;
      final saved = await ref
          .read(memoryProvider.notifier)
          .save(rawText, maxChars: maxChars);
      if (!mounted) return;
      _controller.value = TextEditingValue(
        text: saved,
        selection: TextSelection.collapsed(offset: saved.length),
      );
      final trimmedDueToCap = rawText.trim().length > maxChars;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            trimmedDueToCap
                ? 'Memory saved (trimmed to ${formatCharCount(maxChars)} chars)'
                : 'Memory saved',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Future<void> _confirmClear() async {
    final colors = context.chinwag;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Clear memory?'),
        content: Text(
          'This removes all saved user facts from memory.md.',
          style: TextStyle(fontSize: 13.5, color: colors.inkSecondary),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const Key('confirm_clear_memory_button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(foregroundColor: colors.danger),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isSaving = true);
    try {
      await ref.read(memoryProvider.notifier).clear();
      if (!mounted) return;
      _controller.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Memory cleared'),
          duration: Duration(seconds: 2),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chinwag;
    final memoryAsync = ref.watch(memoryProvider);
    final settingsAsync = ref.watch(settingsProvider);

    final memoryState = memoryAsync.valueOrNull ?? const MemoryState();
    final settings = settingsAsync.valueOrNull ?? AppSettings.defaults;
    final maxChars = settings.memoryMaxChars;

    if (memoryAsync.hasValue) {
      _hydrateOnce(memoryState);
    }

    final currentChars = _controller.text.length;
    final isOverCap = currentChars > maxChars;
    final canClear =
        !_isSaving &&
        (_controller.text.trim().isNotEmpty ||
            memoryState.content.trim().isNotEmpty);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Memory'),
        actions: <Widget>[
          TextButton(
            key: const Key('memory_clear_button'),
            onPressed: canClear ? _confirmClear : null,
            style: TextButton.styleFrom(
              foregroundColor: canClear ? colors.danger : colors.inkMuted,
            ),
            child: const Text('Clear'),
          ),
          TextButton(
            key: const Key('memory_save_button'),
            onPressed: _isSaving ? null : () => _save(maxChars),
            child: const Text('Save'),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            decoration: BoxDecoration(
              color: colors.surfaceSubtle,
              border: Border(
                bottom: BorderSide(color: colors.hairline, width: 0.75),
              ),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    isOverCap
                        ? 'Over cap — will trim on save'
                        : 'Shared across chats when memory is enabled',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: isOverCap ? colors.danger : colors.inkMuted,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  '${formatCharCount(currentChars)} / ${formatCharCount(maxChars)} chars',
                  key: const Key('memory_char_counter'),
                  style: ChinwagTheme.tabularStyle(
                    TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: isOverCap ? colors.danger : colors.inkSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: memoryAsync.isLoading && !_hydrated
                ? Center(
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.75,
                        color: colors.inkMuted,
                      ),
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                    child: TextField(
                      key: const Key('memory_editor_field'),
                      controller: _controller,
                      expands: true,
                      maxLines: null,
                      minLines: null,
                      textAlignVertical: TextAlignVertical.top,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 13.5,
                        height: 1.55,
                        color: colors.ink,
                      ),
                      decoration: InputDecoration(
                        hintText:
                            '- Prefers concise, direct answers\n- Primary stack: Flutter, Dart, Linux',
                        hintStyle: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 13.5,
                          height: 1.55,
                          color: colors.inkMuted,
                        ),
                        filled: true,
                        fillColor: colors.surface,
                        contentPadding: const EdgeInsets.all(14),
                      ),
                    ),
                  ),
          ),
          if (memoryState.filePath.isNotEmpty)
            Container(
              padding: const EdgeInsets.fromLTRB(20, 9, 20, 11),
              decoration: BoxDecoration(
                color: colors.scaffold,
                border: Border(
                  top: BorderSide(color: colors.hairline, width: 0.75),
                ),
              ),
              child: SafeArea(
                top: false,
                child: Text(
                  memoryState.filePath,
                  key: const Key('memory_file_path_footer'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11,
                    color: colors.inkMuted,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
