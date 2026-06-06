import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:playbook/data/datasources/local/database_service.dart';

import '../../../helpers/database_test_utils.dart';

void main() {
  late TestDatabaseScope testDatabase;

  setUpAll(() async {
    testDatabase = await TestDatabaseScope.create('database_migration');
  });

  tearDownAll(() async {
    await testDatabase.dispose();
  });

  setUp(() async {
    await testDatabase.reset();
  });

  tearDown(() async {
    await testDatabase.reset();
  });

  test('close does not create a database when unopened', () async {
    await DatabaseService.close();

    expect(await File(testDatabase.path).exists(), isFalse);
  });

  test('Database contains correct tables and columns', () async {
    final db = await DatabaseService.database;

    final tables = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table'",
    );
    final tableNames = tables.map((t) => t['name'] as String).toList();

    expect(tableNames, contains('story_states'));
    expect(tableNames, contains('messages'));

    final messagesInfo = await db.rawQuery('PRAGMA table_info(messages)');
    final messageColumns = messagesInfo
        .map((c) => c['name'] as String)
        .toList();
    expect(messageColumns, contains('is_canon'));

    final chatsInfo = await db.rawQuery('PRAGMA table_info(chats)');
    final chatColumns = chatsInfo.map((c) => c['name'] as String).toList();
    expect(chatColumns, contains('title'));

    final statesInfo = await db.rawQuery('PRAGMA table_info(story_states)');
    final stateColumns = statesInfo.map((c) => c['name'] as String).toList();
    expect(stateColumns, contains('id'));
    expect(stateColumns, contains('chat_id'));
    expect(stateColumns, contains('category'));
    expect(stateColumns, contains('content'));
    expect(stateColumns, contains('is_active'));

    final worldEntryInfo = await db.rawQuery(
      'PRAGMA table_info(world_book_entries)',
    );
    final worldEntryColumns = worldEntryInfo
        .map((c) => c['name'] as String)
        .toList();
    expect(worldEntryColumns, contains('metadata'));
  });
}
