import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'app/providers.dart';
import 'core/interfaces/interfaces.dart';
import 'data/data.dart';
import 'features/llm/llm.dart';
import 'features/media/media.dart';
import 'features/tools/tools.dart';

/// Builds concrete Riverpod provider overrides wiring SQLite repositories,
/// OpenAI-compatible LLM client, client-side tools, native media processing,
/// and the multi-round chat orchestrator.
List<Override> createAppOverrides({
  AppDatabase? database,
  AttachmentStorage? attachmentStorage,
  NativeMediaBridge? mediaBridge,
  MemoryRepository? memoryRepository,
}) {
  final db = database ?? AppDatabase();
  final storage = attachmentStorage ?? LocalAttachmentStorage();
  final bridge = mediaBridge ?? MethodChannelMediaBridge();

  final endpointRepo = SqliteEndpointRepository(db);
  final conversationRepo = SqliteConversationRepository(
    db,
    onDeleteAttachmentFiles: storage.deleteAttachmentFiles,
  );
  final messageRepo = SqliteMessageRepository(db);
  final settingsRepo = SqliteSettingsRepository(db);
  final memoryRepo = memoryRepository ?? FileMemoryRepository();
  final llmClient = OpenAiLlmClient(endpointRepository: endpointRepo);
  final postGenerationService = PostGenerationServiceImpl(
    llmClient: llmClient,
    endpointRepository: endpointRepo,
    settingsRepository: settingsRepo,
    memoryRepository: memoryRepo,
  );
  final toolRegistry = DefaultToolRegistry();
  final mediaProcessor = MediaProcessorImpl(
    storage: storage,
    nativeBridge: bridge,
  );
  final orchestrator = ChatOrchestratorImpl(
    llmClient: llmClient,
    conversationRepository: conversationRepo,
    messageRepository: messageRepo,
    endpointRepository: endpointRepo,
    settingsRepository: settingsRepo,
    toolRegistry: toolRegistry,
    memoryRepository: memoryRepo,
  );

  return <Override>[
    attachmentStorageProvider.overrideWithValue(storage),
    endpointRepositoryProvider.overrideWith((ref) {
      if (database == null) {
        ref.onDispose(() {
          unawaited(db.close());
        });
      }
      return endpointRepo;
    }),
    conversationRepositoryProvider.overrideWithValue(conversationRepo),
    messageRepositoryProvider.overrideWithValue(messageRepo),
    settingsRepositoryProvider.overrideWithValue(settingsRepo),
    memoryRepositoryProvider.overrideWithValue(memoryRepo),
    llmClientProvider.overrideWithValue(llmClient),
    postGenerationServiceProvider.overrideWithValue(postGenerationService),
    toolRegistryProvider.overrideWithValue(toolRegistry),
    mediaProcessorProvider.overrideWithValue(mediaProcessor),
    chatOrchestratorProvider.overrideWithValue(orchestrator),
  ];
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    ProviderScope(overrides: createAppOverrides(), child: const ChinwagApp()),
  );
}
