import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models/models.dart';
import '../features/chat/chat_screen.dart';
import 'providers.dart';
import 'theme.dart';

/// Root widget for Firth.
class FirthApp extends ConsumerWidget {
  const FirthApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settingsAsync = ref.watch(settingsProvider);
    final appThemeMode =
        settingsAsync.valueOrNull?.themeMode ?? AppThemeMode.system;

    return MaterialApp(
      title: 'Firth',
      debugShowCheckedModeBanner: false,
      theme: FirthTheme.light(),
      darkTheme: FirthTheme.dark(),
      themeMode: FirthTheme.toFlutterThemeMode(appThemeMode),
      home: const ChatScreen(),
    );
  }
}
