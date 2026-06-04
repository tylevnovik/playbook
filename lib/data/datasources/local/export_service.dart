import 'dart:convert';
import 'package:injectable/injectable.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import '../../../core/constants/app_constants.dart';
import 'database_service.dart';

@lazySingleton
class ExportService {
  static const _databaseTables = [
    'characters',
    'world_books',
    'world_book_entries',
    'chats',
    'messages',
    'chat_characters',
    'chat_world_books',
    'character_world_books',
    'story_states',
    'settings',
  ];

  static const _deleteOrder = [
    'messages',
    'story_states',
    'chat_characters',
    'chat_world_books',
    'character_world_books',
    'world_book_entries',
    'chats',
    'characters',
    'world_books',
    'settings',
  ];

  static const _insertOrder = [
    'world_books',
    'characters',
    'chats',
    'world_book_entries',
    'character_world_books',
    'chat_characters',
    'chat_world_books',
    'story_states',
    'messages',
    'settings',
  ];

  static const _preferenceKeys = [
    AppConstants.keyThemeMode,
    AppConstants.keyLanguage,
    AppConstants.keyPrimaryColor,
    AppConstants.keyUsername,
    AppConstants.keyUserDescription,
    AppConstants.keyPersonas,
    AppConstants.keyDefaultPersonaId,
    AppConstants.keyDefaultProvider,
    AppConstants.keyProviderProfiles,
    AppConstants.keyDefaultProviderProfileId,
    AppConstants.keySamplerPresets,
    AppConstants.keyPromptPresets,
    AppConstants.keyDefaultPromptPresetId,
    AppConstants.keyQuickReplies,
    AppConstants.keyTextReplacementRules,
    AppConstants.keyMediaAssets,
    AppConstants.keyChatVisualSettings,
    AppConstants.keyModelCatalogSnapshots,
    AppConstants.keyOpenaiApiKey,
    AppConstants.keyOpenaiBaseUrl,
    AppConstants.keyOpenaiModel,
    AppConstants.keyAnthropicApiKey,
    AppConstants.keyAnthropicBaseUrl,
    AppConstants.keyAnthropicModel,
    AppConstants.keyGeminiApiKey,
    AppConstants.keyGeminiBaseUrl,
    AppConstants.keyGeminiModel,
    AppConstants.keyMimoApiKey,
    AppConstants.keyMimoBaseUrl,
    AppConstants.keyMimoModel,
    AppConstants.keyTokenPlanApiKey,
    AppConstants.keyTokenPlanBaseUrl,
    AppConstants.keyTokenPlanModel,
    AppConstants.keyDeepseekApiKey,
    AppConstants.keyDeepseekBaseUrl,
    AppConstants.keyDeepseekModel,
  ];

  Future<String> exportBackup() async {
    final db = await DatabaseService.database;
    final preferences = await _exportPreferences();
    final tables = <String, List<Map<String, dynamic>>>{};

    for (final table in _databaseTables) {
      tables[table] = await db.query(table);
    }

    final backup = {
      'version': 2,
      'exported_at': DateTime.now().toIso8601String(),
      'preferences': preferences,
      ...tables,
    };

    return const JsonEncoder.withIndent('  ').convert(backup);
  }

  Future<String> exportSettingsSnapshot() async {
    final snapshot = {
      'type': 'playbook_settings_snapshot',
      'version': 1,
      'exported_at': DateTime.now().toIso8601String(),
      'preferences': await _exportPreferences(),
    };

    return const JsonEncoder.withIndent('  ').convert(snapshot);
  }

  Future<void> importBackup(String jsonContent) async {
    final decoded = jsonDecode(jsonContent);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException(
        'Invalid backup file format: root must be an object',
      );
    }
    final backup = decoded;

    if (!backup.containsKey('version')) {
      throw const FormatException(
        'Invalid backup file format: missing version',
      );
    }

    final db = await DatabaseService.database;

    await db.transaction((txn) async {
      for (final table in _deleteOrder) {
        await txn.delete(table);
      }

      for (final table in _insertOrder) {
        final rows = backup[table];
        if (rows is List) {
          for (final row in rows) {
            await txn.insert(
              table,
              Map<String, dynamic>.from(row as Map),
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }
        }
      }
    });

    final preferences = backup['preferences'] ?? backup['shared_preferences'];
    if (preferences is Map) {
      await _importPreferences(Map<String, dynamic>.from(preferences));
    }
  }

  Future<void> importSettingsSnapshot(String jsonContent) async {
    final decoded = jsonDecode(jsonContent);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException(
        'Invalid settings snapshot format: root must be an object',
      );
    }
    if (decoded['type'] != 'playbook_settings_snapshot') {
      throw const FormatException(
        'Invalid settings snapshot format: unsupported type',
      );
    }
    final preferences = decoded['preferences'];
    if (preferences is! Map) {
      throw const FormatException(
        'Invalid settings snapshot format: missing preferences',
      );
    }
    await _importPreferences(Map<String, dynamic>.from(preferences));
  }

  Future<void> clearAllData() async {
    final db = await DatabaseService.database;
    await db.transaction((txn) async {
      for (final table in _deleteOrder) {
        await txn.delete(table);
      }
    });
    final prefs = await SharedPreferences.getInstance();
    for (final key in _preferenceKeys) {
      await prefs.remove(key);
    }
  }

  Future<Map<String, Object?>> _exportPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    final values = <String, Object?>{};
    for (final key in _preferenceKeys) {
      final value = prefs.get(key);
      if (value != null) {
        values[key] = value;
      }
    }
    return values;
  }

  Future<void> _importPreferences(Map<String, dynamic> values) async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in _preferenceKeys) {
      await prefs.remove(key);
    }
    for (final entry in values.entries) {
      if (!_preferenceKeys.contains(entry.key)) continue;
      final value = entry.value;
      if (value is String) {
        await prefs.setString(entry.key, value);
      } else if (value is bool) {
        await prefs.setBool(entry.key, value);
      } else if (value is int) {
        await prefs.setInt(entry.key, value);
      } else if (value is double) {
        await prefs.setDouble(entry.key, value);
      } else if (value is List) {
        await prefs.setStringList(entry.key, value.cast<String>());
      }
    }
  }
}
