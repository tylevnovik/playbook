import 'dart:convert';
import '../../domain/entities/character.dart';

class CharacterModel {
  static Character fromMap(Map<String, dynamic> map) {
    return Character(
      id: map['id'] as String,
      name: map['name'] as String,
      avatarPath: map['avatar_path'] as String?,
      description: map['description'] as String,
      greeting: map['greeting'] as String,
      exampleMessages: map['example_messages'] as String?,
      systemPrompt: map['system_prompt'] as String?,
      tags: List<String>.from(jsonDecode(map['tags'] as String? ?? '[]')),
      worldBookIds: map['world_book_ids'] != null
          ? List<String>.from(map['world_book_ids'] as List)
          : [],
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      lastChattedAt: map['last_chatted_at'] != null
          ? DateTime.parse(map['last_chatted_at'] as String)
          : null,
    );
  }

  static Map<String, dynamic> toMap(Character character) {
    return {
      'id': character.id,
      'name': character.name,
      'avatar_path': character.avatarPath,
      'description': character.description,
      'greeting': character.greeting,
      'example_messages': character.exampleMessages,
      'system_prompt': character.systemPrompt,
      'tags': jsonEncode(character.tags),
      'world_book_ids': character.worldBookIds,
      'created_at': character.createdAt.toIso8601String(),
      'updated_at': character.updatedAt.toIso8601String(),
      'last_chatted_at': character.lastChattedAt?.toIso8601String(),
    };
  }

  static String toJson(Character character) {
    return const JsonEncoder.withIndent(
      '  ',
    ).convert(toCharacterCardV2(character));
  }

  static String toPlaybookJson(Character character) {
    return const JsonEncoder.withIndent('  ').convert(toMap(character));
  }

  static Map<String, dynamic> toCharacterCardV2(Character character) {
    return {
      'spec': 'chara_card_v2',
      'spec_version': '2.0',
      'data': {
        'name': character.name,
        'description': character.description,
        'personality': '',
        'scenario': '',
        'first_mes': character.greeting,
        'mes_example': character.exampleMessages ?? '',
        'creator_notes': 'Exported from Playbook.',
        'system_prompt': character.systemPrompt ?? '',
        'post_history_instructions': character.systemPrompt ?? '',
        'alternate_greetings': const [],
        'tags': character.tags,
        'creator': 'Playbook',
        'character_version': '1.0',
        'extensions': {
          'playbook': {
            'id': character.id,
            'avatar_path': character.avatarPath,
            'world_book_ids': character.worldBookIds,
            'created_at': character.createdAt.toIso8601String(),
            'updated_at': character.updatedAt.toIso8601String(),
          },
        },
      },
    };
  }

  static Character fromJson(String json) {
    final decoded = jsonDecode(json);
    if (decoded is! Map) {
      throw const FormatException('Character JSON must be an object');
    }

    final root = Map<String, dynamic>.from(decoded);
    if (root.containsKey('created_at') && root.containsKey('updated_at')) {
      return fromMap(root);
    }

    final data = root['data'] is Map
        ? Map<String, dynamic>.from(root['data'] as Map)
        : root;
    return _fromCharacterCard(data);
  }

  static Character fromPngBytes(List<int> bytes) {
    final jsonContent = extractJsonFromPngBytes(bytes);
    final character = fromJson(jsonContent);
    final avatarDataUri = 'data:image/png;base64,${base64Encode(bytes)}';
    return Character(
      id: character.id,
      name: character.name,
      avatarPath: avatarDataUri,
      description: character.description,
      greeting: character.greeting,
      exampleMessages: character.exampleMessages,
      systemPrompt: character.systemPrompt,
      tags: character.tags,
      worldBookIds: character.worldBookIds,
      createdAt: character.createdAt,
      updatedAt: character.updatedAt,
      lastChattedAt: character.lastChattedAt,
    );
  }

  static String extractJsonFromPngBytes(List<int> bytes) {
    const signature = [137, 80, 78, 71, 13, 10, 26, 10];
    if (bytes.length < signature.length) {
      throw const FormatException('PNG character card is too small');
    }
    for (var i = 0; i < signature.length; i++) {
      if (bytes[i] != signature[i]) {
        throw const FormatException('File is not a PNG character card');
      }
    }

    var offset = signature.length;
    while (offset + 12 <= bytes.length) {
      final length = _readUint32(bytes, offset);
      final typeStart = offset + 4;
      final dataStart = offset + 8;
      final dataEnd = dataStart + length;
      if (dataEnd + 4 > bytes.length) break;

      final type = ascii.decode(bytes.sublist(typeStart, typeStart + 4));
      final data = bytes.sublist(dataStart, dataEnd);
      if (type == 'tEXt') {
        final decoded = _readPngTextChunk(data);
        if (decoded != null) return decoded;
      } else if (type == 'iTXt') {
        final decoded = _readPngInternationalTextChunk(data);
        if (decoded != null) return decoded;
      }

      offset = dataEnd + 4;
    }

    throw const FormatException('PNG does not contain SillyTavern chara data');
  }

