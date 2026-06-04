import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:dartz/dartz.dart';
import 'package:playbook/domain/usecases/build_prompt.dart';
import 'package:playbook/domain/entities/group_chat_control.dart';
import 'package:playbook/domain/repositories/world_book_repository.dart';
import 'package:playbook/domain/repositories/story_state_repository.dart';
import 'package:playbook/domain/entities/character.dart';
import 'package:playbook/domain/entities/message.dart';
import 'package:playbook/domain/entities/llm_config.dart';
import 'package:playbook/domain/entities/persona.dart';
import 'package:playbook/domain/entities/prompt_preset.dart';
import 'package:playbook/domain/entities/story_state.dart';
import 'package:playbook/domain/entities/text_replacement_rule.dart';
import 'package:playbook/domain/entities/world_book.dart';

class MockWorldBookRepository extends Mock implements WorldBookRepository {}

class MockStoryStateRepository extends Mock implements StoryStateRepository {}

void main() {
  late BuildPrompt buildPrompt;
  late MockWorldBookRepository mockWorldBookRepository;
  late MockStoryStateRepository mockStoryStateRepository;

  setUp(() {
    mockWorldBookRepository = MockWorldBookRepository();
    mockStoryStateRepository = MockStoryStateRepository();
    buildPrompt = BuildPrompt(
      worldBookRepository: mockWorldBookRepository,
      storyStateRepository: mockStoryStateRepository,
    );
  });

  test(
    'buildPrompt includes system prompt, matched world book entries, active story states, and recent messages',
    () async {
      final activeCharacter = Character(
        id: 'char1',
        name: 'Test Character',
        avatarPath: '',
        description: 'A helpful test character.',
        greeting: 'Hello!',
        tags: const [],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final config = LlmConfig(
        providerType: LlmProviderType.openai,
        apiKey: 'api-key',
        baseUrl: 'base-url',
        model: 'model',
        contextWindow: 4000,
        maxTokens: 1000,
        temperature: 0.7,
      );

      final worldBookEntry = WorldBookEntry(
        id: 'entry1',
        worldBookId: 'wb1',
        name: 'Magic Magic',
        keywords: const ['magic'],
        content: 'Magic is real in this world.',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final storyState = StoryState(
        id: 'state1',
        chatId: 'chat1',
        category: StoryStateCategory.taboo,
        content: 'Never mention purple elephants.',
        isActive: true,
        updatedAt: DateTime.now(),
      );

      final message = Message(
        id: 'msg1',
        chatId: 'chat1',
        role: MessageRole.user,
        content: 'Is there magic in this world?',
        createdAt: DateTime.now(),
      );

      when(
        () => mockWorldBookRepository.matchEntries(
          'wb1',
          any(),
          scanChunks: any<List<String>>(named: 'scanChunks'),
        ),
      ).thenAnswer((_) async => Right([worldBookEntry]));

      when(
        () => mockStoryStateRepository.getActiveStoryStates('chat1'),
      ).thenAnswer((_) async => Right([storyState]));

      final result = await buildPrompt(
        chatId: 'chat1',
        activeCharacter: activeCharacter,
        allCharacters: [activeCharacter],
        worldBookIds: const ['wb1'],
        messages: [message],
        config: config,
      );

      expect(result.isRight(), isTrue);
      result.fold((failure) => fail('Should not return failure'), (
        promptMessages,
      ) {
        expect(
          promptMessages.length,
          4,
        ); // system + world_context + story_states_context + msg1

        final systemMsg = promptMessages.firstWhere((m) => m.id == 'system');
        expect(systemMsg.content, contains('Test Character'));
        expect(systemMsg.content, contains('A helpful test character.'));

        final worldCtxMsg = promptMessages.firstWhere(
          (m) => m.id == 'world_context',
        );
        expect(worldCtxMsg.content, contains('Magic is real'));

        final storyStatesMsg = promptMessages.firstWhere(
          (m) => m.id == 'story_states_context',
        );
        expect(
          storyStatesMsg.content,
          contains('Never mention purple elephants'),
        );

        final userMsg = promptMessages.firstWhere((m) => m.id == 'msg1');
        expect(userMsg.content, contains('Is there magic'));
      });
    },
  );

  test(
    'buildPrompt passes recent message chunks to world book matching',
    () async {
      final activeCharacter = Character(
        id: 'char1',
        name: 'Archivist',
        avatarPath: '',
        description: 'Knows the city records.',
        greeting: 'The records are open.',
        tags: const [],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      const config = LlmConfig(
        providerType: LlmProviderType.openai,
        apiKey: 'api-key',
        baseUrl: 'base-url',
        model: 'model',
        contextWindow: 4000,
        maxTokens: 1000,
        temperature: 0.7,
      );

      when(
        () => mockWorldBookRepository.matchEntries(
          'wb1',
          any(),
          scanChunks: any<List<String>>(named: 'scanChunks'),
        ),
      ).thenAnswer((_) async => const Right([]));
      when(
        () => mockStoryStateRepository.getActiveStoryStates(any()),
      ).thenAnswer((_) async => const Right([]));

      await buildPrompt(
        chatId: 'chat1',
        activeCharacter: activeCharacter,
        allCharacters: [activeCharacter],
        worldBookIds: const ['wb1'],
        messages: [
          Message(
            id: 'older',
            chatId: 'chat1',
            role: MessageRole.user,
            content: 'Older clue',
            createdAt: DateTime.now(),
          ),
          Message(
            id: 'latest',
            chatId: 'chat1',
            role: MessageRole.user,
            content: 'Latest clue',
            createdAt: DateTime.now(),
          ),
        ],
        config: config,
      );

      final capturedChunks =
          verify(
                () => mockWorldBookRepository.matchEntries(
                  'wb1',
                  any(),
                  scanChunks: captureAny<List<String>>(named: 'scanChunks'),
                ),
              ).captured.single
              as List<String>;

      expect(capturedChunks, ['Latest clue', 'Older clue']);
    },
  );

  test(
    'buildPrompt includes player configuration in system prompt when username and userDescription are provided',
    () async {
      final activeCharacter = Character(
        id: 'char1',
        name: 'Test Character',
        avatarPath: '',
        description: 'A helpful test character.',
        greeting: 'Hello!',
        tags: const [],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final config = LlmConfig(
        providerType: LlmProviderType.openai,
        apiKey: 'api-key',
        baseUrl: 'base-url',
        model: 'model',
        contextWindow: 4000,
        maxTokens: 1000,
        temperature: 0.7,
      );

      when(
        () => mockWorldBookRepository.matchEntries(
          any(),
          any(),
          scanChunks: any<List<String>>(named: 'scanChunks'),
        ),
      ).thenAnswer((_) async => const Right([]));

      when(
        () => mockStoryStateRepository.getActiveStoryStates(any()),
      ).thenAnswer((_) async => const Right([]));

      final result = await buildPrompt(
        chatId: 'chat1',
        activeCharacter: activeCharacter,
        allCharacters: [activeCharacter],
        worldBookIds: const [],
        messages: [],
        config: config,
        username: 'Alice',
        userDescription: 'A brave adventurer looking for gold.',
      );

      expect(result.isRight(), isTrue);
      result.fold((failure) => fail('Should not return failure'), (
        promptMessages,
      ) {
        final systemMsg = promptMessages.firstWhere((m) => m.id == 'system');
        expect(systemMsg.content, contains("The user is named Alice"));
        expect(
          systemMsg.content,
          contains(
            "The user's description/role is: A brave adventurer looking for gold.",
          ),
        );
      });
    },
  );

  test(
    'buildPrompt uses session system prompt override when provided',
    () async {
      final activeCharacter = Character(
        id: 'char1',
        name: 'Test Character',
        avatarPath: '',
        description: 'A helpful test character.',
        greeting: 'Hello!',
        systemPrompt: 'Use the character default instruction.',
        tags: const [],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      const config = LlmConfig(
        providerType: LlmProviderType.openai,
        apiKey: 'api-key',
        baseUrl: 'base-url',
        model: 'model',
        contextWindow: 4000,
        maxTokens: 1000,
        temperature: 0.7,
      );

      when(
        () => mockStoryStateRepository.getActiveStoryStates(any()),
      ).thenAnswer((_) async => const Right([]));

      final result = await buildPrompt(
        chatId: 'chat1',
        activeCharacter: activeCharacter,
        allCharacters: [activeCharacter],
        worldBookIds: const [],
        messages: const [],
        config: config,
        systemPromptOverride: 'Use the session override instruction.',
      );

      expect(result.isRight(), isTrue);
      result.fold((failure) => fail('Should not return failure'), (
        promptMessages,
      ) {
        final systemMsg = promptMessages.firstWhere((m) => m.id == 'system');
        expect(
          systemMsg.content,
          contains('Use the session override instruction.'),
        );
        expect(
          systemMsg.content,
          isNot(contains('Use the character default instruction.')),
        );
      });
    },
  );

  test(
    'buildPrompt treats bound characters as equal speaker candidates',
    () async {
      final firstCharacter = Character(
        id: 'char1',
        name: 'Carter',
        avatarPath: '',
        description: 'A suspicious investigator.',
        greeting: 'Keep your eyes open.',
        systemPrompt: 'Carter speaks in short skeptical lines.',
        tags: const [],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      final secondCharacter = Character(
        id: 'char2',
        name: 'Mira',
        avatarPath: '',
        description: 'An occult chemist.',
        greeting: 'The reagent is ready.',
        systemPrompt: 'Mira notices strange liquids first.',
        tags: const [],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      const config = LlmConfig(
        providerType: LlmProviderType.openai,
        apiKey: 'api-key',
        baseUrl: 'base-url',
        model: 'model',
        contextWindow: 4000,
        maxTokens: 1000,
        temperature: 0.7,
      );

      when(
        () => mockStoryStateRepository.getActiveStoryStates(any()),
      ).thenAnswer((_) async => const Right([]));

      final result = await buildPrompt(
        chatId: 'chat1',
        activeCharacter: firstCharacter,
        allCharacters: [firstCharacter, secondCharacter],
        worldBookIds: const [],
        messages: const [],
        config: config,
      );

      result.fold((failure) => fail('Should not return failure'), (
        promptMessages,
      ) {
        final systemMsg = promptMessages.firstWhere((m) => m.id == 'system');
        expect(systemMsg.content, contains('## Characters in this Chat'));
        expect(systemMsg.content, contains('Carter'));
        expect(systemMsg.content, contains('Mira'));
        expect(systemMsg.content, contains('Carter speaks'));
        expect(systemMsg.content, contains('Mira notices'));
        expect(systemMsg.content, isNot(contains('Primary character')));
      });
    },
  );

  test(
    'buildPrompt includes group scheduling controls in system prompt',
    () async {
      final firstCharacter = Character(
        id: 'char1',
        name: 'Carter',
        avatarPath: '',
        description: 'A suspicious investigator.',
        greeting: 'Keep your eyes open.',
        tags: const [],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      final secondCharacter = Character(
        id: 'char2',
        name: 'Mira',
        avatarPath: '',
        description: 'An occult chemist.',
        greeting: 'The reagent is ready.',
        tags: const [],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      const config = LlmConfig(
        providerType: LlmProviderType.openai,
        apiKey: 'api-key',
        baseUrl: 'base-url',
        model: 'model',
        contextWindow: 4000,
        maxTokens: 1000,
        temperature: 0.7,
      );

      when(
        () => mockStoryStateRepository.getActiveStoryStates(any()),
      ).thenAnswer((_) async => const Right([]));

      final result = await buildPrompt(
        chatId: 'chat1',
        activeCharacter: null,
        allCharacters: [firstCharacter, secondCharacter],
        worldBookIds: const [],
        messages: const [],
        config: config,
        groupChatControl: const GroupChatControl(
          activationMode: GroupChatActivationMode.list,
          disabledCharacterIds: {'char2'},
        ),
      );

      result.fold((failure) => fail('Should not return failure'), (
        promptMessages,
      ) {
        final systemMsg = promptMessages.firstWhere((m) => m.id == 'system');
        expect(systemMsg.content, contains('## Group Chat Scheduling'));
        expect(systemMsg.content, contains('Use list activation'));
        expect(systemMsg.content, contains('Enabled speakers: Carter.'));
        expect(systemMsg.content, contains('Disabled speakers: Mira.'));
      });
    },
  );

  test(
    'buildPrompt includes advanced group chat scheduling directives',
    () async {
      final firstCharacter = Character(
        id: 'char1',
        name: 'Carter',
        avatarPath: '',
        description: 'A suspicious investigator.',
        greeting: 'Keep your eyes open.',
        tags: const [],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      final secondCharacter = Character(
        id: 'char2',
        name: 'Mira',
        avatarPath: '',
        description: 'An occult chemist.',
        greeting: 'The reagent is ready.',
        tags: const [],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      const config = LlmConfig(
        providerType: LlmProviderType.openai,
        apiKey: 'api-key',
        baseUrl: 'base-url',
        model: 'model',
        contextWindow: 4000,
        maxTokens: 1000,
        temperature: 0.7,
      );

      when(
        () => mockStoryStateRepository.getActiveStoryStates(any()),
      ).thenAnswer((_) async => const Right([]));

      final result = await buildPrompt(
        chatId: 'chat1',
        activeCharacter: null,
        allCharacters: [firstCharacter, secondCharacter],
        worldBookIds: const [],
        messages: const [],
        config: config,
        groupChatControl: const GroupChatControl(
          activationMode: GroupChatActivationMode.order,
          generationMode: GroupChatGenerationMode.appendDisabled,
          autoModeDelaySeconds: 12,
          queuedCharacterIds: ['char2', 'char1'],
          depthPromptsByCharacterId: {
            'char1': 'Notice contradictions before speaking.',
          },
        ),
      );

      result.fold((failure) => fail('Should not return failure'), (
        promptMessages,
      ) {
        final systemMsg = promptMessages.firstWhere((m) => m.id == 'system');
        expect(systemMsg.content, contains('Use order activation'));
        expect(
          systemMsg.content,
          contains('Use append-disabled generation mode'),
        );
        expect(systemMsg.content, contains('Auto mode delay: use a 12s'));
        expect(systemMsg.content, contains('Queued speakers: Mira -> Carter.'));
        expect(
          systemMsg.content,
          contains('Depth prompt for Carter: Notice contradictions'),
        );
      });
    },
  );

  test('buildPrompt supports a chat with no bound characters', () async {
    const config = LlmConfig(
      providerType: LlmProviderType.openai,
      apiKey: 'api-key',
      baseUrl: 'base-url',
      model: 'model',
      contextWindow: 4000,
      maxTokens: 1000,
      temperature: 0.7,
    );

    when(
      () => mockStoryStateRepository.getActiveStoryStates(any()),
    ).thenAnswer((_) async => const Right([]));

    final result = await buildPrompt(
      chatId: 'chat1',
      activeCharacter: null,
      allCharacters: const [],
      worldBookIds: const [],
      messages: [
        Message(
          id: 'msg1',
          chatId: 'chat1',
          role: MessageRole.user,
          content: '帮我整理一个开场场景。',
          createdAt: DateTime.now(),
        ),
      ],
      config: config,
      username: 'Alice',
    );

    expect(result.isRight(), isTrue);
    result.fold((failure) => fail('Should not return failure'), (
      promptMessages,
    ) {
      final systemMsg = promptMessages.firstWhere((m) => m.id == 'system');
      expect(systemMsg.content, contains('No character is required'));
      expect(systemMsg.content, contains('Alice'));

      final userMsg = promptMessages.firstWhere((m) => m.id == 'msg1');
      expect(userMsg.content, contains('[Alice]'));
    });
  });

  test('buildPrompt labels user persona sender messages', () async {
    const config = LlmConfig(
      providerType: LlmProviderType.openai,
      apiKey: 'api-key',
      baseUrl: 'base-url',
      model: 'model',
      contextWindow: 4000,
      maxTokens: 1000,
      temperature: 0.7,
    );

    when(
      () => mockStoryStateRepository.getActiveStoryStates(any()),
    ).thenAnswer((_) async => const Right([]));

    final result = await buildPrompt(
      chatId: 'chat1',
      activeCharacter: null,
      allCharacters: const [],
      worldBookIds: const [],
      messages: [
        Message(
          id: 'msg1',
          chatId: 'chat1',
          role: MessageRole.user,
          senderId: 'persona:rogue',
          content: 'I slip into the alley.',
          createdAt: DateTime.now(),
        ),
      ],
      config: config,
      username: 'Alice',
      personas: const [
        UserPersona(
          id: 'rogue',
          name: 'Rook',
          description: 'A streetwise investigator.',
        ),
      ],
    );

    expect(result.isRight(), isTrue);
    result.fold((failure) => fail('Should not return failure'), (
      promptMessages,
    ) {
      final userMsg = promptMessages.firstWhere((m) => m.id == 'msg1');
      expect(userMsg.content, '[Rook]: I slip into the alley.');
    });
  });

  test(
    'buildPrompt applies text replacement rules to prompt history',
    () async {
      const config = LlmConfig(
        providerType: LlmProviderType.openai,
        apiKey: 'api-key',
        baseUrl: 'base-url',
        model: 'model',
        contextWindow: 4000,
        maxTokens: 1000,
        temperature: 0.7,
      );
      final sourceMessage = Message(
        id: 'msg1',
        chatId: 'chat1',
        role: MessageRole.user,
        content: 'The secret code is 42.',
        createdAt: DateTime.now(),
      );

      when(
        () => mockStoryStateRepository.getActiveStoryStates(any()),
      ).thenAnswer((_) async => const Right([]));

      final result = await buildPrompt(
        chatId: 'chat1',
        activeCharacter: null,
        allCharacters: const [],
        worldBookIds: const [],
        messages: [sourceMessage],
        config: config,
        username: 'Alice',
        textReplacementRules: const [
          TextReplacementRule(
            id: 'rule1',
            name: 'Scrub secret',
            pattern: 'secret code',
            replacement: 'public clue',
            isRegex: false,
          ),
        ],
      );

      result.fold((failure) => fail('Should not return failure'), (
        promptMessages,
      ) {
        final userMsg = promptMessages.firstWhere((m) => m.id == 'msg1');
        expect(userMsg.content, '[Alice]: The public clue is 42.');
        expect(sourceMessage.content, 'The secret code is 42.');
      });
    },
  );

  test(
    'buildPrompt keeps summary before world context and debounces matched world book entries',
    () async {
      final activeCharacter = Character(
        id: 'char1',
        name: 'Test Character',
        avatarPath: '',
        description: 'A helpful test character.',
        greeting: 'Hello!',
        tags: const [],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      const config = LlmConfig(
        providerType: LlmProviderType.openai,
        apiKey: 'api-key',
        baseUrl: 'base-url',
        model: 'model',
        contextWindow: 4000,
        maxTokens: 1000,
        temperature: 0.7,
      );

      final worldBookEntry = WorldBookEntry(
        id: 'entry1',
        worldBookId: 'wb1',
        name: 'Harbor',
        keywords: const ['harbor'],
        content: 'The harbor is controlled by smugglers.',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      var matchCallCount = 0;
      when(
        () => mockWorldBookRepository.matchEntries(
          'wb1',
          any(),
          scanChunks: any<List<String>>(named: 'scanChunks'),
        ),
      ).thenAnswer((_) async {
        matchCallCount += 1;
        return matchCallCount == 1
            ? Right([worldBookEntry])
            : const Right(<WorldBookEntry>[]);
      });
      when(
        () => mockStoryStateRepository.getActiveStoryStates(any()),
      ).thenAnswer((_) async => const Right([]));

      final firstResult = await buildPrompt(
        chatId: 'chat1',
        activeCharacter: activeCharacter,
        allCharacters: [activeCharacter],
        worldBookIds: const ['wb1'],
        messages: [
          Message(
            id: 'msg1',
            chatId: 'chat1',
            role: MessageRole.user,
            content: 'What is happening near the harbor?',
            createdAt: DateTime.now(),
          ),
        ],
        config: config,
        summary: 'The party just arrived in town.',
      );

      firstResult.fold((failure) => fail('Should not return failure'), (
        promptMessages,
      ) {
        final summaryIndex = promptMessages.indexWhere(
          (m) => m.id == 'summary',
        );
        final worldIndex = promptMessages.indexWhere(
          (m) => m.id == 'world_context',
        );
        expect(summaryIndex, greaterThan(0));
        expect(worldIndex, greaterThan(summaryIndex));
      });

      final secondResult = await buildPrompt(
        chatId: 'chat1',
        activeCharacter: activeCharacter,
        allCharacters: [activeCharacter],
        worldBookIds: const ['wb1'],
        messages: [
          Message(
            id: 'msg2',
            chatId: 'chat1',
            role: MessageRole.user,
            content: 'What should we do next?',
            createdAt: DateTime.now(),
          ),
        ],
        config: config,
      );

      secondResult.fold((failure) => fail('Should not return failure'), (
        promptMessages,
      ) {
        final worldContext = promptMessages.firstWhere(
          (m) => m.id == 'world_context',
        );
        expect(worldContext.content, contains('smugglers'));
      });
    },
  );

  test('buildPrompt respects world book sticky retention metadata', () async {
    final activeCharacter = Character(
      id: 'char1',
      name: 'Archivist',
      avatarPath: '',
      description: 'Knows the city records.',
      greeting: 'The records are open.',
      tags: const [],
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    const config = LlmConfig(
      providerType: LlmProviderType.openai,
      apiKey: 'api-key',
      baseUrl: 'base-url',
      model: 'model',
      contextWindow: 4000,
      maxTokens: 1000,
      temperature: 0.7,
    );

    final worldBookEntry = WorldBookEntry(
      id: 'entry1',
      worldBookId: 'wb1',
      name: 'Harbor',
      keywords: const ['harbor'],
      content: 'The harbor clue should not linger.',
      metadata: const {'sticky': 0},
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    var matchCallCount = 0;
    when(
      () => mockWorldBookRepository.matchEntries(
        'wb1',
        any(),
        scanChunks: any<List<String>>(named: 'scanChunks'),
      ),
    ).thenAnswer((_) async {
      matchCallCount += 1;
      return matchCallCount == 1
          ? Right([worldBookEntry])
          : const Right(<WorldBookEntry>[]);
    });
    when(
      () => mockStoryStateRepository.getActiveStoryStates(any()),
    ).thenAnswer((_) async => const Right([]));

    final firstMessage = Message(
      id: 'msg1',
      chatId: 'chat1',
      role: MessageRole.user,
      content: 'What is happening near the harbor?',
      createdAt: DateTime.now(),
    );
    final firstResult = await buildPrompt(
      chatId: 'chat1',
      activeCharacter: activeCharacter,
      allCharacters: [activeCharacter],
      worldBookIds: const ['wb1'],
      messages: [firstMessage],
      config: config,
    );

    firstResult.fold((failure) => fail('Should not return failure'), (
      promptMessages,
    ) {
      final worldContext = promptMessages.firstWhere(
        (m) => m.id == 'world_context',
      );
      expect(worldContext.content, contains('should not linger'));
    });

    final secondResult = await buildPrompt(
      chatId: 'chat1',
      activeCharacter: activeCharacter,
      allCharacters: [activeCharacter],
      worldBookIds: const ['wb1'],
      messages: [
        firstMessage,
        Message(
          id: 'msg2',
          chatId: 'chat1',
          role: MessageRole.user,
          content: 'What should we do next?',
          createdAt: DateTime.now(),
        ),
      ],
      config: config,
    );

    secondResult.fold((failure) => fail('Should not return failure'), (
      promptMessages,
    ) {
      expect(
        promptMessages.any((message) => message.id == 'world_context'),
        isFalse,
      );
    });
  });

  test(
    'buildPrompt activates delayed world book entries on later turns',
    () async {
      final activeCharacter = Character(
        id: 'char1',
        name: 'Archivist',
        avatarPath: '',
        description: 'Knows the city records.',
        greeting: 'The records are open.',
        tags: const [],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      const config = LlmConfig(
        providerType: LlmProviderType.openai,
        apiKey: 'api-key',
        baseUrl: 'base-url',
        model: 'model',
        contextWindow: 4000,
        maxTokens: 1000,
        temperature: 0.7,
      );

      final worldBookEntry = WorldBookEntry(
        id: 'entry-delay',
        worldBookId: 'wb1',
        name: 'Delayed Harbor',
        keywords: const ['harbor'],
        content: 'The delayed harbor clue arrives one turn later.',
        metadata: const {'delay': 1, 'sticky': 0},
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      var matchCallCount = 0;
      when(
        () => mockWorldBookRepository.matchEntries(
          'wb1',
          any(),
          scanChunks: any<List<String>>(named: 'scanChunks'),
        ),
      ).thenAnswer((_) async {
        matchCallCount += 1;
        return matchCallCount == 1
            ? Right([worldBookEntry])
            : const Right(<WorldBookEntry>[]);
      });
      when(
        () => mockStoryStateRepository.getActiveStoryStates(any()),
      ).thenAnswer((_) async => const Right([]));

      final firstMessage = Message(
        id: 'msg1',
        chatId: 'chat1',
        role: MessageRole.user,
        content: 'What is happening near the harbor?',
        createdAt: DateTime.now(),
      );

      final firstResult = await buildPrompt(
        chatId: 'chat1',
        activeCharacter: activeCharacter,
        allCharacters: [activeCharacter],
        worldBookIds: const ['wb1'],
        messages: [firstMessage],
        config: config,
      );
      firstResult.fold((failure) => fail('Should not return failure'), (
        promptMessages,
      ) {
        expect(
          promptMessages.any((message) => message.id == 'world_context'),
          isFalse,
        );
      });

      final secondResult = await buildPrompt(
        chatId: 'chat1',
        activeCharacter: activeCharacter,
        allCharacters: [activeCharacter],
        worldBookIds: const ['wb1'],
        messages: [
          firstMessage,
          Message(
            id: 'msg2',
            chatId: 'chat1',
            role: MessageRole.user,
            content: 'What should we do next?',
            createdAt: DateTime.now(),
          ),
        ],
        config: config,
      );
      secondResult.fold((failure) => fail('Should not return failure'), (
        promptMessages,
      ) {
        final worldContext = promptMessages.firstWhere(
          (message) => message.id == 'world_context',
        );
        expect(worldContext.content, contains('one turn later'));
      });
    },
  );

  test('buildPrompt respects world book cooldown metadata', () async {
    final activeCharacter = Character(
      id: 'char1',
      name: 'Archivist',
      avatarPath: '',
      description: 'Knows the city records.',
      greeting: 'The records are open.',
      tags: const [],
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    const config = LlmConfig(
      providerType: LlmProviderType.openai,
      apiKey: 'api-key',
      baseUrl: 'base-url',
      model: 'model',
      contextWindow: 4000,
      maxTokens: 1000,
      temperature: 0.7,
    );

    final worldBookEntry = WorldBookEntry(
      id: 'entry-cooldown',
      worldBookId: 'wb1',
      name: 'Cooldown Harbor',
      keywords: const ['harbor'],
      content: 'The cooldown harbor clue should pause before repeating.',
      metadata: const {'sticky': 0, 'cooldown': 2},
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    when(
      () => mockWorldBookRepository.matchEntries(
        'wb1',
        any(),
        scanChunks: any<List<String>>(named: 'scanChunks'),
      ),
    ).thenAnswer((_) async => Right([worldBookEntry]));
    when(
      () => mockStoryStateRepository.getActiveStoryStates(any()),
    ).thenAnswer((_) async => const Right([]));

    List<Message> messages(int count) {
      return List.generate(
        count,
        (index) => Message(
          id: 'msg$index',
          chatId: 'chat1',
          role: MessageRole.user,
          content: 'harbor turn $index',
          createdAt: DateTime.now(),
        ),
      );
    }

    final firstResult = await buildPrompt(
      chatId: 'chat1',
      activeCharacter: activeCharacter,
      allCharacters: [activeCharacter],
      worldBookIds: const ['wb1'],
      messages: messages(1),
      config: config,
    );
    firstResult.fold((failure) => fail('Should not return failure'), (
      promptMessages,
    ) {
      expect(
        promptMessages.any(
          (message) =>
              message.id == 'world_context' &&
              message.content.contains('pause before repeating'),
        ),
        isTrue,
      );
    });

    for (final count in [2, 3]) {
      final coolingResult = await buildPrompt(
        chatId: 'chat1',
        activeCharacter: activeCharacter,
        allCharacters: [activeCharacter],
        worldBookIds: const ['wb1'],
        messages: messages(count),
        config: config,
      );
      coolingResult.fold((failure) => fail('Should not return failure'), (
        promptMessages,
      ) {
        expect(
          promptMessages.any((message) => message.id == 'world_context'),
          isFalse,
        );
      });
    }

    final resumedResult = await buildPrompt(
      chatId: 'chat1',
      activeCharacter: activeCharacter,
      allCharacters: [activeCharacter],
      worldBookIds: const ['wb1'],
      messages: messages(4),
      config: config,
    );
    resumedResult.fold((failure) => fail('Should not return failure'), (
      promptMessages,
    ) {
      expect(
        promptMessages.any(
          (message) =>
              message.id == 'world_context' &&
              message.content.contains('pause before repeating'),
        ),
        isTrue,
      );
    });
  });

  test(
    'buildPrompt recursively recalls world book entries from matched content',
    () async {
      final activeCharacter = Character(
        id: 'char1',
        name: 'Archivist',
        avatarPath: '',
        description: 'Knows the city records.',
        greeting: 'The records are open.',
        tags: const [],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      const config = LlmConfig(
        providerType: LlmProviderType.openai,
        apiKey: 'api-key',
        baseUrl: 'base-url',
        model: 'model',
        contextWindow: 4000,
        maxTokens: 1000,
        temperature: 0.7,
      );

      final harborEntry = WorldBookEntry(
        id: 'entry-harbor',
        worldBookId: 'wb1',
        name: 'Harbor',
        keywords: const ['harbor'],
        content: 'The harbor smugglers communicate with a moon cipher.',
        priority: 5,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      final cipherEntry = WorldBookEntry(
        id: 'entry-cipher',
        worldBookId: 'wb1',
        name: 'Moon Cipher',
        keywords: const ['moon cipher'],
        content: 'The moon cipher shifts letters by the current tide hour.',
        priority: 20,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      when(
        () => mockWorldBookRepository.matchEntries(
          'wb1',
          any(),
          scanChunks: any<List<String>>(named: 'scanChunks'),
        ),
      ).thenAnswer((invocation) async {
        final text = invocation.positionalArguments[1] as String;
        final entries = <WorldBookEntry>[
          if (text.contains('harbor')) harborEntry,
          if (text.contains('moon cipher')) cipherEntry,
        ];
        return Right(entries);
      });
      when(
        () => mockStoryStateRepository.getActiveStoryStates(any()),
      ).thenAnswer((_) async => const Right([]));

      final result = await buildPrompt(
        chatId: 'chat1',
        activeCharacter: activeCharacter,
        allCharacters: [activeCharacter],
        worldBookIds: const ['wb1'],
        messages: [
          Message(
            id: 'msg1',
            chatId: 'chat1',
            role: MessageRole.user,
            content: 'I inspect the harbor.',
            createdAt: DateTime.now(),
          ),
        ],
        config: config,
      );

      result.fold((failure) => fail('Should not return failure'), (
        promptMessages,
      ) {
        final worldContext = promptMessages.firstWhere(
          (message) => message.id == 'world_context',
        );
        expect(worldContext.content, contains('The harbor smugglers'));
        expect(worldContext.content, contains('shifts letters'));
        expect(
          worldContext.content.indexOf('Moon Cipher'),
          lessThan(worldContext.content.indexOf('Harbor')),
        );
      });
    },
  );

  test(
    'buildPrompt places after-position world book entries after history',
    () async {
      const config = LlmConfig(
        providerType: LlmProviderType.openai,
        apiKey: 'api-key',
        baseUrl: 'base-url',
        model: 'model',
        contextWindow: 4000,
        maxTokens: 1000,
        temperature: 0.7,
      );

      final beforeEntry = WorldBookEntry(
        id: 'entry-before',
        worldBookId: 'wb1',
        name: 'Before Lore',
        keywords: const ['harbor'],
        content: 'The harbor has a locked gate.',
        metadata: const {'position': 0},
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      final afterEntry = WorldBookEntry(
        id: 'entry-after',
        worldBookId: 'wb1',
        name: 'After Lore',
        keywords: const ['harbor'],
        content: 'The tide bell should be remembered after the latest turn.',
        metadata: const {'position': 1},
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      final userMessage = Message(
        id: 'msg1',
        chatId: 'chat1',
        role: MessageRole.user,
        content: 'I inspect the harbor.',
        createdAt: DateTime.now(),
      );

      when(
        () => mockWorldBookRepository.matchEntries(
          'wb1',
          any(),
          scanChunks: any<List<String>>(named: 'scanChunks'),
        ),
      ).thenAnswer((_) async => Right([beforeEntry, afterEntry]));
      when(
        () => mockStoryStateRepository.getActiveStoryStates(any()),
      ).thenAnswer((_) async => const Right([]));

      final result = await buildPrompt(
        chatId: 'chat1',
        activeCharacter: null,
        allCharacters: const [],
        worldBookIds: const ['wb1'],
        messages: [userMessage],
        config: config,
      );

      result.fold((failure) => fail('Should not return failure'), (
        promptMessages,
      ) {
        final beforeIndex = promptMessages.indexWhere(
          (message) => message.id == 'world_context',
        );
        final messageIndex = promptMessages.indexWhere(
          (message) => message.id == 'msg1',
        );
        final afterIndex = promptMessages.indexWhere(
          (message) => message.id == 'world_context_after',
        );

        expect(beforeIndex, greaterThan(0));
        expect(beforeIndex, lessThan(messageIndex));
        expect(afterIndex, greaterThan(messageIndex));
        expect(promptMessages[beforeIndex].content, contains('locked gate'));
        expect(promptMessages[afterIndex].content, contains('tide bell'));
      });
    },
  );

  test('buildPrompt applies prompt preset templates and macros', () async {
    const config = LlmConfig(
      providerType: LlmProviderType.openai,
      apiKey: 'api-key',
      baseUrl: 'base-url',
      model: 'model',
      contextWindow: 4000,
      maxTokens: 1000,
      temperature: 0.7,
    );

    const preset = PromptPreset(
      id: 'custom',
      name: 'Custom',
      contextTemplate:
          'Base={base_system_prompt}\nTone={{tone}}\nUser={user}\nCharacters={character_section}',
      instructTemplate: '<turn speaker="{speaker}">{message}</turn>',
      macros: {'tone': 'restrained'},
    );

    when(
      () => mockStoryStateRepository.getActiveStoryStates(any()),
    ).thenAnswer((_) async => const Right([]));

    final result = await buildPrompt(
      chatId: 'chat1',
      activeCharacter: null,
      allCharacters: const [],
      worldBookIds: const [],
      messages: [
        Message(
          id: 'msg1',
          chatId: 'chat1',
          role: MessageRole.user,
          content: 'Begin.',
          createdAt: DateTime.now(),
        ),
      ],
      config: config,
      username: 'Alice',
      promptPreset: preset,
    );

    result.fold((failure) => fail('Should not return failure'), (
      promptMessages,
    ) {
      expect(promptMessages.first.content, contains('Tone=restrained'));
      expect(promptMessages.first.content, contains('User=Alice'));
      final userMsg = promptMessages.firstWhere((m) => m.id == 'msg1');
      expect(userMsg.content, '<turn speaker="Alice">Begin.</turn>');
    });
  });
}
