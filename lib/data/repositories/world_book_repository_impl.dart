import 'dart:convert';

import 'package:dartz/dartz.dart';
import '../../../core/error/failures.dart';
import '../../../core/utils/id_generator.dart';
import '../../../domain/entities/world_book.dart';
import '../../../domain/repositories/world_book_repository.dart';
import '../datasources/local/world_book_dao.dart';
import '../models/world_book_model.dart';

class WorldBookRepositoryImpl implements WorldBookRepository {
  final WorldBookDao _dao;

  WorldBookRepositoryImpl(this._dao);

  @override
  Future<Either<Failure, List<WorldBook>>> getAllWorldBooks() async {
    try {
      final maps = await _dao.getAll();
      return Right(maps.map(WorldBookModel.fromMap).toList());
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, WorldBook>> getWorldBook(String id) async {
    try {
      final map = await _dao.getById(id);
      if (map == null) {
        return const Left(DatabaseFailure('World book not found'));
      }
      return Right(WorldBookModel.fromMap(map));
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, WorldBook>> createWorldBook(
    WorldBook worldBook,
  ) async {
    try {
      final now = DateTime.now();
      final newBook = WorldBook(
        id: worldBook.id.isEmpty ? IdGenerator.generate() : worldBook.id,
        name: worldBook.name,
        description: worldBook.description,
        createdAt: now,
        updatedAt: now,
      );
      await _dao.insert(WorldBookModel.toMap(newBook));
      return Right(newBook);
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, WorldBook>> updateWorldBook(
    WorldBook worldBook,
  ) async {
    try {
      final updated = WorldBook(
        id: worldBook.id,
        name: worldBook.name,
        description: worldBook.description,
        createdAt: worldBook.createdAt,
        updatedAt: DateTime.now(),
      );
      await _dao.update(worldBook.id, WorldBookModel.toMap(updated));
      return Right(updated);
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, void>> deleteWorldBook(String id) async {
    try {
      await _dao.delete(id);
      return const Right(null);
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, List<WorldBookEntry>>> getEntries(
    String worldBookId,
  ) async {
    try {
      final maps = await _dao.getEntries(worldBookId);
      return Right(maps.map(WorldBookEntryModel.fromMap).toList());
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, WorldBookEntry>> createEntry(
    WorldBookEntry entry,
  ) async {
    try {
      final now = DateTime.now();
      final newEntry = WorldBookEntry(
        id: entry.id.isEmpty ? IdGenerator.generate() : entry.id,
        worldBookId: entry.worldBookId,
        name: entry.name,
        keywords: entry.keywords,
        content: entry.content,
        category: entry.category,
        priority: entry.priority,
        enabled: entry.enabled,
        metadata: entry.metadata,
        createdAt: now,
        updatedAt: now,
      );
      await _dao.insertEntry(WorldBookEntryModel.toMap(newEntry));
      return Right(newEntry);
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, WorldBookEntry>> updateEntry(
    WorldBookEntry entry,
  ) async {
    try {
      final updated = WorldBookEntry(
        id: entry.id,
        worldBookId: entry.worldBookId,
        name: entry.name,
        keywords: entry.keywords,
        content: entry.content,
        category: entry.category,
        priority: entry.priority,
        enabled: entry.enabled,
        metadata: entry.metadata,
        createdAt: entry.createdAt,
        updatedAt: DateTime.now(),
      );
      await _dao.updateEntry(entry.id, WorldBookEntryModel.toMap(updated));
      return Right(updated);
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, void>> deleteEntry(String entryId) async {
    try {
      await _dao.deleteEntry(entryId);
      return const Right(null);
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, List<WorldBookEntry>>> matchEntries(
    String worldBookId,
    String text,
  ) async {
    try {
      final maps = await _dao.matchEntries(worldBookId, text);
      return Right(maps.map(WorldBookEntryModel.fromMap).toList());
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, String>> exportWorldBook(String id) async {
    try {
      final bookMap = await _dao.getById(id);
      if (bookMap == null) {
        return const Left(DatabaseFailure('World book not found'));
      }

      final book = WorldBookModel.fromMap(bookMap);
      final entries = (await _dao.getEntries(
        id,
      )).map(WorldBookEntryModel.fromMap).toList();
      final payload = _toSillyTavernWorldInfo(book, entries);

      return Right(const JsonEncoder.withIndent('  ').convert(payload));
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, WorldBook>> importWorldBook(String jsonContent) async {
    try {
      final decoded = jsonDecode(jsonContent);
      if (decoded is! Map<String, dynamic>) {
        return const Left(ValidationFailure('Invalid world book JSON'));
      }

      final parsed = _parseWorldBookPayload(decoded);
      final sourceBook = parsed.book;
      final sourceEntries = parsed.entries;

      final now = DateTime.now();
      final importedBook = WorldBook(
        id: IdGenerator.generate(),
        name: sourceBook.name,
        description: sourceBook.description,
        createdAt: now,
        updatedAt: now,
      );

      await _dao.insert(WorldBookModel.toMap(importedBook));
      for (final sourceEntry in sourceEntries) {
        final importedEntry = WorldBookEntry(
          id: IdGenerator.generate(),
          worldBookId: importedBook.id,
          name: sourceEntry.name,
          keywords: sourceEntry.keywords,
          content: sourceEntry.content,
          category: sourceEntry.category,
          priority: sourceEntry.priority,
          enabled: sourceEntry.enabled,
          metadata: sourceEntry.metadata,
          createdAt: now,
          updatedAt: now,
        );
        await _dao.insertEntry(WorldBookEntryModel.toMap(importedEntry));
      }

      return Right(importedBook);
    } catch (e) {
      return Left(ValidationFailure('Invalid world book JSON: $e'));
    }
  }

  _ParsedWorldBook _parseWorldBookPayload(Map<String, dynamic> decoded) {
    final sourceBookMap = decoded['world_book'] ?? decoded['worldBook'];
    if (sourceBookMap is Map) {
      final sourceBook = WorldBookModel.fromMap(
        Map<String, dynamic>.from(sourceBookMap),
      );
      final rawEntries =
          decoded['entries'] ?? decoded['world_book_entries'] ?? const [];
      if (rawEntries is! List) {
        throw const FormatException('Playbook entries must be a list');
      }

      final sourceEntries = rawEntries
          .map(
            (entry) => WorldBookEntryModel.fromMap(
              Map<String, dynamic>.from(entry as Map),
            ),
          )
          .toList();
      return _ParsedWorldBook(book: sourceBook, entries: sourceEntries);
    }

    return _parseSillyTavernWorldInfo(decoded);
  }

  _ParsedWorldBook _parseSillyTavernWorldInfo(Map<String, dynamic> decoded) {
    final now = DateTime.now();
    final name =
        _readString(decoded, const ['name', 'title']) ??
        _readNestedString(decoded, const ['world_info', 'name']) ??
        'Imported World Info';
    final description =
        _readString(decoded, const ['description']) ??
        _readNestedString(decoded, const ['world_info', 'description']) ??
        'Imported from SillyTavern World Info.';

    final rawEntries = decoded['entries'];
    final iterableEntries = rawEntries is Map
        ? rawEntries.values.toList()
        : rawEntries is List
        ? rawEntries
        : const [];
    if (iterableEntries.isEmpty) {
      throw const FormatException('SillyTavern World Info has no entries');
    }

    final entries = <WorldBookEntry>[];
    for (var i = 0; i < iterableEntries.length; i++) {
      final raw = iterableEntries[i];
      if (raw is! Map) continue;
      final entryMap = Map<String, dynamic>.from(raw);
      final content = _readString(entryMap, const ['content']) ?? '';
      if (content.trim().isEmpty) continue;

      final primaryKeywords = _readStringList(
        entryMap['key'] ?? entryMap['keys'] ?? entryMap['keywords'],
      );
      final secondaryKeywords = _readStringList(
        entryMap['keysecondary'] ??
            entryMap['key_secondary'] ??
            entryMap['secondary_keys'],
      );
      final keywords = [
        ...primaryKeywords,
        ...secondaryKeywords.where((item) => !primaryKeywords.contains(item)),
      ];

      entries.add(
        WorldBookEntry(
          id: _readString(entryMap, const ['id', 'uid']) ?? '',
          worldBookId: '',
          name:
              _readString(entryMap, const ['comment', 'name']) ??
              'Entry ${i + 1}',
          keywords: keywords.isEmpty ? ['always'] : keywords,
          content: content,
          category:
              _readString(entryMap, const ['category', 'group']) ?? 'general',
          priority: _readInt(entryMap['order'] ?? entryMap['priority']),
          enabled:
              entryMap['disable'] != true &&
              entryMap['enabled'] != false &&
              entryMap['enabled'] != 0,
          metadata: {
            'source_format': 'sillytavern_world_info',
            'primary_keywords': primaryKeywords,
            'secondary_keywords': secondaryKeywords,
            'raw': entryMap,
          },
          createdAt: now,
          updatedAt: now,
        ),
      );
    }

    if (entries.isEmpty) {
      throw const FormatException('SillyTavern World Info has no usable entry');
    }

    return _ParsedWorldBook(
      book: WorldBook(
        id: '',
        name: name,
        description: description,
        createdAt: now,
        updatedAt: now,
      ),
      entries: entries,
    );
  }

  Map<String, dynamic> _toSillyTavernWorldInfo(
    WorldBook book,
    List<WorldBookEntry> entries,
  ) {
    final entryPayload = <String, dynamic>{};
    for (var i = 0; i < entries.length; i++) {
      final entry = entries[i];
      final metadata = entry.metadata;
      final primaryKeywords =
          _readStringList(metadata['primary_keywords']).isNotEmpty
          ? _readStringList(metadata['primary_keywords'])
          : entry.keywords;
      final secondaryKeywords = _readStringList(metadata['secondary_keywords']);
      final raw = metadata['raw'] is Map
          ? Map<String, dynamic>.from(metadata['raw'] as Map)
          : const <String, dynamic>{};

      entryPayload['$i'] = {
        ...raw,
        'uid': _readInt(raw['uid'], fallback: i),
        'key': primaryKeywords,
        'keysecondary': secondaryKeywords,
        'comment': entry.name,
        'content': entry.content,
        'constant': raw['constant'] ?? _hasAlwaysKeyword(entry.keywords),
        'selective': raw['selective'] ?? !_hasAlwaysKeyword(entry.keywords),
        'order': entry.priority,
        'disable': !entry.enabled,
        'position': raw['position'] ?? 0,
        'probability': raw['probability'] ?? 100,
        'useProbability': raw['useProbability'] ?? false,
        'depth': raw['depth'] ?? 4,
        'group':
            raw['group'] ?? (entry.category == 'general' ? '' : entry.category),
        'extensions': {
          ...(raw['extensions'] is Map
              ? Map<String, dynamic>.from(raw['extensions'] as Map)
              : const <String, dynamic>{}),
          'playbook': {
            'id': entry.id,
            'category': entry.category,
            'metadata': metadata,
          },
        },
      };
    }

    return {
      'name': book.name,
      'description': book.description ?? '',
      'entries': entryPayload,
      'extensions': {
        'playbook': {
          'type': 'playbook_world_book',
          'version': 2,
          'id': book.id,
          'exported_at': DateTime.now().toIso8601String(),
        },
      },
    };
  }

  String? _readString(Map<String, dynamic> source, List<String> keys) {
    for (final key in keys) {
      final value = source[key];
      if (value is String && value.trim().isNotEmpty) {
        return value.trim();
      }
      if (value is num) return value.toString();
    }
    return null;
  }

  String? _readNestedString(Map<String, dynamic> source, List<String> path) {
    Object? current = source;
    for (final key in path) {
      if (current is! Map) return null;
      current = current[key];
    }
    return current is String && current.trim().isNotEmpty
        ? current.trim()
        : null;
  }

  List<String> _readStringList(Object? value) {
    if (value is List) {
      return value
          .map((item) => item.toString().trim())
          .where((item) => item.isNotEmpty)
          .toList();
    }
    if (value is String && value.trim().isNotEmpty) {
      return value
          .split(',')
          .map((item) => item.trim())
          .where((item) => item.isNotEmpty)
          .toList();
    }
    return const [];
  }

  int _readInt(Object? value, {int fallback = 0}) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? fallback;
    return fallback;
  }

  bool _hasAlwaysKeyword(List<String> keywords) {
    return keywords.any((keyword) {
      final normalized = keyword.toLowerCase().trim();
      return normalized == '*' ||
          normalized == 'always' ||
          normalized == 'always-on' ||
          normalized == 'always_on';
    });
  }
}

class _ParsedWorldBook {
  final WorldBook book;
  final List<WorldBookEntry> entries;

  const _ParsedWorldBook({required this.book, required this.entries});
}
