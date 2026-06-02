import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:playbook/core/constants/app_constants.dart';
import 'package:playbook/data/datasources/local/database_service.dart';
import 'package:playbook/data/datasources/local/world_book_dao.dart';
import 'package:playbook/data/repositories/world_book_repository_impl.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late WorldBookRepositoryImpl repository;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    repository = WorldBookRepositoryImpl(WorldBookDao());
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
    'imports and exports SillyTavern World Info with advanced metadata',
    () async {
      final importResult = await repository.importWorldBook(
        jsonEncode({
          'name': 'Eldoria',
          'description': 'A city lore book.',
          'entries': {
            '0': {
              'key': ['harbor'],
              'keysecondary': ['moon cipher'],
              'comment': 'Harbor Watch',
              'content': 'The harbor watch trades in coded moon signals.',
              'order': 25,
              'disable': false,
              'probability': 60,
              'useProbability': true,
              'depth': 3,
              'position': 4,
            },
          },
        }),
      );

      expect(importResult.isRight(), isTrue);
      final book = importResult.getOrElse(
        () => throw StateError('missing book'),
      );
      expect(book.name, 'Eldoria');

      final entriesResult = await repository.getEntries(book.id);
      expect(entriesResult.isRight(), isTrue);
      final entries = entriesResult.getOrElse(() => const []);
      expect(entries, hasLength(1));
      expect(entries.single.name, 'Harbor Watch');
      expect(entries.single.keywords, ['harbor', 'moon cipher']);
      expect(entries.single.priority, 25);
      expect(entries.single.metadata['primary_keywords'], ['harbor']);
      expect(entries.single.metadata['secondary_keywords'], ['moon cipher']);
      expect(entries.single.metadata['raw']['depth'], 3);

      final exportResult = await repository.exportWorldBook(book.id);
      expect(exportResult.isRight(), isTrue);
      final exported = jsonDecode(exportResult.getOrElse(() => '{}')) as Map;
      final exportedEntry = (exported['entries'] as Map)['0'] as Map;
      expect(exported['name'], 'Eldoria');
      expect(exportedEntry['key'], ['harbor']);
      expect(exportedEntry['keysecondary'], ['moon cipher']);
      expect(exportedEntry['depth'], 3);
      expect(exportedEntry['probability'], 60);
      expect(exportedEntry['extensions']['playbook']['category'], 'general');
    },
  );
}
