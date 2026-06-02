import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:playbook/core/constants/app_constants.dart';
import 'package:playbook/data/repositories/settings_repository_impl.dart';
import 'package:playbook/domain/entities/persona.dart';
import 'package:playbook/domain/entities/quick_reply.dart';

void main() {
  late SharedPreferences prefs;
  late SettingsRepositoryImpl repository;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    repository = SettingsRepositoryImpl(prefs);
  });

  test('personas fall back to legacy user profile settings', () async {
    await prefs.setString(AppConstants.keyUsername, 'Alex');
    await prefs.setString(
      AppConstants.keyUserDescription,
      'A careful archivist.',
    );

    final result = await repository.getPersonas();

    expect(result.isRight(), isTrue);
    final personas = result.getOrElse(() => const []);
    expect(personas, hasLength(1));
    expect(personas.single.id, UserPersona.defaultPersonaId);
    expect(personas.single.name, 'Alex');
    expect(personas.single.description, 'A careful archivist.');
    expect(personas.single.isBuiltIn, isTrue);
  });

  test('saving the default persona syncs legacy profile fields', () async {
    await repository.savePersonas(const [
      UserPersona(
        id: UserPersona.defaultPersonaId,
        name: 'Morgan',
        description: 'A stage magician.',
        isBuiltIn: true,
      ),
    ]);

    expect(prefs.getString(AppConstants.keyUsername), 'Morgan');
    expect(
      prefs.getString(AppConstants.keyUserDescription),
      'A stage magician.',
    );

    final personas = (await repository.getPersonas()).getOrElse(() => const []);
    expect(personas.single.name, 'Morgan');
    expect(personas.single.description, 'A stage magician.');
  });

  test('custom personas can become the selected default persona', () async {
    const customPersona = UserPersona(
      id: 'persona_muse',
      name: 'Muse',
      description: 'A poetic observer.',
    );

    await repository.savePersonas(const [
      UserPersona(
        id: UserPersona.defaultPersonaId,
        name: 'User',
        isBuiltIn: true,
      ),
      customPersona,
    ]);
    await repository.setDefaultPersonaId(customPersona.id);

    final defaultId = (await repository.getDefaultPersonaId()).getOrElse(
      () => '',
    );
    final defaultPersona = (await repository.getDefaultPersona()).getOrElse(
      () => const UserPersona(id: UserPersona.defaultPersonaId, name: 'User'),
    );

    expect(defaultId, customPersona.id);
    expect(defaultPersona, customPersona);
    expect(prefs.getString(AppConstants.keyUsername), customPersona.name);
    expect(
      prefs.getString(AppConstants.keyUserDescription),
      customPersona.description,
    );
  });

  test('quick replies include built-ins and preserve custom replies', () async {
    const customReply = QuickReply(
      id: 'quick_custom',
      title: 'Stage whisper',
      content: '/dm {{char}} notices a hidden clue.',
    );

    await repository.saveQuickReplies(const [customReply]);

    final replies = (await repository.getQuickReplies()).getOrElse(
      () => const [],
    );

    expect(replies.any((reply) => reply.id == customReply.id), isTrue);
    expect(
      replies.any((reply) => reply.id == 'builtin_continue' && reply.isBuiltIn),
      isTrue,
    );
    expect(prefs.getString(AppConstants.keyQuickReplies), isNotNull);
  });
}
