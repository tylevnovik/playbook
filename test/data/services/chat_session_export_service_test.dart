import 'dart:convert';

import 'package:dartz/dartz.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:playbook/data/services/chat_session_export_service.dart';
import 'package:playbook/domain/entities/chat.dart';
import 'package:playbook/domain/entities/group_chat_control.dart';
import 'package:playbook/domain/entities/message.dart';
import 'package:playbook/domain/repositories/chat_repository.dart';

class MockChatRepository extends Mock implements ChatRepository {}

void main() {
  late MockChatRepository repository;
  late ChatSessionExportService service;

  final now = DateTime(2026, 6, 2, 12);
  final chat = Chat(
    id: 'chat1',
    characterIds: const ['char1'],
    worldBookIds: const ['wb1'],
    title: 'Harbor Scene',
    summary: 'The group reached the harbor.',
    createdAt: now,
    updatedAt: now,
  );

  setUpAll(() {
    registerFallbackValue(chat);
    registerFallbackValue(
      Message(
        id: 'fallback',
        chatId: 'chat1',
        role: MessageRole.user,
        content: '',
        createdAt: now,
      ),
    );
  });

  setUp(() {
    repository = MockChatRepository();
    service = ChatSessionExportService(repository);
  });

  test('exports chat metadata and full message tree', () async {
    final messages = [
      Message(
        id: 'm1',
        chatId: 'chat1',
        role: MessageRole.user,
        content: 'Look at the harbor.',
        createdAt: now,
        senderId: 'persona:rogue',
      ),
      Message(
        id: 'm2',
        chatId: 'chat1',
        parentId: 'm1',
        role: MessageRole.assistant,
        content: 'The fog rolls in.',
        createdAt: now.add(const Duration(minutes: 1)),
        senderId: 'dm',
        isCanon: true,
      ),
    ];

    when(
      () => repository.getChat('chat1'),
    ).thenAnswer((_) async => Right(chat));
    when(
      () => repository.getMessages('chat1'),
    ).thenAnswer((_) async => Right(messages));

    final exported = jsonDecode(await service.exportChat('chat1')) as Map;

    expect(exported['type'], 'playbook_chat_session');
    expect(exported['version'], 1);
    expect(exported['chat']['title'], 'Harbor Scene');
    expect(exported['chat']['character_ids'], ['char1']);
    expect(exported['messages'], hasLength(2));
    expect(exported['messages'][1]['parent_id'], 'm1');
    expect(exported['messages'][1]['is_canon'], isTrue);
  });

  test('calculates stats and exports auto backup payload', () async {
    final messages = [
      Message(
        id: 'm1',
        chatId: 'chat1',
        role: MessageRole.user,
        content: 'Look at the harbor.',
        attachments: const [
          MessageAttachment(path: 'base64-image', mimeType: 'image/png'),
        ],
        tokensUsed: 7,
        createdAt: now,
      ),
      Message(
        id: 'm2',
        chatId: 'chat1',
        parentId: 'm1',
        role: MessageRole.assistant,
        content: 'The fog rolls in.',
        tokensUsed: 11,
        createdAt: now.add(const Duration(minutes: 1)),
        isCanon: true,
      ),
      Message(
        id: 'm3',
        chatId: 'chat1',
        parentId: 'm1',
        role: MessageRole.assistant,
        content: 'A lantern flickers.',
        tokensUsed: 5,
        createdAt: now.add(const Duration(minutes: 2)),
      ),
      Message(
        id: 'm4',
        chatId: 'chat1',
        role: MessageRole.system,
        content: 'Scene note.',
        tokensUsed: 3,
        createdAt: now.add(const Duration(minutes: 3)),
      ),
    ];

    when(
      () => repository.getChat('chat1'),
    ).thenAnswer((_) async => Right(chat));
    when(
      () => repository.getMessages('chat1'),
    ).thenAnswer((_) async => Right(messages));

    final stats = await service.calculateStats('chat1');

    expect(stats.messageCount, 4);
    expect(stats.userMessageCount, 1);
    expect(stats.assistantMessageCount, 2);
    expect(stats.systemMessageCount, 1);
    expect(stats.canonMessageCount, 1);
    expect(stats.branchCandidateCount, 1);
    expect(stats.attachmentCount, 1);
    expect(stats.totalTokens, 26);
    expect(stats.turns, hasLength(1));
    expect(stats.turns.single.assistantMessageIds, ['m2', 'm3']);
    expect(stats.turns.single.totalTokens, 23);

    final exported =
        jsonDecode(await service.exportAutoBackup('chat1'))
            as Map<String, dynamic>;

    expect(exported['type'], 'playbook_chat_auto_backup');
    expect(exported['backup_name'], startsWith('playbook_chat_auto_backup_'));
    expect(exported['chat']['title'], 'Harbor Scene');
    expect(exported['stats']['tokens']['total'], 26);
    expect(exported['stats']['turns'].single['assistant_message_ids'], [
      'm2',
      'm3',
    ]);
    expect(exported['messages'], hasLength(4));
  });

  test(
    'exports SillyTavern JSONL with metadata, speakers, and swipes',
    () async {
      final userMessage = Message(
        id: 'm1',
        chatId: 'chat1',
        role: MessageRole.user,
        content: 'Look at the harbor.',
        createdAt: now,
        senderId: 'persona:rogue',
      );
      final mainReply = Message(
        id: 'm2',
        chatId: 'chat1',
        parentId: 'm1',
        role: MessageRole.assistant,
        content: 'The fog rolls in.',
        createdAt: now.add(const Duration(minutes: 1)),
        senderId: 'char1',
        isCanon: true,
      );
      final alternateReply = Message(
        id: 'm3',
        chatId: 'chat1',
        parentId: 'm1',
        role: MessageRole.assistant,
        content: 'A lantern flickers.',
        createdAt: now.add(const Duration(minutes: 2)),
        senderId: 'char1',
      );

      when(
        () => repository.getChat('chat1'),
      ).thenAnswer((_) async => Right(chat));
      when(() => repository.getMessages('chat1')).thenAnswer(
        (_) async => Right([userMessage, mainReply, alternateReply]),
      );
      when(
        () => repository.getBranchMessages('chat1', null),
      ).thenAnswer((_) async => Right([userMessage, mainReply]));

      final jsonl = await service.exportSillyTavernJsonl(
        'chat1',
        userName: 'Rogue',
        speakerNames: const {'persona:rogue': 'Rogue', 'char1': 'Mira'},
      );
      final lines = jsonl
          .split('\n')
          .map((line) => jsonDecode(line) as Map)
          .toList();

      expect(lines, hasLength(3));
      expect(lines[0]['user_name'], 'Rogue');
      expect(lines[0]['character_name'], 'Mira');
      final metadata = lines[0]['chat_metadata']['playbook'];
      expect(metadata['title'], 'Harbor Scene');
      expect(metadata['member_names'], {'char1': 'Mira'});
      expect(metadata['group_chat_control'], chat.groupChatControl.toJson());
      expect(lines[1]['name'], 'Rogue');
      expect(lines[1]['is_user'], isTrue);
      expect(lines[2]['name'], 'Mira');
      expect(lines[2]['swipes'], ['The fog rolls in.', 'A lantern flickers.']);
      expect(lines[2]['swipe_id'], 0);
    },
  );

  test('exports SillyTavern group JSON with playbook metadata', () async {
    final groupChat = Chat(
      id: 'group-chat',
      characterIds: const ['char1', 'char2'],
      worldBookIds: const ['wb1'],
      title: 'Harbor Crew',
      summary: 'A party at the harbor.',
      createdAt: now,
      updatedAt: now,
    );

    when(
      () => repository.getChat('group-chat'),
    ).thenAnswer((_) async => Right(groupChat));

    final exported =
        jsonDecode(
              await service.exportSillyTavernGroup(
                'group-chat',
                speakerNames: const {'char1': 'Mira', 'char2': 'Noel'},
                groupChatControl: const GroupChatControl(
                  activationMode: GroupChatActivationMode.list,
                  generationMode: GroupChatGenerationMode.appendDisabled,
                  disabledCharacterIds: {'char2'},
                  autoModeDelaySeconds: 9,
                  queuedCharacterIds: ['char1'],
                  depthPromptsByCharacterId: {
                    'char1': 'Keep watch over the harbor.',
                  },
                ),
              ),
            )
            as Map<String, dynamic>;

    expect(exported['name'], 'Harbor Crew');
    expect(exported['members'], ['char1', 'char2']);
    expect(exported['disabled_members'], ['char2']);
    expect(exported['activation_strategy'], 1);
    expect(exported['generation_mode'], 2);
    expect(exported['auto_mode_delay'], 9);
    expect(exported['group_queue'], ['char1']);
    expect(exported['group_depth_prompts']['char1'], contains('Keep watch'));
    expect(exported['chat_id'], 'group-chat');
    expect(exported['playbook']['type'], 'playbook_sillytavern_group');
    expect(exported['playbook']['world_book_ids'], ['wb1']);
    expect(exported['playbook']['member_names']['char1'], 'Mira');
    expect(
      exported['playbook']['group_chat_control']['activation_mode'],
      'list',
    );
    expect(
      exported['playbook']['group_chat_control']['generation_mode'],
      'appendDisabled',
    );
  });

  test('imports chat sessions with remapped message parent ids', () async {
    final importedChat = Chat(
      id: 'new-chat',
      characterIds: const ['char1'],
      worldBookIds: const ['wb1'],
      createdAt: now,
      updatedAt: now,
    );
    final savedMessages = <Message>[];

    when(
      () => repository.createChat(
        characterIds: const ['char1'],
        worldBookIds: const ['wb1'],
      ),
    ).thenAnswer((_) async => Right(importedChat));
    when(
      () => repository.updateChat(any()),
    ).thenAnswer((_) async => const Right(null));
    when(() => repository.saveMessage(any())).thenAnswer((invocation) async {
      final message = invocation.positionalArguments.single as Message;
      savedMessages.add(message);
      return Right(message);
    });

    final importedId = await service.importChat(
      jsonEncode({
        'type': 'playbook_chat_session',
        'version': 1,
        'chat': {
          'title': 'Imported Harbor',
          'summary': 'Imported summary',
          'character_ids': ['char1'],
          'world_book_ids': ['wb1'],
        },
        'messages': [
          {
            'id': 'old-user',
            'role': 'user',
            'content': 'Start.',
            'created_at': now.toIso8601String(),
          },
          {
            'id': 'old-assistant',
            'parent_id': 'old-user',
            'role': 'assistant',
            'content': 'Reply.',
            'created_at': now.add(const Duration(minutes: 1)).toIso8601String(),
            'is_canon': true,
            'sender_id': 'dm',
          },
        ],
      }),
    );

    expect(importedId, 'new-chat');
    expect(savedMessages, hasLength(2));
    expect(savedMessages[0].chatId, 'new-chat');
    expect(savedMessages[1].parentId, savedMessages[0].id);
    expect(savedMessages[1].parentId, isNot('old-user'));
    expect(savedMessages[1].isCanon, isTrue);
    verify(
      () => repository.updateChat(
        any(
          that: isA<Chat>()
              .having((chat) => chat.title, 'title', 'Imported Harbor')
              .having((chat) => chat.summary, 'summary', 'Imported summary'),
        ),
      ),
    ).called(1);
  });

  test('imports auto backup chat payloads with stats ignored', () async {
    final importedChat = Chat(
      id: 'backup-chat',
      characterIds: const ['char1'],
      worldBookIds: const [],
      createdAt: now,
      updatedAt: now,
    );
    final savedMessages = <Message>[];

    when(
      () => repository.createChat(characterIds: const ['char1']),
    ).thenAnswer((_) async => Right(importedChat));
    when(
      () => repository.updateChat(any()),
    ).thenAnswer((_) async => const Right(null));
    when(() => repository.saveMessage(any())).thenAnswer((invocation) async {
      final message = invocation.positionalArguments.single as Message;
      savedMessages.add(message);
      return Right(message);
    });

    final importedId = await service.importChat(
      jsonEncode({
        'type': 'playbook_chat_auto_backup',
        'version': 1,
        'chat': {
          'title': 'Auto Backup Harbor',
          'summary': 'Stats should not affect import.',
          'character_ids': ['char1'],
          'world_book_ids': [],
        },
        'stats': {
          'message_count': 1,
          'tokens': {'total': 3},
        },
        'messages': [
          {
            'id': 'old-user',
            'role': 'user',
            'content': 'Recovered.',
            'tokens_used': 3,
            'created_at': now.toIso8601String(),
          },
        ],
      }),
    );

    expect(importedId, 'backup-chat');
    expect(savedMessages, hasLength(1));
    expect(savedMessages.single.content, 'Recovered.');
    expect(savedMessages.single.tokensUsed, 3);
    verify(
      () => repository.updateChat(
        any(
          that: isA<Chat>().having(
            (chat) => chat.title,
            'title',
            'Auto Backup Harbor',
          ),
        ),
      ),
    ).called(1);
  });

  test(
    'imports SillyTavern JSONL with speaker ids and swipe candidates',
    () async {
      final importedChat = Chat(
        id: 'st-chat',
        characterIds: const [],
        worldBookIds: const [],
        createdAt: now,
        updatedAt: now,
      );
      final savedMessages = <Message>[];

      when(
        () => repository.createChat(characterIds: const []),
      ).thenAnswer((_) async => Right(importedChat));
      when(
        () => repository.updateChat(any()),
      ).thenAnswer((_) async => const Right(null));
      when(() => repository.saveMessage(any())).thenAnswer((invocation) async {
        final message = invocation.positionalArguments.single as Message;
        savedMessages.add(message);
        return Right(message);
      });

      final importedId = await service.importChat(
        [
          jsonEncode({
            'user_name': 'Rogue',
            'character_name': 'Mira',
            'chat_metadata': {'title': 'ST Harbor'},
          }),
          jsonEncode({
            'name': 'Rogue',
            'is_user': true,
            'mes': 'Look at the harbor.',
            'send_date': now.toIso8601String(),
          }),
          jsonEncode({
            'name': 'Mira',
            'is_user': false,
            'mes': 'The fog rolls in.',
            'send_date': now.add(const Duration(minutes: 1)).toIso8601String(),
            'swipes': ['The fog rolls in.', 'A lantern flickers.'],
            'swipe_id': 0,
          }),
        ].join('\n'),
      );

      expect(importedId, 'st-chat');
      expect(savedMessages, hasLength(3));
      expect(savedMessages[0].role, MessageRole.user);
      expect(savedMessages[0].senderId, 'st:Rogue');
      expect(savedMessages[1].role, MessageRole.assistant);
      expect(savedMessages[1].senderId, 'st:Mira');
      expect(savedMessages[1].parentId, savedMessages[0].id);
      expect(savedMessages[2].content, 'A lantern flickers.');
      expect(savedMessages[2].parentId, savedMessages[0].id);
      verify(
        () => repository.updateChat(
          any(
            that: isA<Chat>().having(
              (chat) => chat.title,
              'title',
              'ST Harbor',
            ),
          ),
        ),
      ).called(1);
    },
  );

  test('imports SillyTavern group JSON into a playbook chat', () async {
    final importedChat = Chat(
      id: 'imported-group',
      characterIds: const ['char1', 'char2'],
      worldBookIds: const ['wb1'],
      createdAt: now,
      updatedAt: now,
    );

    when(
      () => repository.createChat(
        characterIds: const ['char1', 'char2'],
        worldBookIds: const ['wb1'],
      ),
    ).thenAnswer((_) async => Right(importedChat));
    when(
      () => repository.updateChat(any()),
    ).thenAnswer((_) async => const Right(null));

    final importedId = await service.importChat(
      jsonEncode({
        'id': 'st-group',
        'name': 'ST Harbor Crew',
        'members': ['avatar-a.png', 'avatar-b.png'],
        'disabled_members': ['char2'],
        'chat_id': 'chat-a',
        'chats': ['chat-a'],
        'activation_strategy': 1,
        'generation_mode': 1,
        'auto_mode_delay': 11,
        'group_queue': ['char2', 'char1'],
        'group_depth_prompts': {'char1': 'Call out nautical inconsistencies.'},
        'playbook': {
          'title': 'Harbor Crew',
          'summary': 'Restored from Playbook metadata.',
          'character_ids': ['char1', 'char2'],
          'world_book_ids': ['wb1'],
        },
      }),
    );

    expect(importedId, 'imported-group');
    verify(
      () => repository.updateChat(
        any(
          that: isA<Chat>()
              .having((chat) => chat.title, 'title', 'Harbor Crew')
              .having(
                (chat) => chat.summary,
                'summary',
                'Restored from Playbook metadata.',
              )
              .having(
                (chat) => chat.groupChatControl.activationMode,
                'activation mode',
                GroupChatActivationMode.list,
              )
              .having(
                (chat) => chat.groupChatControl.generationMode,
                'generation mode',
                GroupChatGenerationMode.append,
              )
              .having(
                (chat) => chat.groupChatControl.autoModeDelaySeconds,
                'auto delay',
                11,
              )
              .having(
                (chat) => chat.groupChatControl.queuedCharacterIds,
                'queue',
                ['char2', 'char1'],
              )
              .having(
                (chat) =>
                    chat.groupChatControl.depthPromptsByCharacterId['char1'],
                'depth prompt',
                contains('nautical'),
              ),
        ),
      ),
    ).called(1);
  });
}
