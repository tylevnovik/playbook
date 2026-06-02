import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:playbook/core/constants/app_constants.dart';
import 'package:playbook/data/datasources/local/database_service.dart';
import 'package:playbook/data/datasources/local/world_book_dao.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late WorldBookDao dao;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    dao = WorldBookDao();
    await DatabaseService.close();
    final dbPath = p.join(await getDatabasesPath(), AppConstants.dbName);
    await deleteDatabase(dbPath);
  });

  tearDown(() async {
    await DatabaseService.close();
    final dbPath = p.join(await getDatabasesPath(), AppConstants.dbName);
    await deleteDatabase(dbPath);
  });

  test('matchEntries supports always-on and exclusion keywords', () async {
    final now = DateTime(2026, 6, 1, 12).toIso8601String();
    final db = await DatabaseService.database;
    await db.insert('world_books', {
      'id': 'wb1',
      'name': 'City',
      'description': '',
      'created_at': now,
      'updated_at': now,
    });
    await db.insert('world_book_entries', {
      'id': 'always',
      'world_book_id': 'wb1',
      'name': 'Tone',
      'keywords': jsonEncode(['always']),
      'content': 'Always keep the noir tone.',
      'category': 'style',
      'priority': 1,
      'enabled': 1,
      'created_at': now,
      'updated_at': now,
    });
    await db.insert('world_book_entries', {
      'id': 'harbor',
      'world_book_id': 'wb1',
      'name': 'Harbor',
      'keywords': jsonEncode(['harbor', '!safehouse']),
      'content': 'The harbor is watched.',
      'category': 'location',
      'priority': 10,
      'enabled': 1,
      'created_at': now,
      'updated_at': now,
    });

    final normalMatches = await dao.matchEntries(
      'wb1',
      'Return to the harbor.',
    );
    expect(
      normalMatches.map((entry) => entry['id']),
      containsAll(['always', 'harbor']),
    );

    final excludedMatches = await dao.matchEntries(
      'wb1',
      'Return from the harbor to the safehouse.',
    );
    expect(excludedMatches.map((entry) => entry['id']), contains('always'));
    expect(
      excludedMatches.map((entry) => entry['id']),
      isNot(contains('harbor')),
    );
  });
}