  static Character _fromCharacterCard(Map<String, dynamic> data) {
    final now = DateTime.now();
    final name = _readString(data, ['name', 'char_name']).trim();
    final description = _joinSections([
      _readString(data, ['description', 'desc']),
      _labeled('Personality', _readString(data, ['personality'])),
      _labeled('Scenario', _readString(data, ['scenario'])),
      _labeled(
        'Creator notes',
        _readString(data, ['creator_notes', 'creatorNotes']),
      ),
    ]);
    final greeting = _readString(data, [
      'greeting',
      'first_mes',
      'first_message',
      'firstMessage',
    ]);
    final exampleMessages = _readString(data, [
      'example_messages',
      'mes_example',
      'example_dialogue',
      'exampleDialogue',
    ]);
    final systemPrompt = _readString(data, [
      'system_prompt',
      'systemPrompt',
      'post_history_instructions',
      'postHistoryInstructions',
    ]);

    return Character(
      id: _readString(data, ['id']),
      name: name.isEmpty ? 'Imported Character' : name,
      avatarPath: _readString(data, ['avatar_path', 'avatar', 'image']),
      description: description.isEmpty ? 'Imported character.' : description,
      greeting: greeting.isEmpty ? 'Hello.' : greeting,
      exampleMessages: exampleMessages.isEmpty ? null : exampleMessages,
      systemPrompt: systemPrompt.isEmpty ? null : systemPrompt,
      tags: _readStringList(data, ['tags', 'tag']),
      worldBookIds: _readStringList(data, [
        'world_book_ids',
        'worldBookIds',
        'worldBook',
      ]),
      createdAt: now,
      updatedAt: now,
    );
  }

  static String _readString(Map<String, dynamic> data, List<String> keys) {
    for (final key in keys) {
      final value = data[key];
      if (value is String && value.trim().isNotEmpty) {
        return value.trim();
      }
    }
    return '';
  }

  static List<String> _readStringList(
    Map<String, dynamic> data,
    List<String> keys,
  ) {
    for (final key in keys) {
      final value = data[key];
      if (value is List) {
        return value
            .whereType<String>()
            .map((item) => item.trim())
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

  static String _joinSections(List<String> sections) {
    return sections.where((section) => section.trim().isNotEmpty).join('\n\n');
  }

  static String _labeled(String label, String content) {
    if (content.trim().isEmpty) return '';
    return '$label: $content';
  }

  static int _readUint32(List<int> bytes, int offset) {
    return (bytes[offset] << 24) |
        (bytes[offset + 1] << 16) |
        (bytes[offset + 2] << 8) |
        bytes[offset + 3];
  }

  static String? _readPngTextChunk(List<int> data) {
    final separator = data.indexOf(0);
    if (separator <= 0 || separator >= data.length - 1) return null;

    final keyword = latin1.decode(data.sublist(0, separator)).trim();
    if (keyword != 'chara') return null;

    final text = latin1.decode(data.sublist(separator + 1)).trim();
    return _decodeEmbeddedCharacterPayload(text);
  }

  static String? _readPngInternationalTextChunk(List<int> data) {
    final firstNull = data.indexOf(0);
    if (firstNull <= 0 || firstNull + 3 >= data.length) return null;
    final keyword = utf8.decode(data.sublist(0, firstNull)).trim();
    if (keyword != 'chara') return null;

    final compressionFlag = data[firstNull + 1];
    if (compressionFlag != 0) return null;

    var cursor = firstNull + 3;
    for (var i = 0; i < 2; i++) {
      final nextNull = data.indexOf(0, cursor);
      if (nextNull == -1) return null;
      cursor = nextNull + 1;
    }

    final text = utf8.decode(data.sublist(cursor)).trim();
    return _decodeEmbeddedCharacterPayload(text);
  }

  static String _decodeEmbeddedCharacterPayload(String text) {
    final trimmed = text.trim();
    if (trimmed.startsWith('{')) return trimmed;
    try {
      return utf8.decode(base64Decode(trimmed));
    } catch (_) {
      throw const FormatException('PNG chara data is not valid JSON/base64');
    }
  }
}
