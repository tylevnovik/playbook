import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:playbook/data/datasources/local/world_book_dao.dart';
import 'package:playbook/data/repositories/world_book_repository_impl.dart';

import '../../helpers/database_test_utils.dart';

void main() {
  late TestDatabaseScope testDatabase;
  late WorldBookRepositoryImpl repository;

  setUpAll(() async {
    testDatabase = await TestDatabaseScope.create('world_book_repository');
  });

  tearDownAll(() async {
    await testDatabase.dispose();
  });

  setUp(() async {
    repository = WorldBookRepositoryImpl(WorldBookDao());
    await testDatabase.reset();
  });

  tearDown(() async {
    await testDatabase.reset();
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
              'selective': true,
              'selectiveLogic': 'all',
              'case_sensitive': true,
              'matchWholeWords': true,
              'probability': 60,
              'useProbability': true,
              'depth': 3,
              'position': 4,
              'delay': 2,
              'cooldown': 5,
              'sticky': 6,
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
      expect(entries.single.metadata['selective'], isTrue);
      expect(entries.single.metadata['secondary_logic'], 'all');
      expect(entries.single.metadata['case_sensitive'], isTrue);
      expect(entries.single.metadata['match_whole_words'], isTrue);
      expect(entries.single.metadata['use_probability'], isTrue);
      expect(entries.single.metadata['probability'], 60);
      expect(entries.single.metadata['delay'], 2);
      expect(entries.single.metadata['cooldown'], 5);
      expect(entries.single.metadata['sticky'], 6);
      expect(entries.single.metadata['raw']['depth'], 3);

      final exportResult = await repository.exportWorldBook(book.id);
      expect(exportResult.isRight(), isTrue);
      final exported = jsonDecode(exportResult.getOrElse(() => '{}')) as Map;
      final exportedEntry = (exported['entries'] as Map)['0'] as Map;
      expect(exported['name'], 'Eldoria');
      expect(exportedEntry['key'], ['harbor']);
      expect(exportedEntry['keysecondary'], ['moon cipher']);
      expect(exportedEntry['selective'], isTrue);
      expect(exportedEntry['selectiveLogic'], 'all');
      expect(exportedEntry['case_sensitive'], isTrue);
      expect(exportedEntry['matchWholeWords'], isTrue);
      expect(exportedEntry['depth'], 3);
      expect(exportedEntry['probability'], 60);
      expect(exportedEntry['useProbability'], isTrue);
      expect(exportedEntry['delay'], 2);
      expect(exportedEntry['cooldown'], 5);
      expect(exportedEntry['sticky'], 6);
      expect(exportedEntry['extensions']['playbook']['category'], 'general');
    },
  );
}
