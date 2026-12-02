// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models/models.dart';
import '../features/chat/chat_screen.dart';
import 'providers.dart';
import 'theme.dart';

/// Root widget for Chinwag.
class ChinwagApp extends ConsumerWidget {
  const ChinwagApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settingsAsync = ref.watch(settingsProvider);
    final appThemeMode =
        settingsAsync.valueOrNull?.themeMode ?? AppThemeMode.system;

    return MaterialApp(
      title: 'Chinwag',
      debugShowCheckedModeBanner: false,
      theme: ChinwagTheme.light(),
      darkTheme: ChinwagTheme.dark(),
      themeMode: ChinwagTheme.toFlutterThemeMode(appThemeMode),
      home: const ChatScreen(),
    );
  }
}
