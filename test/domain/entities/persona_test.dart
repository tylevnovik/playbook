import 'package:flutter_test/flutter_test.dart';

import 'package:playbook/domain/entities/persona.dart';

void main() {
  test('copyWith can clear persona avatar path', () {
    const persona = UserPersona(
      id: 'persona1',
      name: 'Rook',
      avatarPath: 'data:image/png;base64,abc',
    );

    final updated = persona.copyWith(clearAvatarPath: true);

    expect(updated.avatarPath, isNull);
    expect(updated.name, 'Rook');
  });
}
