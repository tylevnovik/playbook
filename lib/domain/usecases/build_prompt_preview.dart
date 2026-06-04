import 'package:dartz/dartz.dart';

import '../../core/error/failures.dart';
import '../../core/utils/token_estimator.dart';
import '../entities/character.dart';
import '../entities/chat.dart';
import '../entities/group_chat_control.dart';
import '../entities/llm_config.dart';
import '../entities/message.dart';
import '../entities/persona.dart';
import '../entities/prompt_preset.dart';
import '../entities/text_replacement_rule.dart';
import '../repositories/settings_repository.dart';
import 'build_prompt.dart';

class BuildPromptPreview {
  final SettingsRepository settingsRepository;
  final BuildPrompt buildPrompt;

  BuildPromptPreview({
    required this.settingsRepository,
    required this.buildPrompt,
  });

  Future<Either<Failure, PromptPreview>> call({
    required Chat chat,
    required List<Character> characters,
    required List<Character> allAvailableCharacters,
    required List<Message> messages,
    double? temperature,
    int? maxTokens,
    String? systemPromptOverride,
    GroupChatControl groupChatControl = const GroupChatControl(),
  }) async {
    final configResult = await settingsRepository.getDefaultLlmConfig();
    return await configResult.fold((failure) async => Left(failure), (
      config,
    ) async {
      final promptPresetResult = await settingsRepository
          .getDefaultPromptPreset();
      final promptPreset = promptPresetResult.fold(
        (_) => PromptPreset.builtInPresets().first,
        (value) => value,
      );
      final effectiveConfig = config.copyWith(
        temperature: temperature,
        maxTokens: maxTokens,
        stopStrings: promptPreset.stopStrings,
      );

      final personasResult = await settingsRepository.getPersonas();
      final personas = personasResult.fold(
        (_) => <UserPersona>[],
        (value) => value,
      );
      final replacementRulesResult = await settingsRepository
          .getTextReplacementRules();
      final replacementRules = replacementRulesResult.fold(
        (_) => const <TextReplacementRule>[],
        (value) => value,
      );
      final defaultPersonaResult = await settingsRepository.getDefaultPersona();
      final defaultPersona = defaultPersonaResult.fold(
        (_) =>
            const UserPersona(id: UserPersona.defaultPersonaId, name: 'User'),
        (value) => value,
      );

      final promptResult = await buildPrompt(
        chatId: chat.id,
        activeCharacter: null,
        allCharacters: characters,
        worldBookIds: chat.worldBookIds,
        messages: messages,
        config: effectiveConfig,
        username: defaultPersona.name,
        userDescription: defaultPersona.description,
        systemPromptOverride: systemPromptOverride,
        summary: chat.summary,
        allAvailableCharacters: allAvailableCharacters,
        promptPreset: promptPreset,
        personas: personas,
        textReplacementRules: replacementRules,
        groupChatControl: groupChatControl,
      );

      return promptResult.map((promptMessages) {
        final tokenizerProfile = TokenEstimator.profileFor(
          providerType: effectiveConfig.providerType.name,
          model: effectiveConfig.model,
        );
        final contents = promptMessages.map((message) => message.content);
        return PromptPreview(
          config: effectiveConfig,
          promptPreset: promptPreset,
          messages: promptMessages,
          sections: promptMessages
              .map((message) => _sectionForMessage(message, tokenizerProfile))
              .toList(),
          tokenizerProfile: tokenizerProfile,
          estimatedTokens: TokenEstimator.estimateMessages(
            contents,
            profile: tokenizerProfile,
          ),
          comparisonEstimates: TokenEstimator.compareProfiles(contents),
        );
      });
    });
  }
}

class PromptPreview {
  final LlmConfig config;
  final PromptPreset promptPreset;
  final List<Message> messages;
  final List<PromptPreviewSection> sections;
  final TokenizerProfile tokenizerProfile;
  final int estimatedTokens;
  final List<TokenEstimate> comparisonEstimates;

  const PromptPreview({
    required this.config,
    required this.promptPreset,
    required this.messages,
    required this.sections,
    required this.tokenizerProfile,
    required this.estimatedTokens,
    required this.comparisonEstimates,
  });

  String get tokenizerProfileLabel =>
      TokenEstimator.labelForProfile(tokenizerProfile);
}

class PromptPreviewSection {
  final String id;
  final String role;
  final String source;
  final String content;
  final int estimatedTokens;

  const PromptPreviewSection({
    required this.id,
    required this.role,
    required this.source,
    required this.content,
    required this.estimatedTokens,
  });
}

PromptPreviewSection _sectionForMessage(
  Message message,
  TokenizerProfile tokenizerProfile,
) {
  return PromptPreviewSection(
    id: message.id,
    role: message.role.name,
    source: switch (message.id) {
      'system' => 'prompt_preset',
      'summary' => 'chat_summary',
      'story_states_context' => 'story_states',
      'world_context' => 'world_books',
      _ => 'conversation_history',
    },
    content: message.content,
    estimatedTokens: TokenEstimator.estimate(
      message.content,
      profile: tokenizerProfile,
    ),
  );
}
