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
    String text, {
    List<String> scanChunks = const [],
  }) async {
    final db = await DatabaseService.database;
    final entries = await db.query(
      'world_book_entries',
      where: 'world_book_id = ? AND enabled = 1',
      whereArgs: [worldBookId],
    );

    final scored = <({Map<String, dynamic> entry, int score})>[];

    for (final entry in entries) {
      final trigger = _EntryTrigger.fromEntry(entry);
      final triggerText = _scanTextForTrigger(trigger, text, scanChunks);
      if (!_passesProbability(trigger, entry, triggerText)) continue;

      final hasExcludedKeyword = trigger.allKeywords.any((keyword) {
        if (!_isExclusionKeyword(keyword)) return false;
        final exclusion = keyword.substring(1).trim();
        return exclusion.isNotEmpty &&
            _countMatches(triggerText, exclusion, trigger) > 0;
      });
      if (hasExcludedKeyword) continue;

      var score = trigger.constant ? 1000 : 0;
      final primary = _scoreKeywords(
        triggerText,
        trigger.primaryKeywords,
        trigger.primaryLogic,
        trigger,
      );
      if (primary.hasAlwaysKeyword) {
        score += 1000;
      } else if (!trigger.constant && !primary.isSatisfied) {
        continue;
      } else {
        score += primary.score;
      }

      if (trigger.selective && trigger.secondaryKeywords.isNotEmpty) {
        final secondary = _scoreKeywords(
          triggerText,
          trigger.secondaryKeywords,
          trigger.secondaryLogic,
          trigger,
        );
        if (!secondary.isSatisfied) continue;
        score += secondary.score;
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

  String _scanTextForTrigger(
    _EntryTrigger trigger,
    String fallbackText,
    List<String> scanChunks,
  ) {
    if (scanChunks.isEmpty || trigger.scanDepth <= 0) {
      return fallbackText;
    }
    return scanChunks.take(trigger.scanDepth).join(' ');
  }

  bool _isAlwaysOnKeyword(String keyword) {
    final normalized = keyword.toLowerCase().trim();
    return normalized == '*' ||
        normalized == 'always' ||
        normalized == 'always-on' ||
        normalized == 'always_on';
  }

  bool _isExclusionKeyword(String keyword) {
    final normalized = keyword.trim();
    return normalized.startsWith('!') || normalized.startsWith('-');
  }

  _KeywordScore _scoreKeywords(
    String text,
    List<String> keywords,
    _KeywordLogic logic,
    _EntryTrigger trigger,
  ) {
    final activeKeywords = keywords
        .map((keyword) => keyword.trim())
        .where((keyword) => keyword.isNotEmpty)
        .where((keyword) => !_isExclusionKeyword(keyword))
        .toList();
    if (activeKeywords.isEmpty) {
      return const _KeywordScore(score: 0, isSatisfied: false);
    }

    var score = 0;
    var matchedCount = 0;
    var hasAlwaysKeyword = false;
    for (final keyword in activeKeywords) {
      if (_isAlwaysOnKeyword(keyword)) {
        hasAlwaysKeyword = true;
        matchedCount += 1;
        score += 1000;
        continue;
      }

      final matches = _countMatches(text, keyword, trigger);
      if (matches <= 0) continue;
      matchedCount += 1;
      score += matches * (keyword.length >= 4 ? 2 : 1);
    }

    final isSatisfied = logic == _KeywordLogic.all
        ? matchedCount == activeKeywords.length
        : matchedCount > 0;
    return _KeywordScore(
      score: score,
      isSatisfied: isSatisfied,
      hasAlwaysKeyword: hasAlwaysKeyword,
    );
  }

  int _countMatches(String text, String keyword, _EntryTrigger trigger) {
    final source = trigger.caseSensitive ? text : text.toLowerCase();
    final needle = trigger.caseSensitive ? keyword : keyword.toLowerCase();
    if (needle.trim().isEmpty) return 0;

    final escaped = RegExp.escape(needle.trim());
    final pattern = trigger.matchWholeWords
        ? RegExp(
            '(^|[^A-Za-z0-9_])$escaped(?=\$|[^A-Za-z0-9_])',
            caseSensitive: trigger.caseSensitive,
          )
        : RegExp(escaped, caseSensitive: trigger.caseSensitive);
    return pattern.allMatches(source).length;
  }

  bool _passesProbability(
    _EntryTrigger trigger,
    Map<String, dynamic> entry,
    String text,
  ) {
    if (!trigger.useProbability) return true;
    if (trigger.probability >= 100) return true;
    if (trigger.probability <= 0) return false;

    var hash = 0;
    final seed = '${entry['id'] ?? ''}|$text';
    for (final codeUnit in seed.codeUnits) {
      hash = (hash * 31 + codeUnit) & 0x7fffffff;
    }
    return hash % 100 < trigger.probability;
  }
}

enum _KeywordLogic { any, all }

class _KeywordScore {
  final int score;
  final bool isSatisfied;
  final bool hasAlwaysKeyword;

  const _KeywordScore({
    required this.score,
    required this.isSatisfied,
    this.hasAlwaysKeyword = false,
  });
}

class _EntryTrigger {
  final List<String> primaryKeywords;
  final List<String> secondaryKeywords;
  final bool constant;
  final bool selective;
  final _KeywordLogic primaryLogic;
  final _KeywordLogic secondaryLogic;
  final bool caseSensitive;
  final bool matchWholeWords;
  final bool useProbability;
  final int probability;
  final int scanDepth;

  const _EntryTrigger({
    required this.primaryKeywords,
    required this.secondaryKeywords,
    required this.constant,
    required this.selective,
    required this.primaryLogic,
    required this.secondaryLogic,
    required this.caseSensitive,
    required this.matchWholeWords,
    required this.useProbability,
    required this.probability,
    required this.scanDepth,
  });

  List<String> get allKeywords => [...primaryKeywords, ...secondaryKeywords];

  factory _EntryTrigger.fromEntry(Map<String, dynamic> entry) {
    final metadata = _decodeMetadata(entry['metadata']);
    final keywords = _decodeKeywordSource(entry['keywords']);
    final primaryKeywords =
        _readStringList(metadata, const [
          'primary_keywords',
          'primaryKeywords',
          'key',
          'keys',
        ]).isNotEmpty
        ? _readStringList(metadata, const [
            'primary_keywords',
            'primaryKeywords',
            'key',
            'keys',
          ])
        : keywords;
    final secondaryKeywords = _readStringList(metadata, const [
      'secondary_keywords',
      'secondaryKeywords',
      'keysecondary',
      'key_secondary',
      'secondary_keys',
    ]);

    final constant =
        _readBool(metadata, const ['constant', 'always_on', 'alwaysOn']) ??
        primaryKeywords.any(_isAlwaysKeywordValue);
    final selective =
        _readBool(metadata, const ['selective']) ??
        secondaryKeywords.isNotEmpty;

    return _EntryTrigger(
      primaryKeywords: primaryKeywords,
      secondaryKeywords: secondaryKeywords,
      constant: constant,
      selective: selective,
      primaryLogic: _readLogic(metadata, const [
        'primary_logic',
        'primaryLogic',
        'logic',
      ]),
      secondaryLogic: _readLogic(metadata, const [
        'secondary_logic',
        'secondaryLogic',
        'selectiveLogic',
      ]),
      caseSensitive:
          _readBool(metadata, const ['case_sensitive', 'caseSensitive']) ??
          false,
      matchWholeWords:
          _readBool(metadata, const [
            'match_whole_words',
            'matchWholeWords',
            'whole_word',
          ]) ??
          false,
      useProbability:
          _readBool(metadata, const ['use_probability', 'useProbability']) ??
          false,
      probability: _readInt(metadata, const [
        'probability',
      ], fallback: 100).clamp(0, 100).toInt(),
      scanDepth: _readInt(metadata, const [
        'scan_depth',
        'scanDepth',
        'depth',
      ], fallback: 12).clamp(0, 200).toInt(),
    );
  }

  static Map<String, dynamic> _decodeMetadata(Object? encoded) {
    if (encoded is! String || encoded.trim().isEmpty) return const {};
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is Map) {
        final metadata = Map<String, dynamic>.from(decoded);
        final raw = metadata['raw'];
        if (raw is Map) {
          return {...Map<String, dynamic>.from(raw), ...metadata};
        }
        return metadata;
      }
    } catch (_) {}
    return const {};
  }

  static List<String> _decodeKeywordSource(Object? encoded) {
    if (encoded is! String) return const [];
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is List) {
        return decoded
            .map((keyword) => keyword.toString().trim())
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

  static List<String> _readStringList(
    Map<String, dynamic> metadata,
    List<String> keys,
  ) {
    for (final key in keys) {
      final value = metadata[key];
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
    }
    return const [];
  }

  static bool? _readBool(Map<String, dynamic> metadata, List<String> keys) {
    for (final key in keys) {
      final value = metadata[key];
      if (value is bool) return value;
      if (value is num) return value != 0;
      if (value is String) {
        final normalized = value.toLowerCase().trim();
        if (['true', '1', 'yes', 'on'].contains(normalized)) return true;
        if (['false', '0', 'no', 'off'].contains(normalized)) return false;
      }
    }
    return null;
  }

  static int _readInt(
    Map<String, dynamic> metadata,
    List<String> keys, {
    required int fallback,
  }) {
    for (final key in keys) {
      final value = metadata[key];
      if (value is int) return value;
      if (value is num) return value.toInt();
      if (value is String) {
        final parsed = int.tryParse(value);
        if (parsed != null) return parsed;
      }
    }
    return fallback;
  }

  static _KeywordLogic _readLogic(
    Map<String, dynamic> metadata,
    List<String> keys,
  ) {
    for (final key in keys) {
      final value = metadata[key];
      if (value is num) {
        return value == 1 ? _KeywordLogic.all : _KeywordLogic.any;
      }
      if (value is String) {
        final normalized = value.toLowerCase().trim();
        if (normalized.contains('all') || normalized == 'and') {
          return _KeywordLogic.all;
        }
        if (normalized.contains('any') || normalized == 'or') {
          return _KeywordLogic.any;
        }
      }
    }
    return _KeywordLogic.any;
  }

  static bool _isAlwaysKeywordValue(String keyword) {
    final normalized = keyword.toLowerCase().trim();
    return normalized == '*' ||
        normalized == 'always' ||
        normalized == 'always-on' ||
        normalized == 'always_on';
  }
}
