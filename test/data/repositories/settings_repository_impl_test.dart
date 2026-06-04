import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:playbook/core/constants/app_constants.dart';
import 'package:playbook/data/repositories/settings_repository_impl.dart';
import 'package:playbook/domain/entities/chat_visual_settings.dart';
import 'package:playbook/domain/entities/llm_config.dart';
import 'package:playbook/domain/entities/media_asset.dart';
import 'package:playbook/domain/entities/model_catalog.dart';
import 'package:playbook/domain/entities/persona.dart';
import 'package:playbook/domain/entities/quick_reply.dart';
import 'package:playbook/domain/entities/sampler_preset.dart';
import 'package:playbook/domain/entities/text_replacement_rule.dart';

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

  test('media assets persist with type and data uri', () async {
    final asset = MediaAsset(
      id: 'asset1',
      type: MediaAssetType.background,
      title: 'Harbor',
      dataUri: 'data:image/png;base64,abc',
      mimeType: 'image/png',
      createdAt: DateTime(2026, 6, 2),
    );

    await repository.saveMediaAssets([asset]);

    final assets = (await repository.getMediaAssets()).getOrElse(
      () => const [],
    );

    expect(assets, hasLength(1));
    expect(assets.single.id, 'asset1');
    expect(assets.single.type, MediaAssetType.background);
    expect(assets.single.dataUri, 'data:image/png;base64,abc');
    expect(prefs.getString(AppConstants.keyMediaAssets), isNotNull);
  });

  test(
    'chat visual settings persist backgrounds and character sprites',
    () async {
      await repository.saveChatVisualSettings(const [
        ChatVisualSettings(
          chatId: 'chat1',
          backgroundAssetId: 'asset_bg',
          spriteAssetIdsByCharacterId: {'char1': 'sprite_happy'},
        ),
        ChatVisualSettings(
          chatId: 'chat2',
          spriteAssetIdsByCharacterId: {
            'char2': 'sprite_neutral',
            ' ': 'sprite_ignored',
            'char3': ' ',
          },
        ),
        ChatVisualSettings(chatId: 'chat3'),
      ]);

      final settings = (await repository.getChatVisualSettings()).getOrElse(
        () => const [],
      );

      expect(settings, hasLength(2));
      final chat1 = settings.firstWhere((setting) => setting.chatId == 'chat1');
      final chat2 = settings.firstWhere((setting) => setting.chatId == 'chat2');
      expect(chat1.backgroundAssetId, 'asset_bg');
      expect(chat1.spriteAssetIdsByCharacterId, {'char1': 'sprite_happy'});
      expect(chat2.backgroundAssetId, isNull);
      expect(chat2.spriteAssetIdsByCharacterId, {'char2': 'sprite_neutral'});
      expect(
        prefs.getString(AppConstants.keyChatVisualSettings),
        contains('asset_bg'),
      );
      expect(
        prefs.getString(AppConstants.keyChatVisualSettings),
        contains('sprite_neutral'),
      );
    },
  );

  test('provider profiles persist advanced sampler controls', () async {
    const profile = LlmProviderProfile(
      id: 'custom_openrouter',
      name: 'OpenRouter',
      providerType: LlmProviderType.openai,
      apiKey: 'key',
      baseUrl: 'https://openrouter.ai/api/v1',
      model: 'openai/gpt-4.1',
      contextWindow: 1048576,
      maxTokens: 2048,
      temperature: 0.82,
      topP: 0.9,
      minP: 0.05,
      frequencyPenalty: 0.2,
      presencePenalty: -0.1,
      repetitionPenalty: 1.12,
      seed: 1234,
      logitBias: {'123': -5.0, '456': 2.0},
      logprobs: true,
      topLogprobs: 5,
      reasoningEffort: 'medium',
      toolChoice: 'required',
      parallelToolCalls: false,
      toolsJson:
          '[{"type":"function","function":{"name":"lookup","description":"Lookup","parameters":{"type":"object","properties":{}}}}]',
    );

    await repository.saveProviderProfiles(const [profile]);

    final profiles = (await repository.getProviderProfiles()).getOrElse(
      () => const [],
    );
    final restored = profiles.firstWhere(
      (item) => item.id == 'custom_openrouter',
    );

    expect(restored.minP, 0.05);
    expect(restored.temperature, 0.82);
    expect(restored.repetitionPenalty, 1.12);
    expect(restored.logitBias, {'123': -5.0, '456': 2.0});
    expect(restored.logprobs, isTrue);
    expect(restored.topLogprobs, 5);
    expect(restored.reasoningEffort, 'medium');
    expect(restored.toConfig().minP, 0.05);
    expect(restored.toConfig().temperature, 0.82);
    expect(restored.toConfig().repetitionPenalty, 1.12);
    expect(restored.toConfig().logitBias, {'123': -5.0, '456': 2.0});
    expect(restored.toConfig().logprobs, isTrue);
    expect(restored.toConfig().topLogprobs, 5);
    expect(restored.toConfig().reasoningEffort, 'medium');
    expect(restored.toolChoice, 'required');
    expect(restored.parallelToolCalls, isFalse);
    expect(restored.toolsJson, contains('"name":"lookup"'));
    expect(restored.toConfig().toolChoice, 'required');
    expect(restored.toConfig().parallelToolCalls, isFalse);
    expect(restored.toConfig().toolsJson, contains('"name":"lookup"'));
    expect(
      prefs.getString(AppConstants.keyProviderProfiles),
      contains('repetition_penalty'),
    );
    expect(
      prefs.getString(AppConstants.keyProviderProfiles),
      contains('reasoning_effort'),
    );
    expect(
      prefs.getString(AppConstants.keyProviderProfiles),
      contains('parallel_tool_calls'),
    );
  });

  test(
    'sampler presets include built-ins and preserve custom controls',
    () async {
      const customPreset = SamplerPreset(
        id: 'sampler_misty',
        name: 'Misty',
        temperature: 0.88,
        topP: 0.93,
        topK: 40,
        minP: 0.05,
        repetitionPenalty: 1.08,
        seed: 123,
        logitBias: {'42': -2.0},
        logprobs: true,
        topLogprobs: 4,
        reasoningEffort: 'low',
      );

      await repository.saveSamplerPresets(const [customPreset]);

      final presets = (await repository.getSamplerPresets()).getOrElse(
        () => const [],
      );
      final restored = presets.firstWhere((item) => item.id == customPreset.id);

      expect(restored.temperature, 0.88);
      expect(restored.topK, 40);
      expect(restored.logitBias, {'42': -2.0});
      expect(restored.reasoningEffort, 'low');
      expect(
        presets.any((item) => item.id == SamplerPreset.focusedPresetId),
        isTrue,
      );
      expect(
        prefs.getString(AppConstants.keySamplerPresets),
        contains('sampler_misty'),
      );
    },
  );

  test('text replacement rules persist regex controls', () async {
    const rule = TextReplacementRule(
      id: 'rule_secret',
      name: 'Secret scrub',
      pattern: r'secret (\w+)',
      replacement: r'public $1',
      isRegex: true,
      caseSensitive: true,
      enabled: true,
    );

    await repository.saveTextReplacementRules(const [rule]);

    final rules = (await repository.getTextReplacementRules()).getOrElse(
      () => const [],
    );

    expect(rules, hasLength(1));
    expect(rules.single.pattern, r'secret (\w+)');
    expect(rules.single.replacement, r'public $1');
    expect(rules.single.caseSensitive, isTrue);
    expect(
      prefs.getString(AppConstants.keyTextReplacementRules),
      contains('rule_secret'),
    );
  });

  test('model catalog snapshots persist by provider profile', () async {
    final snapshot = ModelCatalogSnapshot(
      providerProfileId: 'profile_openrouter',
      providerType: LlmProviderType.openai,
      baseUrl: 'https://openrouter.ai/api/v1',
      fetchedAt: DateTime(2026, 6, 3, 9, 30),
      entries: const [
        ModelCatalogEntry(
          id: 'openai/gpt-4.1',
          displayName: 'GPT-4.1',
          contextWindow: 1048576,
          promptPricePerMillion: 2,
          completionPricePerMillion: 8,
          providerName: 'openai',
        ),
      ],
    );

    await repository.saveModelCatalogSnapshots([snapshot]);

    final snapshots = (await repository.getModelCatalogSnapshots()).getOrElse(
      () => const [],
    );

    expect(snapshots, hasLength(1));
    expect(snapshots.single.providerProfileId, 'profile_openrouter');
    expect(snapshots.single.baseUrl, 'https://openrouter.ai/api/v1');
    expect(snapshots.single.entries.single.id, 'openai/gpt-4.1');
    expect(snapshots.single.entries.single.contextWindow, 1048576);
    expect(
      prefs.getString(AppConstants.keyModelCatalogSnapshots),
      contains('openai/gpt-4.1'),
    );
  });
}
