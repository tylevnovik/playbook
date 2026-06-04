import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:playbook/core/constants/app_constants.dart';
import 'package:playbook/data/datasources/local/database_service.dart';
import 'package:playbook/data/datasources/local/export_service.dart';

void main() {
  late ExportService exportService;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    exportService = ExportService();
    await DatabaseService.close();
    final dbPath = p.join(await getDatabasesPath(), AppConstants.dbName);
    await deleteDatabase(dbPath);
  });

  tearDown(() async {
    await DatabaseService.close();
    final dbPath = p.join(await getDatabasesPath(), AppConstants.dbName);
    await deleteDatabase(dbPath);
  });

  test(
    'backup exports and restores relation tables, story states, and preferences',
    () async {
      final now = DateTime(2026, 5, 31, 12).toIso8601String();
      final db = await DatabaseService.database;
      await db.insert('characters', {
        'id': 'char1',
        'name': 'Ada',
        'avatar_path': '',
        'description': 'A careful engineer.',
        'greeting': 'Hello.',
        'tags': '[]',
        'created_at': now,
        'updated_at': now,
      });
      await db.insert('world_books', {
        'id': 'wb1',
        'name': 'City Lore',
        'description': 'Places and factions.',
        'created_at': now,
        'updated_at': now,
      });
      await db.insert('world_book_entries', {
        'id': 'entry1',
        'world_book_id': 'wb1',
        'name': 'Harbor',
        'keywords': jsonEncode(['harbor']),
        'content': 'The harbor never sleeps.',
        'category': 'location',
        'priority': 5,
        'enabled': 1,
        'created_at': now,
        'updated_at': now,
      });
      await db.insert('chats', {
        'id': 'chat1',
        'title': 'Ada - Harbor lead',
        'summary': 'Opening scene',
        'created_at': now,
        'updated_at': now,
      });
      await db.insert('chat_characters', {
        'chat_id': 'chat1',
        'character_id': 'char1',
      });
      await db.insert('chat_world_books', {
        'chat_id': 'chat1',
        'world_book_id': 'wb1',
      });
      await db.insert('character_world_books', {
        'character_id': 'char1',
        'world_book_id': 'wb1',
      });
      await db.insert('story_states', {
        'id': 'state1',
        'chat_id': 'chat1',
        'category': 'event',
        'target_id': null,
        'content': 'A storm is approaching.',
        'is_active': 1,
        'updated_at': now,
      });
      await db.insert('messages', {
        'id': 'msg1',
        'chat_id': 'chat1',
        'parent_id': null,
        'role': 'user',
        'content': 'Look at the harbor.',
        'attachments': null,
        'created_at': now,
        'is_canon': 1,
      });

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(AppConstants.keyThemeMode, 'dark');
      await prefs.setString(
        AppConstants.keyDefaultProviderProfileId,
        'profile1',
      );
      await prefs.setString(
        AppConstants.keyProviderProfiles,
        jsonEncode([
          {
            'id': 'profile1',
            'name': 'Local',
            'provider_type': 'openai',
            'api_key': 'secret',
            'base_url': 'https://example.test/v1',
            'model': 'test-model',
            'context_window': 8000,
            'max_tokens': 512,
            'is_built_in': false,
          },
        ]),
      );

      final backupJson = await exportService.exportBackup();
      final backup = jsonDecode(backupJson) as Map<String, dynamic>;
      expect(backup['chat_characters'], hasLength(1));
      expect(backup['chat_world_books'], hasLength(1));
      expect(backup['character_world_books'], hasLength(1));
      expect(backup['story_states'], hasLength(1));
      expect(backup['preferences'][AppConstants.keyThemeMode], 'dark');
      expect(
        backup['preferences'][AppConstants.keyProviderProfiles],
        contains('test-model'),
      );

      await exportService.clearAllData();
      expect(await db.query('chat_characters'), isEmpty);
      expect(await db.query('story_states'), isEmpty);
      expect(prefs.getString(AppConstants.keyThemeMode), isNull);

      await exportService.importBackup(backupJson);

      expect(await db.query('chat_characters'), hasLength(1));
      expect(await db.query('chat_world_books'), hasLength(1));
      expect(await db.query('character_world_books'), hasLength(1));
      expect(await db.query('story_states'), hasLength(1));
      expect(await db.query('messages'), hasLength(1));
      expect((await db.query('chats')).single['title'], 'Ada - Harbor lead');
      expect(prefs.getString(AppConstants.keyThemeMode), 'dark');
      expect(
        prefs.getString(AppConstants.keyDefaultProviderProfileId),
        'profile1',
      );
    },
  );

  test('settings snapshot exports and restores preferences only', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.keyThemeMode, 'dark');
    await prefs.setString(
      AppConstants.keyQuickReplies,
      jsonEncode([
        {
          'id': 'quick1',
          'title': 'Beat',
          'content': 'Continue.',
          'is_built_in': false,
        },
      ]),
    );
    await prefs.setString(
      AppConstants.keyMediaAssets,
      jsonEncode([
        {
          'id': 'asset1',
          'type': 'background',
          'title': 'Harbor',
          'data_uri': 'data:image/png;base64,abc',
          'mime_type': 'image/png',
          'created_at': DateTime(2026, 6, 2).toIso8601String(),
        },
      ]),
    );
    await prefs.setString(
      AppConstants.keyChatVisualSettings,
      jsonEncode([
        {'chat_id': 'chat1', 'background_asset_id': 'asset1'},
      ]),
    );
    await prefs.setString(
      AppConstants.keySamplerPresets,
      jsonEncode([
        {'id': 'sampler_custom', 'name': 'Custom', 'temperature': 0.8},
      ]),
    );
    await prefs.setString(
      AppConstants.keyTextReplacementRules,
      jsonEncode([
        {'id': 'replacement_custom', 'name': 'Custom', 'pattern': 'secret'},
      ]),
    );
    await prefs.setString(
      AppConstants.keyModelCatalogSnapshots,
      jsonEncode([
        {
          'provider_profile_id': 'profile_openrouter',
          'provider_type': 'openai',
          'base_url': 'https://openrouter.ai/api/v1',
          'fetched_at': DateTime(2026, 6, 3, 9, 30).toIso8601String(),
          'entries': [
            {
              'id': 'openai/gpt-4.1',
              'display_name': 'GPT-4.1',
              'context_window': 1048576,
            },
          ],
        },
      ]),
    );

    final snapshotJson = await exportService.exportSettingsSnapshot();
    final snapshot = jsonDecode(snapshotJson) as Map<String, dynamic>;

    expect(snapshot['type'], 'playbook_settings_snapshot');
    expect(snapshot['preferences'][AppConstants.keyThemeMode], 'dark');
    expect(
      snapshot['preferences'][AppConstants.keyQuickReplies],
      contains('Beat'),
    );
    expect(
      snapshot['preferences'][AppConstants.keyMediaAssets],
      contains('Harbor'),
    );
    expect(
      snapshot['preferences'][AppConstants.keyChatVisualSettings],
      contains('asset1'),
    );
    expect(
      snapshot['preferences'][AppConstants.keySamplerPresets],
      contains('sampler_custom'),
    );
    expect(
      snapshot['preferences'][AppConstants.keyTextReplacementRules],
      contains('replacement_custom'),
    );
    expect(
      snapshot['preferences'][AppConstants.keyModelCatalogSnapshots],
      contains('openai/gpt-4.1'),
    );

    await prefs.clear();
    await exportService.importSettingsSnapshot(snapshotJson);

    expect(prefs.getString(AppConstants.keyThemeMode), 'dark');
    expect(prefs.getString(AppConstants.keyQuickReplies), contains('Beat'));
    expect(prefs.getString(AppConstants.keyMediaAssets), contains('Harbor'));
    expect(
      prefs.getString(AppConstants.keyChatVisualSettings),
      contains('asset1'),
    );
    expect(
      prefs.getString(AppConstants.keySamplerPresets),
      contains('sampler_custom'),
    );
    expect(
      prefs.getString(AppConstants.keyTextReplacementRules),
      contains('replacement_custom'),
    );
    expect(
      prefs.getString(AppConstants.keyModelCatalogSnapshots),
      contains('openai/gpt-4.1'),
    );
  });
}
