import 'package:dartz/dartz.dart';
import '../../core/constants/app_constants.dart';
import '../../core/error/failures.dart';
import '../../core/utils/token_estimator.dart';
import '../entities/message.dart';
import '../entities/character.dart';
import '../entities/persona.dart';
import '../entities/prompt_preset.dart';
import '../entities/text_replacement_rule.dart';
import '../repositories/llm_repository.dart';
import '../repositories/chat_repository.dart';
import '../repositories/settings_repository.dart';
import '../repositories/character_repository.dart';
import 'build_prompt.dart';

class SendMessage {
  final LlmRepository llmRepository;
  final ChatRepository chatRepository;
  final SettingsRepository settingsRepository;
  final CharacterRepository characterRepository;
  final BuildPrompt buildPrompt;

  SendMessage({
    required this.llmRepository,
    required this.chatRepository,
    required this.settingsRepository,
    required this.characterRepository,
    required this.buildPrompt,
  });

  Future<Either<Failure, Message>> call({
    required String chatId,
    required String content,
    String? senderId,
    List<MessageAttachment>? attachments,
    String? parentId,
  }) async {
    final chatResult = await chatRepository.getChat(chatId);
    return await chatResult.fold((failure) async => Left(failure), (
      chat,
    ) async {
      final List<Character> allCharacters = [];
      for (final charId in chat.characterIds) {
        final charResult = await characterRepository.getCharacter(charId);
        charResult.fold((_) => null, (char) => allCharacters.add(char));
      }

      final configResult = await settingsRepository.getDefaultLlmConfig();
      return await configResult.fold((failure) async => Left(failure), (
        config,
      ) async {
        final promptPresetResult = await settingsRepository
            .getDefaultPromptPreset();
        final promptPreset = promptPresetResult.fold(
          (_) => PromptPreset.builtInPresets().first,
          (preset) => preset,
        );
        final effectiveConfig = config.copyWith(
          stopStrings: promptPreset.stopStrings,
        );
        final personaContext = await _loadPersonaContext();
        final replacementRules = await _loadTextReplacementRules();

        final messagesResult = await chatRepository.getBranchMessages(
          chatId,
          parentId,
        );
        return await messagesResult.fold((failure) async => Left(failure), (
          messages,
        ) async {
          final userMessage = Message(
            id: DateTime.now().millisecondsSinceEpoch.toString(),
            chatId: chatId,
            parentId: parentId,
            role: MessageRole.user,
            content: content,
            attachments: attachments,
            tokensUsed: TokenEstimator.estimate(content),
            createdAt: DateTime.now(),
            senderId: senderId,
          );
          final saveUserResult = await chatRepository.saveMessage(userMessage);
          return await saveUserResult.fold((failure) async => Left(failure), (
            _,
          ) async {
            var activeChat = chat;
            final autoTitle = _buildAutoChatTitle(
              characters: allCharacters,
              userMessage: content,
            );
            if ((activeChat.title == null ||
                    activeChat.title!.trim().isEmpty) &&
                autoTitle != null) {
              activeChat = activeChat.copyWith(
                title: autoTitle,
                updatedAt: DateTime.now(),
              );
              await chatRepository.updateChat(activeChat);
            }

            String? currentSummary = activeChat.summary;
            if (messages.length >= AppConstants.defaultSummaryThreshold &&
                (currentSummary == null || currentSummary.trim().isEmpty)) {
              final summarizeResult = await llmRepository.summarize(
                messages: [...messages, userMessage],
                config: config,
              );
              await summarizeResult.fold((_) async => null, (newSummary) async {
                currentSummary = newSummary;
                final updatedChat = activeChat.copyWith(
                  summary: newSummary,
                  updatedAt: DateTime.now(),
                );
                await chatRepository.updateChat(updatedChat);
                activeChat = updatedChat;
              });
            }

            final promptMessagesResult = await buildPrompt(
              chatId: chatId,
              activeCharacter: null,
              allCharacters: allCharacters,
              worldBookIds: activeChat.worldBookIds,
              messages: [...messages, userMessage],
              config: effectiveConfig,
              username: personaContext.defaultPersona.name,
              userDescription: personaContext.defaultPersona.description,
              summary: currentSummary,
              promptPreset: promptPreset,
              personas: personaContext.personas,
              textReplacementRules: replacementRules,
            );

            return await promptMessagesResult.fold(
              (failure) async => Left(failure),
              (promptMessages) async {
                final responseResult = await llmRepository.sendMessage(
                  messages: promptMessages,
                  config: effectiveConfig,
                  attachments: attachments,
                );

                return await responseResult.fold(
                  (failure) async => Left(failure),
                  (responseContent) async {
                    final assistantMessage = Message(
                      id: DateTime.now().millisecondsSinceEpoch.toString(),
                      chatId: chatId,
                      parentId: userMessage.id,
                      role: MessageRole.assistant,
                      content: responseContent,
                      tokensUsed: TokenEstimator.estimate(responseContent),
                      createdAt: DateTime.now(),
                      senderId: allCharacters.length == 1
                          ? allCharacters.first.id
                          : 'dm',
                    );
                    return await chatRepository.saveMessage(assistantMessage);
                  },
                );
              },
            );
          });
        });
      });
    });
  }

  String? _buildAutoChatTitle({
    required List<Character> characters,
    required String userMessage,
  }) {
    final content = userMessage
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'^[#>*\-\s]+'), '')
        .trim();
    if (content.isEmpty) {
      return null;
    }

    final participantNames = characters
        .map((character) => character.name.trim())
        .where((name) => name.isNotEmpty)
        .toList();
    final topic = _shortenTitle(content, 32);
    if (participantNames.isEmpty) {
      return topic;
    }

    final participantLabel = participantNames.length <= 2
        ? participantNames.join(', ')
        : '${participantNames.take(2).join(', ')} +${participantNames.length - 2}';
    return _shortenTitle('$participantLabel - $topic', 64);
  }

  String _shortenTitle(String text, int maxLength) {
    if (text.length <= maxLength) {
      return text;
    }
    return '${text.substring(0, maxLength - 3).trimRight()}...';
  }

  Future<_PersonaContext> _loadPersonaContext() async {
    final personasResult = await settingsRepository.getPersonas();
    final personas = personasResult.fold(
      (_) => <UserPersona>[],
      (value) => value,
    );
    final defaultResult = await settingsRepository.getDefaultPersona();
    final defaultPersona = defaultResult.fold(
      (_) => const UserPersona(id: UserPersona.defaultPersonaId, name: 'User'),
      (value) => value,
    );
    return _PersonaContext(personas: personas, defaultPersona: defaultPersona);
  }

  Future<List<TextReplacementRule>> _loadTextReplacementRules() async {
    final result = await settingsRepository.getTextReplacementRules();
    return result.fold((_) => const <TextReplacementRule>[], (rules) => rules);
  }
}

class _PersonaContext {
  final List<UserPersona> personas;
  final UserPersona defaultPersona;

  const _PersonaContext({required this.personas, required this.defaultPersona});
}
