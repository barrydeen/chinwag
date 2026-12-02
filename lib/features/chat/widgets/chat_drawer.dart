// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../app/theme.dart';
import '../../../core/models/models.dart';

/// Minimal navigation drawer for searching, opening, renaming, and deleting local chats.
class ChatDrawer extends ConsumerStatefulWidget {
  const ChatDrawer({
    super.key,
    required this.onNewChat,
    required this.onOpenConversation,
    required this.onOpenSettings,
  });

  final VoidCallback onNewChat;
  final ValueChanged<String> onOpenConversation;
  final VoidCallback onOpenSettings;

  @override
  ConsumerState<ChatDrawer> createState() => _ChatDrawerState();
}

class _ChatDrawerState extends ConsumerState<ChatDrawer> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(
      text: ref.read(conversationSearchQueryProvider),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _renameConversation(Conversation conversation) async {
    final controller = TextEditingController(text: conversation.title);
    final newTitle = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Rename chat'),
          content: TextField(
            controller: controller,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(hintText: 'Chat title'),
            onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(controller.text),
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
    controller.dispose();
    if (newTitle == null || newTitle.trim().isEmpty) return;
    await ref
        .read(conversationsProvider.notifier)
        .renameConversation(conversation.id, newTitle);
  }

  Future<void> _deleteConversation(Conversation conversation) async {
    await ref
        .read(conversationsProvider.notifier)
        .deleteConversation(conversation.id);
  }

  Future<void> _showConversationActions(Conversation conversation) async {
    final action = await showModalBottomSheet<_DrawerChatAction>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final colors = sheetContext.chinwag;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                ListTile(
                  dense: true,
                  leading: Icon(
                    Icons.edit_outlined,
                    size: 20,
                    color: colors.ink,
                  ),
                  title: const Text('Rename'),
                  onTap: () =>
                      Navigator.of(sheetContext).pop(_DrawerChatAction.rename),
                ),
                ListTile(
                  dense: true,
                  leading: Icon(
                    Icons.delete_outline_rounded,
                    size: 20,
                    color: colors.danger,
                  ),
                  title: Text('Delete', style: TextStyle(color: colors.danger)),
                  onTap: () =>
                      Navigator.of(sheetContext).pop(_DrawerChatAction.delete),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (action == null || !mounted) return;
    switch (action) {
      case _DrawerChatAction.rename:
        await _renameConversation(conversation);
      case _DrawerChatAction.delete:
        await _deleteConversation(conversation);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chinwag;
    final conversationsAsync = ref.watch(conversationsProvider);
    final activeConversationId = ref
        .watch(activeChatProvider)
        .valueOrNull
        ?.conversation
        ?.id;
    final query = ref.watch(conversationSearchQueryProvider);

    return Drawer(
      backgroundColor: colors.surface,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            right: BorderSide(color: colors.hairline, width: 0.75),
          ),
        ),
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 12, 10),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        'Chinwag',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w500,
                          letterSpacing: -0.4,
                          color: colors.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton.icon(
                      key: const Key('drawer_new_chat_button'),
                      onPressed: () {
                        Navigator.of(context).pop();
                        widget.onNewChat();
                      },
                      icon: const Icon(Icons.add_rounded, size: 17),
                      label: const Text('New chat'),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                child: TextField(
                  key: const Key('drawer_search_field'),
                  controller: _searchController,
                  onChanged: (value) {
                    ref.read(conversationSearchQueryProvider.notifier).state =
                        value;
                  },
                  style: TextStyle(fontSize: 14, color: colors.ink),
                  decoration: InputDecoration(
                    hintText: 'Search chats',
                    isDense: true,
                    filled: true,
                    fillColor: colors.scaffold,
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      size: 18,
                      color: colors.inkMuted,
                    ),
                    suffixIcon: query.isNotEmpty
                        ? IconButton(
                            icon: Icon(
                              Icons.close_rounded,
                              size: 16,
                              color: colors.inkMuted,
                            ),
                            onPressed: () {
                              _searchController.clear();
                              ref
                                      .read(
                                        conversationSearchQueryProvider
                                            .notifier,
                                      )
                                      .state =
                                  '';
                            },
                          )
                        : null,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                ),
              ),
              Divider(height: 1, color: colors.hairline),
              Expanded(
                child: conversationsAsync.when(
                  loading: () => const Center(
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 1.5),
                    ),
                  ),
                  error: (error, _) => Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        'Could not load chats.',
                        style: TextStyle(
                          fontSize: 13.5,
                          color: colors.inkSecondary,
                        ),
                      ),
                    ),
                  ),
                  data: (conversations) {
                    if (conversations.isEmpty) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            query.trim().isNotEmpty
                                ? 'No matching chats'
                                : 'No conversations yet',
                            style: TextStyle(
                              fontSize: 13.5,
                              color: colors.inkMuted,
                            ),
                          ),
                        ),
                      );
                    }

                    return ListView.builder(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                      itemCount: conversations.length,
                      itemBuilder: (context, index) {
                        final conversation = conversations[index];
                        final isSelected =
                            conversation.id == activeConversationId;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: ListTile(
                            dense: true,
                            selected: isSelected,
                            selectedTileColor: colors.surfaceSubtle,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            contentPadding: const EdgeInsets.only(
                              left: 12,
                              right: 4,
                            ),
                            title: Text(
                              conversation.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: isSelected
                                    ? FontWeight.w500
                                    : FontWeight.w400,
                                color: colors.ink,
                              ),
                            ),
                            trailing: PopupMenuButton<_DrawerChatAction>(
                              key: Key('chat_menu_${conversation.id}'),
                              icon: Icon(
                                Icons.more_horiz_rounded,
                                size: 18,
                                color: colors.inkMuted,
                              ),
                              tooltip: 'Chat options',
                              onSelected: (action) {
                                switch (action) {
                                  case _DrawerChatAction.rename:
                                    _renameConversation(conversation);
                                  case _DrawerChatAction.delete:
                                    _deleteConversation(conversation);
                                }
                              },
                              itemBuilder: (menuContext) =>
                                  <PopupMenuEntry<_DrawerChatAction>>[
                                    const PopupMenuItem<_DrawerChatAction>(
                                      value: _DrawerChatAction.rename,
                                      child: Text('Rename'),
                                    ),
                                    PopupMenuItem<_DrawerChatAction>(
                                      value: _DrawerChatAction.delete,
                                      child: Text(
                                        'Delete',
                                        style: TextStyle(color: colors.danger),
                                      ),
                                    ),
                                  ],
                            ),
                            onTap: () {
                              Navigator.of(context).pop();
                              widget.onOpenConversation(conversation.id);
                            },
                            onLongPress: () =>
                                _showConversationActions(conversation),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
              Divider(height: 1, color: colors.hairline),
              ListTile(
                key: const Key('drawer_settings_button'),
                leading: Icon(
                  Icons.tune_rounded,
                  size: 19,
                  color: colors.inkSecondary,
                ),
                title: Text(
                  'Settings',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                    color: colors.ink,
                  ),
                ),
                onTap: () {
                  Navigator.of(context).pop();
                  widget.onOpenSettings();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _DrawerChatAction { rename, delete }
