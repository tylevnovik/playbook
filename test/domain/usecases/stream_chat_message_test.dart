import 'package:dartz/dartz.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:playbook/domain/entities/character.dart';
import 'package:playbook/domain/entities/chat.dart';
import 'package:playbook/domain/entities/llm_config.dart';
import 'package:playbook/domain/entities/message.dart';
import 'package:playbook/domain/entities/persona.dart';
import 'package:playbook/domain/entities/prompt_preset.dart';
import 'package:playbook/domain/entities/text_replacement_rule.dart';
import 'package:playbook/domain/repositories/chat_repository.dart';
import 'package:playbook/domain/repositories/llm_repository.dart';
import 'package:playbook/domain/repositories/settings_repository.dart';
import 'package:playbook/domain/repositories/story_state_repository.dart';
import 'package:playbook/domain/repositories/world_book_repository.dart';
import 'package:playbook/domain/usecases/build_prompt.dart';
import 'package:playbook/domain/usecases/stream_chat_message.dart';

class MockChatRepository extends Mock implements ChatRepository {}

class MockSettingsRepository extends Mock implements SettingsRepository {}

class MockLlmRepository extends Mock implements LlmRepository {}

class MockWorldBookRepository extends Mock implements WorldBookRepository {}

class MockStoryStateRepository extends Mock implements StoryStateRepository {}

void main() {
  late MockChatRepository chatRepository;
  late MockSettingsRepository settingsRepository;
  late MockLlmRepository llmRepository;
  late MockStoryStateRepository storyStateRepository;
  late StreamChatMessage streamChatMessage;

  final now = DateTime(2026, 6, 2, 12);
  const config = LlmConfig(
    providerType: LlmProviderType.openai,
    apiKey: 'key',
    baseUrl: 'https://example.test',
    model: 'model',
    contextWindow: 4000,
    maxTokens: 1000,
  );
  final chat = Chat(
    id: 'chat1',
    characterIds: const ['char1'],
    worldBookIds: const [],
    title: 'Harbor',
    createdAt: now,
    updatedAt: now,
  );
  final character = Character(
    id: 'char1',
    name: 'Mira',
    description: 'An occult chemist.',
    greeting: 'The reagent is ready.',
    createdAt: now,
    updatedAt: now,
  );

  setUpAll(() {
    registerFallbackValue(
      Message(
        id: 'fallback',
        chatId: 'chat1',
        role: MessageRole.user,
        content: '',
        createdAt: now,
      ),
    );
    registerFallbackValue(config);
  });

  setUp(() {
    chatRepository = MockChatRepository();
    settingsRepository = MockSettingsRepository();
    llmRepository = MockLlmRepository();
    storyStateRepository = MockStoryStateRepository();
    streamChatMessage = StreamChatMessage(
      chatRepository: chatRepository,
      settingsRepository: settingsRepository,
      llmRepository: llmRepository,
      buildPrompt: BuildPrompt(
        worldBookRepository: MockWorldBookRepository(),
        storyStateRepository: storyStateRepository,
      ),
    );
  });

  test('stores estimated token usage on generated messages', () async {
    final savedMessages = <Message>[];

    when(
      () => settingsRepository.getDefaultLlmConfig(),
    ).thenAnswer((_) async => const Right(config));
    when(
      () => settingsRepository.getDefaultPromptPreset(),
    ).thenAnswer((_) async => Right(PromptPreset.builtInPresets().first));
    when(
      () => settingsRepository.getPersonas(),
    ).thenAnswer((_) async => const Right([]));
    when(
      () => settingsRepository.getTextReplacementRules(),
    ).thenAnswer((_) async => const Right(<TextReplacementRule>[]));
    when(() => settingsRepository.getDefaultPersona()).thenAnswer(
      (_) async => const Right(
        UserPersona(id: UserPersona.defaultPersonaId, name: 'User'),
      ),
    );
    when(
      () => storyStateRepository.getActiveStoryStates('chat1'),
    ).thenAnswer((_) async => const Right([]));
    when(() => chatRepository.saveMessage(any())).thenAnswer((
      invocation,
    ) async {
      final message = invocation.positionalArguments.single as Message;
      savedMessages.add(message);
      return Right(message);
    });
    when(
      () => llmRepository.streamMessage(
        messages: any(named: 'messages'),
        config: any(named: 'config'),
        attachments: any(named: 'attachments'),
      ),
    ).thenAnswer((_) => Stream.fromIterable(const [Right('[Mira] Hello.')]));

    await streamChatMessage(
      chat: chat,
      characters: [character],
      allAvailableCharacters: [character],
      currentMessages: const [],
      currentLeafMessageId: null,
      content: 'Look at the harbor.',
    ).toList();

    expect(savedMessages, hasLength(2));
    expect(savedMessages[0].role, MessageRole.user);
    expect(savedMessages[0].tokensUsed, greaterThan(0));
    expect(savedMessages[1].role, MessageRole.assistant);
    expect(savedMessages[1].content, contains('Hello.'));
    expect(savedMessages[1].tokensUsed, greaterThan(0));
  });
}
