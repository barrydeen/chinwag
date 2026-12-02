import 'dart:io';

import 'package:chinwag/core/models/models.dart';
import 'package:chinwag/data/data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  group('AppDatabase', () {
    test('creates v2 schema, indexes, and enables foreign keys', () async {
      final appDb = AppDatabase.inMemory(databaseFactory: databaseFactoryFfi);
      addTearDown(appDb.close);

      final db = await appDb.database;
      expect(appDb.isOpen, isTrue);
      expect(await db.getVersion(), 2);

      final fkRows = await db.rawQuery('PRAGMA foreign_keys');
      expect(fkRows.single['foreign_keys'], 1);

      final tableRows = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table'",
      );
      final tables = tableRows.map((r) => r['name']! as String).toSet();
      expect(
        tables,
        containsAll(<String>[
          AppDatabase.tableEndpoints,
          AppDatabase.tableModels,
          AppDatabase.tableConversations,
          AppDatabase.tableMessages,
          AppDatabase.tableAttachments,
          AppDatabase.tableAppSettings,
        ]),
      );

      final convColumns = await db.rawQuery(
        'PRAGMA table_info(${AppDatabase.tableConversations})',
      );
      expect(
        convColumns.map((r) => r['name']! as String).toSet(),
        contains('follow_ups_json'),
      );

      final indexRows = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'index'",
      );
      final indexes = indexRows.map((r) => r['name']! as String).toSet();
      expect(
        indexes,
        containsAll(<String>[
          'idx_messages_conversation_created',
          'idx_attachments_message_id',
        ]),
      );
    });

    test(
      'migrates v1 database to v2 preserving rows and adding follow_ups_json',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'chinwag_v1_migrate_test_',
        );
        addTearDown(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });

        final dbPath = p.join(tempDir.path, 'legacy_v1.db');
        final nowMs = DateTime.utc(2026, 1, 15, 8, 30).millisecondsSinceEpoch;

        // Create an authentic v1 database without follow_ups_json.
        final legacyDb = await databaseFactoryFfi.openDatabase(
          dbPath,
          options: OpenDatabaseOptions(
            version: 1,
            singleInstance: false,
            onCreate: (db, version) async {
              await db.execute('''
              CREATE TABLE endpoints (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                base_url TEXT NOT NULL,
                api_key TEXT,
                is_default INTEGER NOT NULL DEFAULT 0,
                supports_stream_options INTEGER,
                supports_tools INTEGER,
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL
              )
            ''');
              await db.execute('''
              CREATE TABLE models (
                id TEXT PRIMARY KEY,
                endpoint_id TEXT NOT NULL REFERENCES endpoints(id) ON DELETE CASCADE,
                model_id TEXT NOT NULL,
                display_name TEXT NOT NULL,
                is_manual INTEGER NOT NULL DEFAULT 0,
                created_at INTEGER NOT NULL,
                UNIQUE(endpoint_id, model_id)
              )
            ''');
              await db.execute('''
              CREATE TABLE conversations (
                id TEXT PRIMARY KEY,
                title TEXT NOT NULL,
                endpoint_id TEXT REFERENCES endpoints(id) ON DELETE SET NULL,
                model_id TEXT,
                system_prompt TEXT,
                tools_enabled INTEGER NOT NULL DEFAULT 1,
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL
              )
            ''');
              await db.execute('''
              CREATE TABLE messages (
                id TEXT PRIMARY KEY,
                conversation_id TEXT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
                role TEXT NOT NULL,
                content TEXT NOT NULL DEFAULT '',
                thinking_content TEXT,
                thinking_duration_ms INTEGER,
                tool_calls_json TEXT,
                tool_call_id TEXT,
                tool_name TEXT,
                endpoint_id TEXT,
                model_id TEXT,
                completion_tokens INTEGER,
                prompt_tokens INTEGER,
                generation_duration_ms INTEGER,
                tokens_per_second REAL,
                tokens_estimated INTEGER NOT NULL DEFAULT 0,
                status TEXT NOT NULL DEFAULT 'complete',
                error_message TEXT,
                created_at INTEGER NOT NULL
              )
            ''');
              await db.execute('''
              CREATE TABLE attachments (
                id TEXT PRIMARY KEY,
                message_id TEXT NOT NULL REFERENCES messages(id) ON DELETE CASCADE,
                type TEXT NOT NULL,
                file_name TEXT NOT NULL,
                mime_type TEXT NOT NULL,
                file_path TEXT NOT NULL,
                file_size_bytes INTEGER NOT NULL,
                thumbnail_path TEXT,
                extracted_text TEXT,
                page_count INTEGER,
                duration_ms INTEGER,
                frame_paths_json TEXT,
                send_raw_video INTEGER NOT NULL DEFAULT 0,
                width INTEGER,
                height INTEGER,
                created_at INTEGER NOT NULL
              )
            ''');
              await db.execute('''
              CREATE TABLE app_settings (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
              )
            ''');
            },
          ),
        );

        await legacyDb.insert('conversations', <String, Object?>{
          'id': 'legacy-conv-1',
          'title': 'Existing v1 Chat',
          'endpoint_id': null,
          'model_id': 'llama3',
          'system_prompt': 'Be helpful.',
          'tools_enabled': 1,
          'created_at': nowMs,
          'updated_at': nowMs,
        });
        await legacyDb.close();

        // Reopen via AppDatabase (v2) to trigger onUpgrade.
        final migratedAppDb = AppDatabase(
          databaseFactory: databaseFactoryFfi,
          databasePath: dbPath,
          singleInstance: false,
        );
        addTearDown(migratedAppDb.close);

        final upgraded = await migratedAppDb.database;
        expect(await upgraded.getVersion(), 2);

        final convCols = await upgraded.rawQuery(
          'PRAGMA table_info(${AppDatabase.tableConversations})',
        );
        expect(
          convCols.map((c) => c['name']! as String).toSet(),
          contains('follow_ups_json'),
        );

        final convRepo = SqliteConversationRepository(migratedAppDb);
        final existing = (await convRepo.getConversation('legacy-conv-1'))!;
        expect(existing.title, 'Existing v1 Chat');
        expect(existing.modelId, 'llama3');
        expect(existing.systemPrompt, 'Be helpful.');
        expect(existing.followUpSuggestions, isEmpty);

        // Verify follow-ups can now be written to the migrated row.
        await convRepo.updateFollowUps('legacy-conv-1', const <String>[
          'Tell me more?',
          'Can you show an example?',
        ]);
        final reloaded = (await convRepo.getConversation('legacy-conv-1'))!;
        expect(reloaded.followUpSuggestions, const <String>[
          'Tell me more?',
          'Can you show an example?',
        ]);
      },
    );

    test(
      'file-backed database enables WAL mode and persists across reopen',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'chinwag_db_test_',
        );
        addTearDown(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });

        final dbPath = p.join(tempDir.path, 'chinwag_test.db');
        final db1 = AppDatabase(
          databaseFactory: databaseFactoryFfi,
          databasePath: dbPath,
          singleInstance: false,
        );

        final opened = await db1.database;
        final journalRows = await opened.rawQuery('PRAGMA journal_mode');
        expect(
          (journalRows.single['journal_mode']! as String).toLowerCase(),
          'wal',
        );

        final settingsRepo1 = SqliteSettingsRepository(db1);
        await settingsRepo1.saveSettings(
          const AppSettings(
            themeMode: AppThemeMode.dark,
            searxngBaseUrl: 'https://search.local',
          ),
        );
        await db1.close();
        expect(db1.isOpen, isFalse);

        final db2 = AppDatabase(
          databaseFactory: databaseFactoryFfi,
          databasePath: dbPath,
          singleInstance: false,
        );
        addTearDown(db2.close);

        final settingsRepo2 = SqliteSettingsRepository(db2);
        final loaded = await settingsRepo2.loadSettings();
        expect(loaded.themeMode, AppThemeMode.dark);
        expect(loaded.searxngBaseUrl, 'https://search.local');
      },
    );

    test(
      'concurrent database getter calls resolve cleanly to one instance',
      () async {
        final appDb = AppDatabase.inMemory(databaseFactory: databaseFactoryFfi);
        addTearDown(appDb.close);

        final results = await Future.wait(<Future<Database>>[
          appDb.database,
          appDb.database,
          appDb.database,
        ]);
        expect(identical(results[0], results[1]), isTrue);
        expect(identical(results[1], results[2]), isTrue);
      },
    );
  });

  group('SqliteEndpointRepository', () {
    late AppDatabase appDb;
    late SqliteEndpointRepository repo;

    setUp(() {
      appDb = AppDatabase.inMemory(databaseFactory: databaseFactoryFfi);
      repo = SqliteEndpointRepository(appDb);
    });

    tearDown(() async {
      await appDb.close();
    });

    test(
      'CRUD, base URL normalization, and atomic single-default handling',
      () async {
        final t1 = DateTime.utc(2026, 1, 1, 10, 0);
        final t2 = DateTime.utc(2026, 1, 1, 11, 0);

        final ep1 = EndpointConfig(
          id: 'ep-1',
          name: 'Ollama Local',
          baseUrl: 'http://127.0.0.1:11434/v1///',
          apiKey: null,
          isDefault: true,
          createdAt: t1,
          updatedAt: t1,
        );
        final ep2 = EndpointConfig(
          id: 'ep-2',
          name: 'OpenRouter',
          baseUrl: 'https://openrouter.ai/api/v1/',
          apiKey: 'sk-test-123',
          isDefault: true,
          createdAt: t2,
          updatedAt: t2,
        );

        await repo.saveEndpoint(ep1);
        expect(
          (await repo.getEndpoint('ep-1'))?.baseUrl,
          'http://127.0.0.1:11434/v1',
        );
        expect((await repo.getDefaultEndpoint())?.id, 'ep-1');

        // Saving a second default endpoint clears the first one transactionally.
        await repo.saveEndpoint(ep2);
        final allAfterEp2 = await repo.listEndpoints();
        expect(allAfterEp2.map((e) => e.id).toList(), <String>['ep-2', 'ep-1']);
        expect(
          allAfterEp2.where((e) => e.isDefault).map((e) => e.id).toList(),
          <String>['ep-2'],
        );
        expect((await repo.getDefaultEndpoint())?.id, 'ep-2');

        // Switching default explicitly via setDefaultEndpoint.
        await repo.setDefaultEndpoint('ep-1');
        final afterSwitch = await repo.listEndpoints();
        expect(
          afterSwitch.where((e) => e.isDefault).map((e) => e.id).toList(),
          <String>['ep-1'],
        );

        // Unknown id must not clear the existing default.
        await repo.setDefaultEndpoint('does-not-exist');
        expect((await repo.getDefaultEndpoint())?.id, 'ep-1');

        await repo.deleteEndpoint('ep-2');
        expect(await repo.getEndpoint('ep-2'), isNull);
        expect((await repo.listEndpoints()).length, 1);
      },
    );

    test(
      'updateEndpointCapabilities patches flags without clobbering fields',
      () async {
        final now = DateTime.utc(2026, 2, 1);
        final ep = EndpointConfig(
          id: 'ep-cap',
          name: 'vLLM',
          baseUrl: 'http://10.0.0.5:8000/v1',
          apiKey: 'secret',
          isDefault: true,
          createdAt: now,
          updatedAt: now,
        );
        await repo.saveEndpoint(ep);

        await repo.updateEndpointCapabilities(
          'ep-cap',
          supportsStreamOptions: false,
        );
        var loaded = (await repo.getEndpoint('ep-cap'))!;
        expect(loaded.supportsStreamOptions, isFalse);
        expect(loaded.supportsTools, isNull);
        expect(loaded.name, 'vLLM');
        expect(loaded.apiKey, 'secret');
        expect(loaded.isDefault, isTrue);

        await repo.updateEndpointCapabilities('ep-cap', supportsTools: true);
        loaded = (await repo.getEndpoint('ep-cap'))!;
        expect(loaded.supportsStreamOptions, isFalse);
        expect(loaded.supportsTools, isTrue);

        // No-op call with both null preserves existing flags.
        await repo.updateEndpointCapabilities('ep-cap');
        loaded = (await repo.getEndpoint('ep-cap'))!;
        expect(loaded.supportsStreamOptions, isFalse);
        expect(loaded.supportsTools, isTrue);
      },
    );

    test(
      'model CRUD, listAllModelsGrouped, and replaceFetchedModels preserves manual models',
      () async {
        final now = DateTime.utc(2026, 3, 1);
        await repo.saveEndpoint(
          EndpointConfig(
            id: 'ep-a',
            name: 'Endpoint A',
            baseUrl: 'http://localhost:11434/v1',
            createdAt: now,
            updatedAt: now,
          ),
        );
        await repo.saveEndpoint(
          EndpointConfig(
            id: 'ep-b',
            name: 'Endpoint B',
            baseUrl: 'http://localhost:1234/v1',
            createdAt: now,
            updatedAt: now,
          ),
        );

        final manualModel = ModelEntry(
          id: 'm-manual',
          endpointId: 'ep-a',
          modelId: 'custom/my-model',
          displayName: 'My Manual Model',
          isManual: true,
          createdAt: now,
        );
        final oldFetched = ModelEntry(
          id: 'm-old-fetched',
          endpointId: 'ep-a',
          modelId: 'llama3:8b',
          displayName: 'llama3:8b',
          isManual: false,
          createdAt: now,
        );
        final otherEndpointModel = ModelEntry(
          id: 'm-b1',
          endpointId: 'ep-b',
          modelId: 'qwen2.5:14b',
          displayName: 'qwen2.5:14b',
          isManual: false,
          createdAt: now,
        );

        await repo.addModel(manualModel);
        await repo.addModel(oldFetched);
        await repo.addModel(otherEndpointModel);

        // Adding a model with duplicate (endpointId, modelId) updates instead of throwing.
        await repo.addModel(
          ModelEntry(
            id: 'm-manual-different-id',
            endpointId: 'ep-a',
            modelId: 'custom/my-model',
            displayName: 'My Manual Model Renamed',
            isManual: true,
            createdAt: now,
          ),
        );
        expect(
          (await repo.listModels(
            'ep-a',
          )).firstWhere((m) => m.modelId == 'custom/my-model').displayName,
          'My Manual Model Renamed',
        );

        // Replace fetched models: removes stale fetched, keeps manual, ignores
        // duplicates against manual model and duplicates within fetched list.
        await repo.replaceFetchedModels('ep-a', <ModelEntry>[
          ModelEntry(
            id: 'm-dup-manual',
            endpointId: 'ep-a',
            modelId: 'custom/my-model',
            displayName: 'Fetched Duplicate Of Manual',
            isManual: false,
            createdAt: now,
          ),
          ModelEntry(
            id: 'm-new-1',
            endpointId: 'ep-a',
            modelId: 'deepseek-r1:14b',
            displayName: 'deepseek-r1:14b',
            isManual: true, // normalized to false by replaceFetchedModels
            createdAt: now,
          ),
          ModelEntry(
            id: 'm-new-1-dup',
            endpointId: 'ep-a',
            modelId: 'deepseek-r1:14b',
            displayName: 'Duplicate in Fetched Payload',
            isManual: false,
            createdAt: now,
          ),
          ModelEntry(
            id: 'm-new-2',
            endpointId: 'ep-a',
            modelId: 'gemma3:12b',
            displayName: 'gemma3:12b',
            isManual: false,
            createdAt: now,
          ),
        ]);

        final epAModels = await repo.listModels('ep-a');
        expect(epAModels.map((m) => m.modelId).toList(), <String>[
          'deepseek-r1:14b',
          'gemma3:12b',
          'custom/my-model',
        ]);
        expect(
          epAModels.firstWhere((m) => m.modelId == 'custom/my-model').isManual,
          isTrue,
        );
        expect(
          epAModels.firstWhere((m) => m.modelId == 'deepseek-r1:14b').isManual,
          isFalse,
        );

        final grouped = await repo.listAllModelsGrouped();
        expect(grouped.keys.toSet(), <String>{'ep-a', 'ep-b'});
        expect(grouped['ep-a']!.length, 3);
        expect(grouped['ep-b']!.single.modelId, 'qwen2.5:14b');

        await repo.deleteModel('m-new-2');
        expect((await repo.listModels('ep-a')).length, 2);
      },
    );

    test('updating an endpoint does not cascade-delete its models', () async {
      final now = DateTime.utc(2026, 3, 2);
      final ep = EndpointConfig(
        id: 'ep-keep',
        name: 'Before Rename',
        baseUrl: 'http://localhost:11434/v1',
        createdAt: now,
        updatedAt: now,
      );
      await repo.saveEndpoint(ep);
      await repo.addModel(
        ModelEntry(
          id: 'm-keep',
          endpointId: 'ep-keep',
          modelId: 'llama3.2',
          displayName: 'llama3.2',
          createdAt: now,
        ),
      );

      await repo.saveEndpoint(ep.copyWith(name: 'After Rename'));

      expect((await repo.getEndpoint('ep-keep'))?.name, 'After Rename');
      expect((await repo.listModels('ep-keep')).single.id, 'm-keep');
    });
  });

  group('Foreign keys, Conversations, and Messages', () {
    late AppDatabase appDb;
    late SqliteEndpointRepository endpointRepo;
    late SqliteConversationRepository conversationRepo;
    late SqliteMessageRepository messageRepo;

    setUp(() {
      appDb = AppDatabase.inMemory(databaseFactory: databaseFactoryFfi);
      endpointRepo = SqliteEndpointRepository(appDb);
      conversationRepo = SqliteConversationRepository(appDb);
      messageRepo = SqliteMessageRepository(appDb);
    });

    tearDown(() async {
      await appDb.close();
    });

    test(
      'enforces foreign keys and cascades on endpoint/conversation delete',
      () async {
        final now = DateTime.utc(2026, 4, 1);

        // Inserting a model for a nonexistent endpoint must fail FK constraint.
        await expectLater(
          endpointRepo.addModel(
            ModelEntry(
              id: 'orphan-model',
              endpointId: 'missing-endpoint',
              modelId: 'foo',
              displayName: 'foo',
              createdAt: now,
            ),
          ),
          throwsA(isA<DatabaseException>()),
        );

        await endpointRepo.saveEndpoint(
          EndpointConfig(
            id: 'ep-1',
            name: 'Local',
            baseUrl: 'http://localhost:11434/v1',
            createdAt: now,
            updatedAt: now,
          ),
        );
        await endpointRepo.addModel(
          ModelEntry(
            id: 'm-1',
            endpointId: 'ep-1',
            modelId: 'deepseek-r1',
            displayName: 'deepseek-r1',
            createdAt: now,
          ),
        );
        await conversationRepo.saveConversation(
          Conversation(
            id: 'conv-1',
            title: 'Cascade Check',
            endpointId: 'ep-1',
            modelId: 'deepseek-r1',
            createdAt: now,
            updatedAt: now,
          ),
        );
        await messageRepo.saveMessage(
          ChatMessage(
            id: 'msg-1',
            conversationId: 'conv-1',
            role: MessageRole.user,
            content: 'hello',
            createdAt: now,
            attachments: <ChatAttachment>[
              ChatAttachment(
                id: 'att-1',
                messageId: 'msg-1',
                type: AttachmentType.image,
                fileName: 'photo.jpg',
                mimeType: 'image/jpeg',
                filePath: '/nonexistent/photo.jpg',
                fileSizeBytes: 1024,
                createdAt: now,
              ),
            ],
          ),
        );

        // Updating the conversation must NOT cascade-delete its messages.
        await conversationRepo.saveConversation(
          Conversation(
            id: 'conv-1',
            title: 'Cascade Check Renamed',
            endpointId: 'ep-1',
            modelId: 'deepseek-r1',
            createdAt: now,
            updatedAt: now.add(const Duration(seconds: 5)),
          ),
        );
        expect((await messageRepo.listMessages('conv-1')).length, 1);

        // Deleting endpoint cascades models and sets conversation.endpointId = null.
        await endpointRepo.deleteEndpoint('ep-1');
        expect(await endpointRepo.listModels('ep-1'), isEmpty);
        final convAfterEpDelete = (await conversationRepo.getConversation(
          'conv-1',
        ))!;
        expect(convAfterEpDelete.endpointId, isNull);
        expect(convAfterEpDelete.modelId, 'deepseek-r1');
        expect((await messageRepo.listMessages('conv-1')).length, 1);

        // Deleting conversation cascades messages and attachments.
        await conversationRepo.deleteConversation('conv-1');
        expect(await conversationRepo.getConversation('conv-1'), isNull);
        expect(await messageRepo.listMessages('conv-1'), isEmpty);
        final db = await appDb.database;
        final remainingAttachments = await db.query(
          AppDatabase.tableAttachments,
        );
        expect(remainingAttachments, isEmpty);
      },
    );

    test(
      'conversation CRUD, mutators, and search by title and message content',
      () async {
        final t1 = DateTime.utc(2026, 4, 2, 10, 0);
        final t2 = DateTime.utc(2026, 4, 2, 11, 0);
        final t3 = DateTime.utc(2026, 4, 2, 12, 0);

        await endpointRepo.saveEndpoint(
          EndpointConfig(
            id: 'ep-1',
            name: 'Ollama',
            baseUrl: 'http://localhost:11434/v1',
            createdAt: t1,
            updatedAt: t1,
          ),
        );

        await conversationRepo.saveConversation(
          Conversation(
            id: 'c1',
            title: 'Rust Ownership Notes',
            endpointId: 'ep-1',
            modelId: 'qwen2.5',
            createdAt: t1,
            updatedAt: t1,
          ),
        );
        await conversationRepo.saveConversation(
          Conversation(
            id: 'c2',
            title: 'Weekly Dinner Plan',
            endpointId: 'ep-1',
            modelId: 'qwen2.5',
            createdAt: t2,
            updatedAt: t2,
          ),
        );
        await conversationRepo.saveConversation(
          Conversation(
            id: 'c3',
            title: '100% Pure_SQL Test',
            endpointId: null,
            modelId: null,
            createdAt: t3,
            updatedAt: t3,
          ),
        );

        await messageRepo.saveMessage(
          ChatMessage(
            id: 'm1',
            conversationId: 'c2',
            role: MessageRole.user,
            content: 'Suggest a recipe using roasted garlic and rosemary.',
            createdAt: t2,
          ),
        );
        await messageRepo.saveMessage(
          ChatMessage(
            id: 'm2',
            conversationId: 'c2',
            role: MessageRole.assistant,
            content: 'Garlic herb chicken is a great option with rosemary.',
            createdAt: t2.add(const Duration(seconds: 2)),
          ),
        );

        // Default ordering is updated_at DESC.
        final all = await conversationRepo.listConversations();
        expect(all.map((c) => c.id).toList(), <String>['c3', 'c2', 'c1']);

        // Search by title (case-insensitive).
        final titleMatches = await conversationRepo.listConversations(
          searchQuery: 'ownership',
        );
        expect(titleMatches.map((c) => c.id).toList(), <String>['c1']);

        // Search by message content returns matching conversation once even if
        // multiple messages match.
        final contentMatches = await conversationRepo.listConversations(
          searchQuery: 'ROSEMARY',
        );
        expect(contentMatches.map((c) => c.id).toList(), <String>['c2']);

        // Special SQL LIKE characters (% and _) match literally.
        final literalMatches = await conversationRepo.listConversations(
          searchQuery: '100% Pure_',
        );
        expect(literalMatches.map((c) => c.id).toList(), <String>['c3']);

        // Blank query behaves like unfiltered list.
        expect(
          (await conversationRepo.listConversations(searchQuery: '   ')).length,
          3,
        );

        // Targeted mutators.
        await conversationRepo.updateConversationModel(
          'c3',
          endpointId: 'ep-1',
          modelId: 'deepseek-r1:14b',
        );
        await conversationRepo.updateConversationToolsEnabled('c3', false);
        await conversationRepo.updateConversationTitle('c3', 'Updated Title');
        final updatedC3 = (await conversationRepo.getConversation('c3'))!;
        expect(updatedC3.endpointId, 'ep-1');
        expect(updatedC3.modelId, 'deepseek-r1:14b');
        expect(updatedC3.toolsEnabled, isFalse);
        expect(updatedC3.title, 'Updated Title');

        // touchConversation affects ordering.
        final futureTime = DateTime.utc(2027, 1, 1);
        await conversationRepo.touchConversation('c1', futureTime);
        expect((await conversationRepo.listConversations()).first.id, 'c1');
      },
    );

    test('persists and updates conversation follow-up suggestions', () async {
      final now = DateTime.utc(2026, 4, 2, 14, 0);
      final conv = Conversation(
        id: 'c-followups',
        title: 'Follow-up Thread',
        followUpSuggestions: const <String>[
          'How does async work?',
          'Can you compare streams vs futures?',
        ],
        createdAt: now,
        updatedAt: now,
      );

      await conversationRepo.saveConversation(conv);
      final loaded = (await conversationRepo.getConversation('c-followups'))!;
      expect(loaded, conv);
      expect(loaded.followUpSuggestions, const <String>[
        'How does async work?',
        'Can you compare streams vs futures?',
      ]);

      // updateFollowUps trims entries, drops blanks, and persists cleanly.
      await conversationRepo.updateFollowUps('c-followups', const <String>[
        '  First question?  ',
        '',
        '   ',
        'Second question?',
        'Third question?',
      ]);
      final afterUpdate = (await conversationRepo.getConversation(
        'c-followups',
      ))!;
      expect(afterUpdate.followUpSuggestions, const <String>[
        'First question?',
        'Second question?',
        'Third question?',
      ]);
      expect(afterUpdate.updatedAt, now);

      // Clearing follow-ups persists an empty list.
      await conversationRepo.updateFollowUps('c-followups', const <String>[]);
      final afterClear = (await conversationRepo.getConversation(
        'c-followups',
      ))!;
      expect(afterClear.followUpSuggestions, isEmpty);
    });

    test(
      'deleteConversation cleans up real local attachment files and ignores missing ones',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'chinwag_att_test_',
        );
        addTearDown(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });

        final videoFile = File(p.join(tempDir.path, 'clip.mp4'))
          ..writeAsBytesSync(<int>[1, 2, 3]);
        final thumbFile = File(p.join(tempDir.path, 'thumb.jpg'))
          ..writeAsBytesSync(<int>[4, 5, 6]);
        final frame1 = File(p.join(tempDir.path, 'frame_1.jpg'))
          ..writeAsBytesSync(<int>[7, 8, 9]);
        final missingFrame = p.join(tempDir.path, 'already_gone.jpg');

        final now = DateTime.utc(2026, 4, 3);
        await conversationRepo.saveConversation(
          Conversation(
            id: 'c-files',
            title: 'Video Chat',
            createdAt: now,
            updatedAt: now,
          ),
        );
        await messageRepo.saveMessage(
          ChatMessage(
            id: 'm-video',
            conversationId: 'c-files',
            role: MessageRole.user,
            content: 'Check this clip',
            createdAt: now,
            attachments: <ChatAttachment>[
              ChatAttachment(
                id: 'a-video',
                messageId: 'm-video',
                type: AttachmentType.video,
                fileName: 'clip.mp4',
                mimeType: 'video/mp4',
                filePath: videoFile.path,
                fileSizeBytes: 3,
                thumbnailPath: thumbFile.path,
                durationMs: 4200,
                framePaths: <String>[frame1.path, missingFrame],
                sendRawVideo: false,
                width: 1280,
                height: 720,
                createdAt: now,
              ),
            ],
          ),
        );

        await conversationRepo.deleteConversation('c-files');

        expect(await videoFile.exists(), isFalse);
        expect(await thumbFile.exists(), isFalse);
        expect(await frame1.exists(), isFalse);
        expect(await conversationRepo.getConversation('c-files'), isNull);
      },
    );

    test(
      'deleteConversation invokes custom onDeleteAttachmentFiles callback',
      () async {
        final cleanedPaths = <String>[];
        final customConvRepo = SqliteConversationRepository(
          appDb,
          onDeleteAttachmentFiles: (paths) async {
            cleanedPaths.addAll(paths);
            throw const FileSystemException('Simulated disk error');
          },
        );

        final now = DateTime.utc(2026, 4, 4);
        await customConvRepo.saveConversation(
          Conversation(
            id: 'c-cb',
            title: 'Callback Chat',
            createdAt: now,
            updatedAt: now,
          ),
        );
        await messageRepo.saveMessage(
          ChatMessage(
            id: 'm-cb',
            conversationId: 'c-cb',
            role: MessageRole.user,
            content: 'PDF attached',
            createdAt: now,
            attachments: <ChatAttachment>[
              ChatAttachment(
                id: 'a-pdf',
                messageId: 'm-cb',
                type: AttachmentType.pdf,
                fileName: 'spec.pdf',
                mimeType: 'application/pdf',
                filePath: '/storage/spec.pdf',
                fileSizeBytes: 2048,
                extractedText: 'Spec contents',
                pageCount: 5,
                createdAt: now,
              ),
            ],
          ),
        );

        // Should not throw even though callback throws.
        await customConvRepo.deleteConversation('c-cb');
        expect(cleanedPaths, <String>['/storage/spec.pdf']);
        expect(await customConvRepo.getConversation('c-cb'), isNull);
      },
    );

    test(
      'SqliteMessageRepository hydrates attachments eagerly and supports regeneration delete',
      () async {
        final baseTime = DateTime.utc(2026, 5, 1, 9, 0, 0);
        await conversationRepo.saveConversation(
          Conversation(
            id: 'conv-a',
            title: 'Multimodal Thread',
            createdAt: baseTime,
            updatedAt: baseTime,
          ),
        );
        await conversationRepo.saveConversation(
          Conversation(
            id: 'conv-b',
            title: 'Other Thread',
            createdAt: baseTime,
            updatedAt: baseTime,
          ),
        );

        final userMsg = ChatMessage(
          id: 'msg-u1',
          conversationId: 'conv-a',
          role: MessageRole.user,
          content: 'Analyze image and PDF',
          createdAt: baseTime,
          attachments: <ChatAttachment>[
            ChatAttachment(
              id: 'att-img',
              messageId: 'msg-u1',
              type: AttachmentType.image,
              fileName: 'chart.jpg',
              mimeType: 'image/jpeg',
              filePath: '/data/att-img/chart.jpg',
              fileSizeBytes: 50000,
              thumbnailPath: '/data/att-img/thumb.jpg',
              width: 1024,
              height: 768,
              createdAt: baseTime,
            ),
            ChatAttachment(
              id: 'att-pdf',
              messageId: 'msg-u1',
              type: AttachmentType.pdf,
              fileName: 'report.pdf',
              mimeType: 'application/pdf',
              filePath: '/data/att-pdf/report.pdf',
              fileSizeBytes: 120000,
              extractedText: 'Quarterly revenue grew 12%.',
              pageCount: 3,
              createdAt: baseTime.add(const Duration(milliseconds: 5)),
            ),
          ],
        );

        final assistantToolCallMsg = ChatMessage(
          id: 'msg-a1',
          conversationId: 'conv-a',
          role: MessageRole.assistant,
          content: '',
          thinkingContent: 'I should search for benchmarks first.',
          thinkingDurationMs: 1450,
          toolCalls: const <ToolCallRecord>[
            ToolCallRecord(
              id: 'call_1',
              name: 'web_search',
              argumentsJson: '{"query":"quarterly benchmark"}',
            ),
          ],
          endpointId: 'ep-1',
          modelId: 'deepseek-r1:14b',
          status: MessageStatus.complete,
          createdAt: baseTime.add(const Duration(seconds: 1)),
        );

        final toolResultMsg = ChatMessage(
          id: 'msg-t1',
          conversationId: 'conv-a',
          role: MessageRole.tool,
          content: 'Result: industry average is 8%.',
          toolCallId: 'call_1',
          toolName: 'web_search',
          createdAt: baseTime.add(const Duration(seconds: 2)),
        );

        final finalAssistantMsg = ChatMessage(
          id: 'msg-a2',
          conversationId: 'conv-a',
          role: MessageRole.assistant,
          content: 'Revenue grew 12%, outperforming the 8% benchmark.',
          thinkingContent: 'Comparing 12% vs 8%.',
          thinkingDurationMs: 820,
          endpointId: 'ep-1',
          modelId: 'deepseek-r1:14b',
          completionTokens: 128,
          promptTokens: 512,
          generationDurationMs: 2560,
          tokensPerSecond: 50.0,
          tokensEstimated: false,
          status: MessageStatus.complete,
          createdAt: baseTime.add(const Duration(seconds: 3)),
        );

        final otherConvMsg = ChatMessage(
          id: 'msg-other',
          conversationId: 'conv-b',
          role: MessageRole.user,
          content: 'Unrelated',
          createdAt: baseTime.add(const Duration(seconds: 4)),
          attachments: <ChatAttachment>[
            ChatAttachment(
              id: 'att-other',
              messageId: 'msg-other',
              type: AttachmentType.image,
              fileName: 'other.jpg',
              mimeType: 'image/jpeg',
              filePath: '/data/other/other.jpg',
              fileSizeBytes: 100,
              createdAt: baseTime.add(const Duration(seconds: 4)),
            ),
          ],
        );

        await messageRepo.saveMessage(userMsg);
        await messageRepo.saveMessage(assistantToolCallMsg);
        await messageRepo.saveMessage(toolResultMsg);
        await messageRepo.saveMessage(finalAssistantMsg);
        await messageRepo.saveMessage(otherConvMsg);

        final loaded = await messageRepo.listMessages('conv-a');
        expect(loaded.length, 4);
        expect(loaded[0], userMsg);
        expect(loaded[1], assistantToolCallMsg);
        expect(loaded[2], toolResultMsg);
        expect(loaded[3], finalAssistantMsg);

        // Update an existing message (e.g. streaming -> error/complete).
        final updatedFinal = finalAssistantMsg.copyWith(
          content: 'Updated final response.',
          tokensEstimated: true,
          status: MessageStatus.cancelled,
          errorMessage: 'Cancelled by user',
        );
        await messageRepo.saveMessage(updatedFinal);
        final reloaded = await messageRepo.listMessages('conv-a');
        expect(reloaded.last, updatedFinal);

        // listAttachmentPathsForConversation scopes strictly to conv-a.
        final paths = await messageRepo.listAttachmentPathsForConversation(
          'conv-a',
        );
        expect(paths, <String>[
          '/data/att-img/chart.jpg',
          '/data/att-img/thumb.jpg',
          '/data/att-pdf/report.pdf',
        ]);

        // deleteMessagesFrom removes messages with created_at >= timestamp (inclusive).
        await messageRepo.deleteMessagesFrom(
          'conv-a',
          baseTime.add(const Duration(seconds: 1)),
        );
        final remainingConvA = await messageRepo.listMessages('conv-a');
        expect(remainingConvA.map((m) => m.id).toList(), <String>['msg-u1']);
        expect(remainingConvA.single.attachments.length, 2);

        // Other conversation must be unaffected.
        expect((await messageRepo.listMessages('conv-b')).length, 1);

        // deleteMessage cascades attachments.
        await messageRepo.deleteMessage('msg-u1');
        expect(await messageRepo.listMessages('conv-a'), isEmpty);
        expect(
          await messageRepo.listAttachmentPathsForConversation('conv-a'),
          isEmpty,
        );
      },
    );
  });

  group('SqliteSettingsRepository', () {
    late AppDatabase appDb;
    late SqliteSettingsRepository repo;

    setUp(() {
      appDb = AppDatabase.inMemory(databaseFactory: databaseFactoryFfi);
      repo = SqliteSettingsRepository(appDb);
    });

    tearDown(() async {
      await appDb.close();
    });

    test(
      'returns defaults on empty table and persists all settings fields',
      () async {
        expect(await repo.loadSettings(), AppSettings.defaults);
        expect(AppSettings.defaults.auxEndpointId, isNull);
        expect(AppSettings.defaults.auxModelId, isNull);
        expect(AppSettings.defaults.memoryEnabled, isTrue);
        expect(AppSettings.defaults.memoryMaxChars, 2000);
        expect(AppSettings.defaults.followUpsEnabled, isTrue);
        expect(AppSettings.defaults.hasAuxModel, isFalse);

        const custom = AppSettings(
          themeMode: AppThemeMode.light,
          searxngBaseUrl: 'https://searx.example.com',
          defaultToolsEnabled: false,
          imageMaxDimension: 2048,
          imageJpegQuality: 90,
          videoMaxFrames: 8,
          videoSendRawDefault: true,
          defaultSystemPrompt: 'Be concise and direct.',
          auxEndpointId: 'ep-aux',
          auxModelId: 'qwen2.5:3b',
          memoryEnabled: false,
          memoryMaxChars: 4500,
          followUpsEnabled: false,
        );
        expect(custom.hasAuxModel, isTrue);

        await repo.saveSettings(custom);
        expect(await repo.loadSettings(), custom);

        // Overwriting updates existing keys and clears aux model via clearAuxModel.
        final clearedAux = custom.copyWith(
          themeMode: AppThemeMode.dark,
          defaultToolsEnabled: true,
          searxngBaseUrl: '',
          clearAuxModel: true,
          memoryEnabled: true,
          memoryMaxChars: 12000,
          followUpsEnabled: true,
        );
        expect(clearedAux.auxEndpointId, isNull);
        expect(clearedAux.auxModelId, isNull);
        expect(clearedAux.hasAuxModel, isFalse);

        await repo.saveSettings(clearedAux);
        expect(await repo.loadSettings(), clearedAux);

        // Also supports explicit null clearing via sentinel in copyWith.
        final viaSentinel = custom.copyWith(
          auxEndpointId: null,
          auxModelId: null,
        );
        expect(viaSentinel.auxEndpointId, isNull);
        expect(viaSentinel.auxModelId, isNull);

        // Clamps memoryMaxChars to [200, 50000] in copyWith and fromKeyValueMap.
        expect(
          custom.copyWith(memoryMaxChars: 50).memoryMaxChars,
          AppSettings.minMemoryMaxChars,
        );
        expect(
          custom.copyWith(memoryMaxChars: 999999).memoryMaxChars,
          AppSettings.maxMemoryMaxChars,
        );
        expect(
          AppSettings.fromKeyValueMap(const <String, String>{
            'memory_max_chars': '10',
          }).memoryMaxChars,
          AppSettings.minMemoryMaxChars,
        );
        expect(
          AppSettings.fromKeyValueMap(const <String, String>{
            'memory_max_chars': '100000',
          }).memoryMaxChars,
          AppSettings.maxMemoryMaxChars,
        );
      },
    );
  });

  group('FileMemoryRepository', () {
    late Directory tempDir;
    late FileMemoryRepository repo;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('chinwag_memory_test_');
      repo = FileMemoryRepository(baseDirectoryProvider: () async => tempDir);
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      'returns expected path and empty string when file is absent',
      () async {
        final path = await repo.getMemoryFilePath();
        expect(path, p.join(tempDir.path, 'memory.md'));
        expect(await repo.readMemory(), '');

        // clearMemory is a no-op when the file does not exist.
        await repo.clearMemory();
        expect(await File(path).exists(), isFalse);
      },
    );

    test(
      'writes, trims, reads, and clears UTF-8 memory content atomically',
      () async {
        final saved = await repo.writeMemory(
          '  \n- Prefers Dart & Rust\r\n- Uses Linux desktop  \n  ',
        );
        expect(saved, '- Prefers Dart & Rust\n- Uses Linux desktop');
        expect(await repo.readMemory(), saved);

        final path = await repo.getMemoryFilePath();
        expect(await File(path).exists(), isTrue);

        // No leftover temporary files in the directory.
        final entries = await tempDir.list().toList();
        expect(entries.length, 1);
        expect(p.basename(entries.single.path), 'memory.md');

        await repo.clearMemory();
        expect(await File(path).exists(), isFalse);
        expect(await repo.readMemory(), '');
      },
    );

    test(
      'enforces maxChars cleanly with line-boundary preference and rune safety',
      () async {
        // Prefers a clean line boundary when available in the latter half.
        const multiLine =
            '- Prefers concise responses\n- Builds local-first Flutter apps\n- Extra overflow line here';
        final lineCapped = await repo.writeMemory(multiLine, maxChars: 65);
        expect(
          lineCapped,
          '- Prefers concise responses\n- Builds local-first Flutter apps',
        );
        expect(lineCapped.length, lessThanOrEqualTo(65));
        expect(await repo.readMemory(), lineCapped);

        // Never splits a UTF-16 surrogate pair (e.g. emoji 🚀 is 2 UTF-16 units).
        const withEmoji = 'abc🚀def';
        final cutBeforeEmoji = await repo.writeMemory(withEmoji, maxChars: 4);
        expect(cutBeforeEmoji, 'abc');
        expect(cutBeforeEmoji.length, lessThanOrEqualTo(4));
        expect(await repo.readMemory(), 'abc');

        final cutIncludingEmoji = await repo.writeMemory(
          withEmoji,
          maxChars: 5,
        );
        expect(cutIncludingEmoji, 'abc🚀');
        expect(cutIncludingEmoji.length, lessThanOrEqualTo(5));
        expect(await repo.readMemory(), 'abc🚀');

        // Writing whitespace-only or capping to 0 clears/deletes the memory file.
        final emptySaved = await repo.writeMemory('   \n\t  ', maxChars: 200);
        expect(emptySaved, '');
        expect(await File(await repo.getMemoryFilePath()).exists(), isFalse);

        await repo.writeMemory('🚀', maxChars: 10);
        expect(await repo.readMemory(), '🚀');
        final emojiTooLong = await repo.writeMemory('🚀', maxChars: 1);
        expect(emojiTooLong, '');
        expect(await File(await repo.getMemoryFilePath()).exists(), isFalse);
      },
    );
  });
}
