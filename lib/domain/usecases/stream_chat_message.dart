import 'package:collection/collection.dart';

import '../../core/constants/app_constants.dart';
import '../../core/utils/llm_parser.dart';
import '../../core/utils/token_estimator.dart';
import '../entities/character.dart';
import '../entities/chat.dart';
import '../entities/group_chat_control.dart';
import '../entities/message.dart';
import '../entities/prompt_preset.dart';
import '../entities/persona.dart';
import '../entities/text_replacement_rule.dart';
import '../repositories/chat_repository.dart';
import '../repositories/llm_repository.dart';
import '../repositories/settings_repository.dart';
import 'build_prompt.dart';

class StreamChatMessage {
  final ChatRepository chatRepository;
  final SettingsRepository settingsRepository;
  final LlmRepository llmRepository;
  final BuildPrompt buildPrompt;

  StreamChatMessage({
    required this.chatRepository,
    required this.settingsRepository,
    required this.llmRepository,
    required this.buildPrompt,
  });

  Stream<ChatSendProgress> call({
    required Chat chat,
    required List<Character> characters,
    required List<Character> allAvailableCharacters,
    required List<Message> currentMessages,
    required String? currentLeafMessageId,
    required String content,
    List<MessageAttachment>? attachments,
    String? senderId,
    double? temperature,
    int? maxTokens,
    String? systemPromptOverride,
    GroupChatControl groupChatControl = const GroupChatControl(),
  }) async* {
    final configResult = await settingsRepository.getDefaultLlmConfig();
    final config = configResult.fold((_) => null, (value) => value);
    if (config == null) {
      yield ChatSendProgress.error(
        chat: chat,
        messages: currentMessages,
        currentLeafMessageId: currentLeafMessageId,
        message: '无法获取 LLM 配置，请检查设置。',
      );
      return;
    }

    final promptPreset = await _loadPromptPreset();
    final effectiveConfig = config.copyWith(
      temperature: temperature,
      maxTokens: maxTokens,
      stopStrings: promptPreset.stopStrings,
    );

    final personaContext = await _loadPersonaContext();
    final replacementRules = await _loadTextReplacementRules();

    final userMessageId = DateTime.now().millisecondsSinceEpoch.toString();
    final userMessage = Message(
      id: userMessageId,
      chatId: chat.id,
      parentId: currentLeafMessageId,
      role: MessageRole.user,
      content: content,
      attachments: attachments,
      tokensUsed: TokenEstimator.estimate(content),
      createdAt: DateTime.now(),
      senderId: senderId,
    );

    final saveUserResult = await chatRepository.saveMessage(userMessage);
    final saveUserFailure = saveUserResult.fold(
      (failure) => failure,
      (_) => null,
    );
    if (saveUserFailure != null) {
      yield ChatSendProgress.error(
        chat: chat,
        messages: currentMessages,
        currentLeafMessageId: currentLeafMessageId,
        message: saveUserFailure.message,
      );
      return;
    }

    final messagesWithUser = [...currentMessages, userMessage];
    var activeChat = await _ensureAutoChatTitle(
      chat: chat,
      characters: characters,
      messages: messagesWithUser,
      touchUpdatedAt: true,
    );

    yield ChatSendProgress(
      chat: activeChat,
      messages: messagesWithUser,
      currentLeafMessageId: userMessageId,
      isSending: true,
    );

    String? currentSummary = activeChat.summary;
    if (messagesWithUser.length >= AppConstants.defaultSummaryThreshold &&
        (currentSummary == null || currentSummary.trim().isEmpty)) {
      final summarizeResult = await llmRepository.summarize(
        messages: messagesWithUser,
        config: effectiveConfig,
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
      chatId: activeChat.id,
      activeCharacter: null,
      allCharacters: characters,
      worldBookIds: activeChat.worldBookIds,
      messages: messagesWithUser,
      config: effectiveConfig,
      username: personaContext.defaultPersona.name,
      userDescription: personaContext.defaultPersona.description,
      systemPromptOverride: systemPromptOverride,
      summary: currentSummary,
      allAvailableCharacters: allAvailableCharacters,
      promptPreset: promptPreset,
      personas: personaContext.personas,
      textReplacementRules: replacementRules,
      groupChatControl: groupChatControl,
    );

    final promptFailure = promptMessagesResult.fold(
      (failure) => failure,
      (_) => null,
    );
    if (promptFailure != null) {
      yield ChatSendProgress.error(
        chat: activeChat,
        messages: messagesWithUser,
        currentLeafMessageId: userMessageId,
        message: promptFailure.message,
      );
      return;
    }
    final promptMessages = promptMessagesResult.getOrElse(() => const []);

    final assistantMessageId = (DateTime.now().millisecondsSinceEpoch + 1)
        .toString();
    final assistantStartedAt = DateTime.now();
    final initialAssistantMessage = Message(
      id: assistantMessageId,
      chatId: activeChat.id,
      parentId: userMessageId,
      role: MessageRole.assistant,
      content: '',
      createdAt: assistantStartedAt,
      senderId: _fallbackAssistantSenderId(characters),
    );

    yield ChatSendProgress(
      chat: activeChat,
      messages: [...messagesWithUser, initialAssistantMessage],
      currentLeafMessageId: assistantMessageId,
      isSending: true,
    );

    final contentBuffer = StringBuffer();
    var latestAssistantMessages = const <Message>[];

    await for (final chunkResult in llmRepository.streamMessage(
      messages: promptMessages,
      config: effectiveConfig,
      attachments: attachments,
    )) {
      final failure = chunkResult.fold((failure) => failure, (_) => null);
      if (failure != null) {
        yield ChatSendProgress.error(
          chat: activeChat,
          messages: latestAssistantMessages.isEmpty
              ? messagesWithUser
              : [...messagesWithUser, ...latestAssistantMessages],
          currentLeafMessageId: latestAssistantMessages.isEmpty
              ? userMessageId
              : latestAssistantMessages.last.id,
          message: failure.message,
        );
        return;
      }

      final chunkText = chunkResult.getOrElse(() => '');
      contentBuffer.write(chunkText);
      latestAssistantMessages = _buildAssistantMessagesFromText(
        text: contentBuffer.toString(),
        assistantRootId: assistantMessageId,
        chatId: activeChat.id,
        parentId: userMessageId,
        startedAt: assistantStartedAt,
        characters: characters,
        allAvailableCharacters: allAvailableCharacters,
      );

      yield ChatSendProgress(
        chat: activeChat,
        messages: [
          ...messagesWithUser,
          if (latestAssistantMessages.isNotEmpty)
            ...latestAssistantMessages
          else
            initialAssistantMessage,
        ],
        currentLeafMessageId:
            latestAssistantMessages.lastOrNull?.id ?? assistantMessageId,
        isSending: true,
      );
    }

    final finalAssistantMessages = _buildAssistantMessagesFromText(
      text: contentBuffer.toString(),
      assistantRootId: assistantMessageId,
      chatId: activeChat.id,
      parentId: userMessageId,
      startedAt: assistantStartedAt,
      characters: characters,
      allAvailableCharacters: allAvailableCharacters,
    );

    if (finalAssistantMessages.isEmpty) {
      yield ChatSendProgress.error(
        chat: activeChat,
        messages: messagesWithUser,
        currentLeafMessageId: userMessageId,
        message: '生成结果为空。',
      );
      return;
    }

    for (final message in finalAssistantMessages) {
      await chatRepository.saveMessage(message);
    }

    yield ChatSendProgress(
      chat: activeChat,
      messages: [...messagesWithUser, ...finalAssistantMessages],
      currentLeafMessageId: finalAssistantMessages.last.id,
      isSending: false,
      isComplete: true,
    );
  }

  Stream<ChatSendProgress> regenerateAssistantReply({
    required Chat chat,
    required List<Character> characters,
    required List<Character> allAvailableCharacters,
    required List<Message> currentMessages,
    required String parentMessageId,
    double? temperature,
    int? maxTokens,
    String? systemPromptOverride,
    GroupChatControl groupChatControl = const GroupChatControl(),
  }) async* {
    final configResult = await settingsRepository.getDefaultLlmConfig();
    final config = configResult.fold((_) => null, (value) => value);
    if (config == null) {
      yield ChatSendProgress.error(
        chat: chat,
        messages: currentMessages,
        currentLeafMessageId: parentMessageId,
        message: '无法获取 LLM 配置，请检查设置。',
      );
      return;
    }

    final promptPreset = await _loadPromptPreset();
    final effectiveConfig = config.copyWith(
      temperature: temperature,
      maxTokens: maxTokens,
      stopStrings: promptPreset.stopStrings,
    );

    final personaContext = await _loadPersonaContext();
    final replacementRules = await _loadTextReplacementRules();

    final promptMessagesResult = await buildPrompt(
      chatId: chat.id,
      activeCharacter: null,
      allCharacters: characters,
      worldBookIds: chat.worldBookIds,
      messages: currentMessages,
      config: effectiveConfig,
      username: personaContext.defaultPersona.name,
      userDescription: personaContext.defaultPersona.description,
      systemPromptOverride: systemPromptOverride,
      summary: chat.summary,
      allAvailableCharacters: allAvailableCharacters,
      promptPreset: promptPreset,
      personas: personaContext.personas,
      textReplacementRules: replacementRules,
      groupChatControl: groupChatControl,
    );

    final promptFailure = promptMessagesResult.fold(
      (failure) => failure,
      (_) => null,
    );
    if (promptFailure != null) {
      yield ChatSendProgress.error(
        chat: chat,
        messages: currentMessages,
        currentLeafMessageId: parentMessageId,
        message: promptFailure.message,
      );
      return;
    }

    final promptMessages = promptMessagesResult.getOrElse(() => const []);
    final assistantMessageId = (DateTime.now().millisecondsSinceEpoch + 1)
        .toString();
    final assistantStartedAt = DateTime.now();
    final initialAssistantMessage = Message(
      id: assistantMessageId,
      chatId: chat.id,
      parentId: parentMessageId,
      role: MessageRole.assistant,
      content: '',
      createdAt: assistantStartedAt,
      senderId: _fallbackAssistantSenderId(characters),
    );

    yield ChatSendProgress(
      chat: chat,
      messages: [...currentMessages, initialAssistantMessage],
      currentLeafMessageId: assistantMessageId,
      isSending: true,
    );

    final contentBuffer = StringBuffer();
    var latestAssistantMessages = const <Message>[];
    await for (final chunkResult in llmRepository.streamMessage(
      messages: promptMessages,
      config: effectiveConfig,
    )) {
      final failure = chunkResult.fold((failure) => failure, (_) => null);
      if (failure != null) {
        yield ChatSendProgress.error(
          chat: chat,
          messages: latestAssistantMessages.isEmpty
              ? currentMessages
              : [...currentMessages, ...latestAssistantMessages],
          currentLeafMessageId: latestAssistantMessages.isEmpty
              ? parentMessageId
              : latestAssistantMessages.last.id,
          message: failure.message,
        );
        return;
      }

      final chunkText = chunkResult.getOrElse(() => '');
      contentBuffer.write(chunkText);
      latestAssistantMessages = _buildAssistantMessagesFromText(
        text: contentBuffer.toString(),
        assistantRootId: assistantMessageId,
        chatId: chat.id,
        parentId: parentMessageId,
        startedAt: assistantStartedAt,
        characters: characters,
        allAvailableCharacters: allAvailableCharacters,
      );

      yield ChatSendProgress(
        chat: chat,
        messages: [
          ...currentMessages,
          if (latestAssistantMessages.isNotEmpty)
            ...latestAssistantMessages
          else
            initialAssistantMessage,
        ],
        currentLeafMessageId:
            latestAssistantMessages.lastOrNull?.id ?? assistantMessageId,
        isSending: true,
      );
    }

    final finalAssistantMessages = _buildAssistantMessagesFromText(
      text: contentBuffer.toString(),
      assistantRootId: assistantMessageId,
      chatId: chat.id,
      parentId: parentMessageId,
      startedAt: assistantStartedAt,
      characters: characters,
      allAvailableCharacters: allAvailableCharacters,
    );

    if (finalAssistantMessages.isEmpty) {
      yield ChatSendProgress.error(
        chat: chat,
        messages: currentMessages,
        currentLeafMessageId: parentMessageId,
        message: '生成结果为空。',
      );
      return;
    }

    for (final message in finalAssistantMessages) {
      await chatRepository.saveMessage(message);
    }

    yield ChatSendProgress(
      chat: chat,
      messages: [...currentMessages, ...finalAssistantMessages],
      currentLeafMessageId: finalAssistantMessages.last.id,
      isSending: false,
      isComplete: true,
    );
  }

  String _fallbackAssistantSenderId(List<Character> characters) {
    return characters.length == 1 ? characters.first.id : 'dm';
  }

  Future<PromptPreset> _loadPromptPreset() async {
    final result = await settingsRepository.getDefaultPromptPreset();
    return result.fold(
      (_) => PromptPreset.builtInPresets().first,
      (preset) => preset,
    );
  }

  Future<List<TextReplacementRule>> _loadTextReplacementRules() async {
    final result = await settingsRepository.getTextReplacementRules();
    return result.fold((_) => const <TextReplacementRule>[], (rules) => rules);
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

  Future<Chat> _ensureAutoChatTitle({
    required Chat chat,
    required List<Character> characters,
    required List<Message> messages,
    bool touchUpdatedAt = false,
  }) async {
    final existingTitle = chat.title?.trim();
    if (existingTitle != null && existingTitle.isNotEmpty) {
      return chat;
    }

    final firstUserMessage = messages.firstWhereOrNull(
      (message) =>
          message.role == MessageRole.user && message.content.trim().isNotEmpty,
    );
    if (firstUserMessage == null) {
      return chat;
    }

    final generatedTitle = _buildAutoChatTitle(
      characters: characters,
      userMessage: firstUserMessage.content,
    );
    if (generatedTitle == null) {
      return chat;
    }

    final updatedChat = chat.copyWith(
      title: generatedTitle,
      updatedAt: touchUpdatedAt ? DateTime.now() : chat.updatedAt,
    );
    final result = await chatRepository.updateChat(updatedChat);
    return result.fold((_) => chat, (_) => updatedChat);
  }

  String? _buildAutoChatTitle({
    required List<Character> characters,
    required String userMessage,
  }) {
    final content = _compactTitleText(userMessage);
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

  String _compactTitleText(String text) {
    return text
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'^[#>*\-\s]+'), '')
        .trim();
  }

  String _shortenTitle(String text, int maxLength) {
    if (text.length <= maxLength) {
      return text;
    }
    return '${text.substring(0, maxLength - 3).trimRight()}...';
  }

  List<Message> _buildAssistantMessagesFromText({
    required String text,
    required String assistantRootId,
    required String chatId,
    required String parentId,
    required DateTime startedAt,
    required List<Character> characters,
    required List<Character> allAvailableCharacters,
  }) {
    if (text.trim().isEmpty) return const [];

    final blocks = LlmParser.parseBlocks(text);
    if (blocks.isEmpty) {
      return [
        Message(
          id: assistantRootId,
          chatId: chatId,
          parentId: parentId,
          role: MessageRole.assistant,
          content: text,
          tokensUsed: TokenEstimator.estimate(text),
          createdAt: startedAt,
          senderId: _fallbackAssistantSenderId(characters),
        ),
      ];
    }

    if (blocks.length == 1) {
      final block = blocks.first;
      return [
        Message(
          id: assistantRootId,
          chatId: chatId,
          parentId: parentId,
          role: MessageRole.assistant,
          content: block.content,
          tokensUsed: TokenEstimator.estimate(block.content),
          createdAt: startedAt,
          senderId: _senderIdForBlock(
            block,
            characters,
            allAvailableCharacters,
          ),
        ),
      ];
    }

    final messages = <Message>[];
    var currentParentId = parentId;
    for (var i = 0; i < blocks.length; i++) {
      final block = blocks[i];
      if (block.content.trim().isEmpty) continue;
      final messageId = '${assistantRootId}_$i';
      final message = Message(
        id: messageId,
        chatId: chatId,
        parentId: currentParentId,
        role: MessageRole.assistant,
        content: block.content,
        tokensUsed: TokenEstimator.estimate(block.content),
        createdAt: startedAt.add(Duration(milliseconds: i)),
        senderId: _senderIdForBlock(block, characters, allAvailableCharacters),
      );
      messages.add(message);
      currentParentId = messageId;
    }
    return messages;
  }

  String? _senderIdForBlock(
    ParsedBlock block,
    List<Character> characters,
    List<Character> allAvailableCharacters,
  ) {
    final speakerNameLower = block.speakerName.toLowerCase();
    if (speakerNameLower == 'dm' ||
        speakerNameLower == 'narrator' ||
        block.speakerName == '旁白') {
      return 'dm';
    }
    if (speakerNameLower == 'default') {
      return _fallbackAssistantSenderId(characters);
    }

    final matchedChar =
        characters.firstWhereOrNull(
          (character) => character.name.toLowerCase() == speakerNameLower,
        ) ??
        allAvailableCharacters.firstWhereOrNull(
          (character) => character.name.toLowerCase() == speakerNameLower,
        );
    return matchedChar?.id ?? _fallbackAssistantSenderId(characters);
  }
}

class _PersonaContext {
  final List<UserPersona> personas;
  final UserPersona defaultPersona;

  const _PersonaContext({required this.personas, required this.defaultPersona});
}

class ChatSendProgress {
  final Chat chat;
  final List<Message> messages;
  final String? currentLeafMessageId;
  final bool isSending;
  final bool isComplete;
  final String? errorMessage;

  const ChatSendProgress({
    required this.chat,
    required this.messages,
    required this.currentLeafMessageId,
    required this.isSending,
    this.isComplete = false,
    this.errorMessage,
  });

  const ChatSendProgress.error({
    required this.chat,
    required this.messages,
    required this.currentLeafMessageId,
    required String message,
  }) : isSending = false,
       isComplete = false,
       errorMessage = message;
}
