import 'package:flutter_test/flutter_test.dart';
import 'package:playbook/core/utils/quick_reply_variable_expander.dart';
import 'package:playbook/domain/entities/character.dart';

void main() {
  test('expands user, character, roster, date, and time variables', () {
    final now = DateTime(2026, 6, 2, 14, 35);
    final characters = [
      Character(
        id: 'char1',
        name: 'Mira',
        description: '',
        greeting: '',
        createdAt: now,
        updatedAt: now,
      ),
      Character(
        id: 'char2',
        name: 'Carter',
        description: '',
        greeting: '',
        createdAt: now,
        updatedAt: now,
      ),
    ];

    final expanded = QuickReplyVariableExpander.expand(
      '{{user}} asks {{char}} at {{time}} on {{date}}. Cast: {{characters}}.',
      username: 'Rogue',
      characters: characters,
      now: now,
    );

    expect(
      expanded,
      'Rogue asks Mira at 14:35 on 2026-06-02. Cast: Mira, Carter.',
    );
  });
}
