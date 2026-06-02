import 'package:flutter_test/flutter_test.dart';
import 'package:playbook/core/utils/slash_command_parser.dart';
import 'package:playbook/domain/entities/character.dart';
import 'package:playbook/domain/entities/persona.dart';

void main() {
  final now = DateTime(2026, 6, 2);
  final characters = [
    Character(
      id: 'char_mira',
      name: 'Mira Stone',
      avatarPath: '',
      description: 'An occult chemist.',
      greeting: 'The reagent is ready.',
      tags: const [],
      createdAt: now,
      updatedAt: now,
    ),
  ];
  const personas = [
    UserPersona(id: UserPersona.defaultPersonaId, name: 'User'),
    UserPersona(id: 'rogue', name: 'Rook'),
  ];

  SlashCommandResult? parse(String input) {
    return SlashCommandParser.parse(
      input,
      characters: characters,
      personas: personas,
      defaultPersonaId: UserPersona.defaultPersonaId,
    );
  }

  test('parses narrator and default user commands', () {
    final dm = parse('/dm The storm rolls in.');
    expect(dm?.senderId, 'dm');
    expect(dm?.content, 'The storm rolls in.');

    final user = parse('/user I wait by the door.');
    expect(user?.senderId, isNull);
    expect(user?.content, 'I wait by the door.');
  });

  test('parses quoted character and persona /as targets', () {
    final character = parse('/as "Mira Stone" The vial turns black.');
    expect(character?.senderId, 'char_mira');
    expect(character?.content, 'The vial turns black.');

    final persona = parse('/as Rook: I check the alley.');
    expect(persona?.senderId, 'persona:rogue');
    expect(persona?.content, 'I check the alley.');
  });

  test('leaves unknown slash commands untouched', () {
    expect(parse('/roll 1d20'), isNull);
    expect(parse('/as Nobody: hello'), isNull);
    expect(parse('plain message'), isNull);
  });
}
