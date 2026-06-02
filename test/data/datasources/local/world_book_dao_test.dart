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

  test('matchEntries supports secondary keywords and any/all logic', () async {
    final now = DateTime(2026, 6, 2, 12).toIso8601String();
    final db = await DatabaseService.database;
    await db.insert('world_books', {
      'id': 'wb1',
      'name': 'City',
      'description': '',
      'created_at': now,
      'updated_at': now,
    });
    await db.insert('world_book_entries', {
      'id': 'secondary',
      'world_book_id': 'wb1',
      'name': 'Harbor Cipher',
      'keywords': jsonEncode(['harbor', 'moon cipher']),
      'content': 'The harbor watch uses the moon cipher.',
      'category': 'location',
      'priority': 10,
      'enabled': 1,
      'metadata': jsonEncode({
        'primary_keywords': ['harbor'],
        'secondary_keywords': ['moon cipher'],
        'selective': true,
      }),
      'created_at': now,
      'updated_at': now,
    });
    await db.insert('world_book_entries', {
      'id': 'all-logic',
      'world_book_id': 'wb1',
      'name': 'Red Door',
      'keywords': jsonEncode(['red', 'door']),
      'content': 'The red door only opens at midnight.',
      'category': 'object',
      'priority': 5,
      'enabled': 1,
      'metadata': jsonEncode({
        'primary_keywords': ['red', 'door'],
        'primary_logic': 'all',
      }),
      'created_at': now,
      'updated_at': now,
    });

    final harborOnly = await dao.matchEntries('wb1', 'Return to the harbor.');
    expect(
      harborOnly.map((entry) => entry['id']),
      isNot(contains('secondary')),
    );

    final harborCipher = await dao.matchEntries(
      'wb1',
      'Return to the harbor and decode the moon cipher.',
    );
    expect(harborCipher.map((entry) => entry['id']), contains('secondary'));

    final redOnly = await dao.matchEntries('wb1', 'The red paint is fresh.');
    expect(redOnly.map((entry) => entry['id']), isNot(contains('all-logic')));

    final redDoor = await dao.matchEntries('wb1', 'The red door is locked.');
    expect(redDoor.map((entry) => entry['id']), contains('all-logic'));
  });

  test(
    'matchEntries respects entry scan depth when chunks are provided',
    () async {
      final now = DateTime(2026, 6, 2, 12, 30).toIso8601String();
      final db = await DatabaseService.database;
      await db.insert('world_books', {
        'id': 'wb1',
        'name': 'City',
        'description': '',
        'created_at': now,
        'updated_at': now,
      });
      await db.insert('world_book_entries', {
        'id': 'depth-one',
        'world_book_id': 'wb1',
        'name': 'Shallow Memory',
        'keywords': jsonEncode(['old clue']),
        'content': 'Only checks the latest message.',
        'category': 'event',
        'priority': 10,
        'enabled': 1,
        'metadata': jsonEncode({'scan_depth': 1}),
        'created_at': now,
        'updated_at': now,
      });
      await db.insert('world_book_entries', {
        'id': 'depth-two',
        'world_book_id': 'wb1',
        'name': 'Deeper Memory',
        'keywords': jsonEncode(['old clue']),
        'content': 'Checks the previous message too.',
        'category': 'event',
        'priority': 5,
        'enabled': 1,
        'metadata': jsonEncode({'scan_depth': 2}),
        'created_at': now,
        'updated_at': now,
      });

      final matches = await dao.matchEntries(
        'wb1',
        'Latest scene is quiet. Earlier, the old clue appeared.',
        scanChunks: const [
          'Latest scene is quiet.',
          'Earlier, the old clue appeared.',
        ],
      );

      expect(matches.map((entry) => entry['id']), contains('depth-two'));
      expect(matches.map((entry) => entry['id']), isNot(contains('depth-one')));
    },
  );

  test(
    'matchEntries supports whole-word, case-sensitive, and probability gates',
    () async {
      final now = DateTime(2026, 6, 2, 13).toIso8601String();
      final db = await DatabaseService.database;
      await db.insert('world_books', {
        'id': 'wb1',
        'name': 'City',
        'description': '',
        'created_at': now,
        'updated_at': now,
      });
      await db.insert('world_book_entries', {
        'id': 'exact-cat',
        'world_book_id': 'wb1',
        'name': 'Cat',
        'keywords': jsonEncode(['Cat']),
        'content': 'The Cat is a named informant.',
        'category': 'character',
        'priority': 10,
        'enabled': 1,
        'metadata': jsonEncode({
          'case_sensitive': true,
          'match_whole_words': true,
        }),
        'created_at': now,
        'updated_at': now,
      });
      await db.insert('world_book_entries', {
        'id': 'probability-zero',
        'world_book_id': 'wb1',
        'name': 'Hidden Harbor',
        'keywords': jsonEncode(['harbor']),
        'content': 'This should be gated out.',
        'category': 'location',
        'priority': 1,
        'enabled': 1,
        'metadata': jsonEncode({'use_probability': true, 'probability': 0}),
        'created_at': now,
        'updated_at': now,
      });

      final substring = await dao.matchEntries(
        'wb1',
        'The catalog is missing.',
      );
      expect(
        substring.map((entry) => entry['id']),
        isNot(contains('exact-cat')),
      );

      final wrongCase = await dao.matchEntries('wb1', 'The cat waits.');
      expect(
        wrongCase.map((entry) => entry['id']),
        isNot(contains('exact-cat')),
      );

      final exact = await dao.matchEntries('wb1', 'The Cat waits.');
      expect(exact.map((entry) => entry['id']), contains('exact-cat'));

      final gated = await dao.matchEntries('wb1', 'Return to the harbor.');
      expect(
        gated.map((entry) => entry['id']),
        isNot(contains('probability-zero')),
      );
    },
  );
}
