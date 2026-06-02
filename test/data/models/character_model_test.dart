import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:playbook/data/models/character_model.dart';

void main() {
  test('fromJson imports SillyTavern character card v2 fields', () {
    final character = CharacterModel.fromJson(
      jsonEncode({
        'spec': 'chara_card_v2',
        'data': {
          'name': 'Mira',
          'description': 'An occult chemist.',
          'personality': 'Careful but curious.',
          'scenario': 'A sealed lab under the theater.',
          'first_mes': 'Do not touch the green vial.',
          'mes_example': '<START>\n{{char}}: The reagent is awake.',
          'system_prompt': 'Stay precise and eerie.',
          'tags': ['mystery', 'chemist'],
        },
      }),
    );

    expect(character.name, 'Mira');
    expect(character.description, contains('An occult chemist.'));
    expect(character.description, contains('Personality: Careful'));
    expect(character.description, contains('Scenario: A sealed lab'));
    expect(character.greeting, 'Do not touch the green vial.');
    expect(character.exampleMessages, contains('reagent'));
    expect(character.systemPrompt, 'Stay precise and eerie.');
    expect(character.tags, ['mystery', 'chemist']);
  });

  test(
    'fromPngBytes imports SillyTavern chara metadata and keeps PNG avatar',
    () {
      final cardJson = jsonEncode({
        'spec': 'chara_card_v2',
        'data': {
          'name': 'Carter',
          'description': 'A tired investigator.',
          'first_mes': 'Keep the lamp low.',
          'tags': ['noir'],
        },
      });
      final bytes = _pngWithTextChunk(
        'chara',
        base64Encode(utf8.encode(cardJson)),
      );

      final character = CharacterModel.fromPngBytes(bytes);

      expect(character.name, 'Carter');
      expect(character.description, 'A tired investigator.');
      expect(character.greeting, 'Keep the lamp low.');
      expect(character.tags, ['noir']);
      expect(character.avatarPath, startsWith('data:image/png;base64,'));
    },
  );

  test('toJson exports Character Card V2 payload', () {
    final character = CharacterModel.fromJson(
      jsonEncode({
        'data': {
          'name': 'Mira',
          'description': 'An occult chemist.',
          'first_mes': 'The reagent is awake.',
        },
      }),
    );

    final exported = jsonDecode(CharacterModel.toJson(character)) as Map;

    expect(exported['spec'], 'chara_card_v2');
    expect(exported['data']['name'], 'Mira');
    expect(exported['data']['first_mes'], 'The reagent is awake.');
  });
}

List<int> _pngWithTextChunk(String keyword, String value) {
  final bytes = <int>[137, 80, 78, 71, 13, 10, 26, 10];
  bytes.addAll(
    _chunk('tEXt', [...latin1.encode(keyword), 0, ...latin1.encode(value)]),
  );
  bytes.addAll(_chunk('IEND', const []));
  return bytes;
}

List<int> _chunk(String type, List<int> data) {
  return [..._uint32(data.length), ...ascii.encode(type), ...data, 0, 0, 0, 0];
}

List<int> _uint32(int value) {
  return [
    (value >> 24) & 0xff,
    (value >> 16) & 0xff,
    (value >> 8) & 0xff,
    value & 0xff,
  ];
}
