import 'dart:convert';

import 'database_service.dart';

class WorldBookDao {
  Future<List<Map<String, dynamic>>> getAll() async {
    final db = await DatabaseService.database;
    return await db.query('world_books', orderBy: 'name ASC');
  }

  Future<Map<String, dynamic>?> getById(String id) async {
    final db = await DatabaseService.database;
    final results = await db.query(
      'world_books',
      where: 'id = ?',
      whereArgs: [id],
    );
    return results.isNotEmpty ? results.first : null;
  }

  Future<void> insert(Map<String, dynamic> data) async {
    final db = await DatabaseService.database;
    await db.insert('world_books', data);
  }

  Future<void> update(String id, Map<String, dynamic> data) async {
    final db = await DatabaseService.database;
    await db.update('world_books', data, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> delete(String id) async {
    final db = await DatabaseService.database;
    await db.delete('world_books', where: 'id = ?', whereArgs: [id]);
  }

  // Entries
  Future<List<Map<String, dynamic>>> getEntries(String worldBookId) async {
    final db = await DatabaseService.database;
    return await db.query(
      'world_book_entries',
      where: 'world_book_id = ?',
      whereArgs: [worldBookId],
      orderBy: 'priority DESC',
    );
  }

  Future<void> insertEntry(Map<String, dynamic> data) async {
    final db = await DatabaseService.database;
    await db.insert('world_book_entries', data);
  }

  Future<void> updateEntry(String id, Map<String, dynamic> data) async {
    final db = await DatabaseService.database;
    await db.update(
      'world_book_entries',
      data,
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteEntry(String id) async {
    final db = await DatabaseService.database;
    await db.delete('world_book_entries', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Map<String, dynamic>>> matchEntries(
    String worldBookId,
    String text,
  ) async {
    final db = await DatabaseService.database;
    final entries = await db.query(
      'world_book_entries',
      where: 'world_book_id = ? AND enabled = 1',
      whereArgs: [worldBookId],
    );

    final normalizedText = text.toLowerCase();
    final scored = <({Map<String, dynamic> entry, int score})>[];

    for (final entry in entries) {
      final keywords = _decodeKeywords(entry['keywords'] as String);
      final hasExcludedKeyword = keywords.any((keyword) {
        final normalizedKeyword = keyword.toLowerCase().trim();
        if (!_isExclusionKeyword(normalizedKeyword)) return false;
        final exclusion = normalizedKeyword.substring(1).trim();
        return exclusion.isNotEmpty &&
            _countMatches(normalizedText, exclusion) > 0;
      });
      if (hasExcludedKeyword) continue;

      var score = 0;
      for (final keyword in keywords) {
        final normalizedKeyword = keyword.toLowerCase();
        if (_isExclusionKeyword(normalizedKeyword)) continue;
        if (_isAlwaysOnKeyword(normalizedKeyword)) {
          score += 1000;
          continue;
        }
        if (normalizedKeyword.isEmpty) continue;
        final matches = _countMatches(normalizedText, normalizedKeyword);
        score += matches * (normalizedKeyword.length >= 4 ? 2 : 1);
      }
      if (score > 0) {
        scored.add((entry: entry, score: score));
      }
    }

    scored.sort((a, b) {
      final scoreCompare = b.score.compareTo(a.score);
      if (scoreCompare != 0) return scoreCompare;
      final aPriority = a.entry['priority'] as int? ?? 0;
      final bPriority = b.entry['priority'] as int? ?? 0;
      return bPriority.compareTo(aPriority);
    });

    return scored.map((item) => item.entry).toList();
  }

  List<String> _decodeKeywords(String encoded) {
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is List) {
        return decoded
            .whereType<String>()
            .map((keyword) => keyword.trim())
            .where((keyword) => keyword.isNotEmpty)
            .toList();
      }
    } catch (_) {}

    return encoded
        .split(',')
        .map((keyword) => keyword.trim())
        .where((keyword) => keyword.isNotEmpty)
        .toList();
  }

  bool _isAlwaysOnKeyword(String keyword) {
    return keyword == '*' ||
        keyword == 'always' ||
        keyword == 'always-on' ||
        keyword == 'always_on';
  }

  bool _isExclusionKeyword(String keyword) {
    return keyword.startsWith('!') || keyword.startsWith('-');
  }

  int _countMatches(String normalizedText, String normalizedKeyword) {
    return RegExp(
      RegExp.escape(normalizedKeyword),
      caseSensitive: false,
    ).allMatches(normalizedText).length;
  }
}
