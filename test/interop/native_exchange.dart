// Run on Windows with flutter test --no-test-assets test/interop/native_exchange.dart.
// The optional bridge test is kept outside the Dart-only test suite.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:playbook/core/constants/app_constants.dart';
import 'package:playbook/data/datasources/local/chat_dao.dart';
import 'package:playbook/data/datasources/local/database_service.dart';
import 'package:playbook/data/datasources/local/export_service.dart';
import 'package:playbook/data/datasources/local/message_dao.dart';
import 'package:playbook/data/repositories/chat_repository_impl.dart';
import 'package:playbook/data/repositories/settings_repository_impl.dart';
import 'package:playbook/data/services/chat_session_export_service.dart';
import 'package:playbook/domain/entities/group_chat_control.dart';
import 'package:playbook/domain/entities/llm_config.dart';
import 'package:playbook/domain/entities/persona.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/database_test_utils.dart';

void main() {
  test(
    'Flutter → Rust → Flutter, including SQLite and single-room files',
    () async {
      final scope = await TestDatabaseScope.create('native_interop');
      addTearDown(scope.dispose);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final settings = SettingsRepositoryImpl(prefs);
      final service = ExportService();
      final repo = ChatRepositoryImpl(ChatDao(), MessageDao());
      final sessions = ChatSessionExportService(repo);
      final db = await DatabaseService.database;
      expect(p.equals(db.path, scope.path), isTrue);
      const timestamp = '2026-05-01T00:00:00.000';
      const stamps = {'created_at': timestamp, 'updated_at': timestamp};
      const names = {'night': '夜班员', 'day': '日班员'};
      for (final actor in names.entries) {
        await db.insert('characters', {
          'id': actor.key,
          'name': actor.value,
          'description': '档案馆',
          'greeting': '你好。',
          ...stamps,
        });
      }
      await db.insert('world_books', {'id': 'harbor', 'name': '海港', ...stamps});
      await db.insert('world_book_entries', {
        'id': 'tide',
        'name': '潮水',
        'world_book_id': 'harbor',
        'keywords': jsonEncode(['潮汐']),
        'content': '每日涨潮。',
        'metadata': jsonEncode({'sticky': 0, 'cooldown': 1}),
        ...stamps,
      });
      await db.insert('character_world_books', {
        'character_id': 'night',
        'world_book_id': 'harbor',
      });
      const group = GroupChatControl(
        activationMode: GroupChatActivationMode.order,
        queuedCharacterIds: ['night', 'day'],
        autoModeDelaySeconds: 7,
      );
      await db.insert('chats', {
        'id': 'room',
        'title': '第三十封信',
        'group_chat_control': jsonEncode(group.toJson()),
        ...stamps,
      });
      for (final actor in names.keys) {
        await db.insert('chat_characters', {
          'chat_id': 'room',
          'character_id': actor,
        });
      }
      await db.insert('chat_world_books', {
        'chat_id': 'room',
        'world_book_id': 'harbor',
      });
      await db.insert('story_states', {
        'id': 'state',
        'chat_id': 'room',
        'category': 'event',
        'content': '逆流',
        'updated_at': timestamp,
      });
      for (final item in [('m1', '往哪走？'), ('m2', '向左 🌊'), ('m3', '向右')]) {
        final first = item.$1 == 'm1';
        await db.insert('messages', {
          'id': item.$1,
          'chat_id': 'room',
          'content': item.$2,
          'parent_id': first ? null : 'm1',
          'role': first ? 'user' : 'assistant',
          'sender_id': first ? null : 'night',
          'created_at': timestamp,
          'is_canon': item.$1 == 'm3' ? 0 : 1,
        });
      }
      await settings.saveProviderProfiles(const [
        LlmProviderProfile(
          id: 'test-profile',
          name: '合成服务',
          providerType: LlmProviderType.openai,
          apiKey: 'synthetic-never-send',
          baseUrl: 'https://example.invalid/v1',
          model: 'synthetic',
          contextWindow: 8192,
          maxTokens: 512,
          topK: 23,
          temperature: 0.31,
        ),
      ]);
      await settings.setDefaultProviderProfileId('test-profile');
      await settings.savePersonas(const [
        UserPersona(id: 'traveler', name: '阿岚'),
      ]);
      await settings.setDefaultPersonaId('traveler');
      await prefs.setString(AppConstants.keyThemeMode, 'dark');

      final root = scope.directory.path;
      Future<void> save(String name, Future<String> value) async {
        await File(p.join(root, name)).writeAsString(await value);
      }

      await save('full.json', service.exportBackup());
      await save('settings.json', service.exportSettingsSnapshot());
      await save('chat.json', sessions.exportChat('room'));
      await save('auto.json', sessions.exportAutoBackup('room'));
      await save(
        'group.json',
        sessions.exportSillyTavernGroup('room', speakerNames: names),
      );
      await save(
        'story.jsonl',
        sessions.exportSillyTavernJsonl('room', speakerNames: names),
      );
      // Use the old client itself to reproduce libraries created without
      // SQLite's optional foreign-key cascades. All rows are synthetic.
      await DatabaseService.close();
      await File(scope.path).copy(p.join(root, 'clean.db'));
      final legacy = await DatabaseService.database;
      expect(p.equals(legacy.path, scope.path), isTrue);
      await legacy.execute('PRAGMA foreign_keys = OFF');
      final removed = (await repo.createChat(
        characterIds: const ['night'],
        worldBookIds: const ['harbor'],
      )).getOrElse(() => throw StateError('create legacy chat'));
      await legacy.insert('messages', {
        'id': 'discarded-turn',
        'chat_id': removed.id,
        'role': 'user',
        'content': 'Do not resurrect deleted conversations',
        'created_at': timestamp,
      });
      await legacy.insert('story_states', {
        'id': 'discarded-note',
        'chat_id': removed.id,
        'category': 'event',
        'content': 'Deleted note',
        'updated_at': timestamp,
      });
      expect((await repo.deleteChat(removed.id)).isRight(), isTrue);
      await save('after-delete.json', service.exportBackup());
      final left = await legacy.query(
        'messages',
        where: 'chat_id=?',
        whereArgs: [removed.id],
      );
      expect(left, hasLength(1));
      await DatabaseService.close();
      final result = await Process.run('cargo', [
        'run',
        '--locked',
        '-p',
        'playbook-core',
        '--example',
        'interop',
        '--',
        root,
      ]);
      expect(result.exitCode, 0, reason: result.stderr.toString());
      Future<String> read(String name) =>
          File(p.join(root, 'native', name)).readAsString();

      await service.clearAllData();
      await service.importBackup(await read('full.json'));
      final imported = await DatabaseService.database;
      expect((await imported.query('story_states')).single['content'], '逆流');
      expect(await imported.query('chat_characters'), hasLength(2));
      expect((await imported.query('world_book_entries')).single['name'], '潮水');
      final model = (await settings.getDefaultLlmConfig()).getOrElse(
        () => throw StateError('model'),
      );
      expect(model.apiKey, isEmpty);
      expect(model.topK, 23);
      expect(model.temperature, 0.31);
      await service.importSettingsSnapshot(await read('settings.json'));
      final persona = (await settings.getDefaultPersona()).getOrElse(
        () => throw StateError('persona'),
      );
      expect(persona.name, '阿岚');
      expect(prefs.getString(AppConstants.keyThemeMode), 'dark');
      for (final name in [
        'full.json',
        'chat.json',
        'auto.json',
        'story.jsonl',
        'group.json',
      ]) {
        final id = name == 'full.json'
            ? 'room'
            : await sessions.importChat(await read(name));
        final room = (await repo.getChat(
          id,
        )).getOrElse(() => throw StateError(name));
        expect(room.groupChatControl, group, reason: name);
        expect(room.characterIds, unorderedEquals(names.keys), reason: name);
        expect(room.worldBookIds, ['harbor'], reason: name);
        final messages = (await repo.getMessages(
          id,
        )).getOrElse(() => throw StateError(name));
        if (name == 'group.json') {
          expect(messages, isEmpty);
        } else {
          expect(messages, hasLength(3), reason: name);
          final selected = (await repo.getBranchMessages(
            id,
            null,
          )).getOrElse(() => throw StateError(name));
          expect(selected, hasLength(2), reason: name);
          expect(selected.last.content, '向左 🌊 · 修订', reason: name);
          expect(
            messages.any((m) => m.content == '向左 🌊 · 修订'),
            isTrue,
            reason: name,
          );
        }
      }
    },
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
