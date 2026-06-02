import 'dart:convert';

import '../../domain/entities/group_chat_control.dart';
import '../../domain/entities/message.dart';
import '../../domain/repositories/chat_repository.dart';

class ChatSessionExportService {
  final ChatRepository _chatRepository;

  ChatSessionExportService(this._chatRepository);

  Future<String> exportChat(String chatId) async {
    final chatResult = await _chatRepository.getChat(chatId);
    final chat = chatResult.getOrElse(
      () => throw const FormatException('Chat not found'),
    );
    final messagesResult = await _chatRepository.getMessages(chatId);
    final messages = messagesResult.getOrElse(
      () => throw const FormatException('Chat messages not found'),
    );

    final payload = {
      'type': 'playbook_chat_session',
      'version': 1,
      'exported_at': DateTime.now().toIso8601String(),
      'chat': {
        'title': chat.title,
        'summary': chat.summary,
        'character_ids': chat.characterIds,
        'world_book_ids': chat.worldBookIds,
        'created_at': chat.createdAt.toIso8601String(),
        'updated_at': chat.updatedAt.toIso8601String(),
      },
      'messages': messages.map(_messageToJson).toList(),
    };

    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  Future<String> exportSillyTavernJsonl(
    String chatId, {
    String userName = 'User',
    Map<String, String> speakerNames = const {},
  }) async {
    final chatResult = await _chatRepository.getChat(chatId);
    final chat = chatResult.getOrElse(
      () => throw const FormatException('Chat not found'),
    );
    final messagesResult = await _chatRepository.getMessages(chatId);
    final messages = messagesResult.getOrElse(
      () => throw const FormatException('Chat messages not found'),
    );
    final branchResult = await _chatRepository.getBranchMessages(chatId, null);
    final branchMessages = branchResult.getOrElse(() => messages);
    final defaultCharacterName =
        chat.characterIds
            .map((id) => speakerNames[id])
            .whereType<String>()
            .where((name) => name.trim().isNotEmpty)
            .firstOrNull ??
        'Assistant';

    final records = <Map<String, dynamic>>[
      {
        'user_name': userName,
        'character_name': defaultCharacterName,
        'chat_metadata': {
          'playbook': {
            'type': 'playbook_sillytavern_chat_jsonl',
            'version': 1,
            'title': chat.title,
            'summary': chat.summary,
            'character_ids': chat.characterIds,
            'world_book_ids': chat.worldBookIds,
          },
        },
      },
      ...branchMessages.map(
        (message) => _messageToSillyTavernJson(
          message,
          allMessages: messages,
          userName: userName,
          defaultCharacterName: defaultCharacterName,
          speakerNames: speakerNames,
        ),
      ),
    ];

    return records.map(jsonEncode).join('\n');
  }

  Future<String> exportSillyTavernGroup(
    String chatId, {
    Map<String, String> speakerNames = const {},
    GroupChatControl groupChatControl = const GroupChatControl(),
  }) async {
    final chatResult = await _chatRepository.getChat(chatId);
    final chat = chatResult.getOrElse(
      () => throw const FormatException('Chat not found'),
    );
    final groupName = chat.title?.trim().isNotEmpty == true
        ? chat.title!.trim()
        : _groupNameFromMembers(chat.characterIds, speakerNames);

    final payload = {
      'id': chat.id,
      'name': groupName,
      'members': chat.characterIds,
      'disabled_members': groupChatControl.disabledCharacterIds.toList(),
      'chat_id': chat.id,
      'chats': [chat.id],
      'activation_strategy': _sillyTavernActivationStrategy(
        groupChatControl.activationMode,
      ),
      'generation_mode': 0,
      'allow_self_responses': false,
      'auto_mode_delay': 5,
      'generation_mode_join_prefix': '',
      'generation_mode_join_suffix': '',
      'playbook': {
        'type': 'playbook_sillytavern_group',
        'version': 1,
        'title': chat.title,
        'summary': chat.summary,
        'character_ids': chat.characterIds,
        'world_book_ids': chat.worldBookIds,
        'member_names': {
          for (final id in chat.characterIds)
            if (speakerNames[id]?.trim().isNotEmpty ?? false)
              id: speakerNames[id]!.trim(),
        },
        'group_chat_control': {
          'activation_mode': groupChatControl.activationMode.name,
          'disabled_character_ids': groupChatControl.disabledCharacterIds
              .toList(),
        },
        'exported_at': DateTime.now().toIso8601String(),
      },
    };

    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  Future<String> importChat(String jsonContent) async {
    final decoded = _decodeJsonOrJsonl(jsonContent);
    if (decoded is _SillyTavernJsonlPayload) {
      return _importSillyTavernJsonlPayload(decoded);
    }
    if (decoded is! Map) {
      throw const FormatException('Chat session JSON must be an object');
    }
    final payload = Map<String, dynamic>.from(decoded);
    if (_isSillyTavernGroupPayload(payload)) {
      return _importSillyTavernGroupPayload(payload);
    }
    if (payload['type'] != 'playbook_chat_session') {
      throw const FormatException('Unsupported chat session type');
    }

    final chatJson = payload['chat'];
    final messageJson = payload['messages'];
    if (chatJson is! Map || messageJson is! List) {
      throw const FormatException('Invalid chat session payload');
    }

    final chatMap = Map<String, dynamic>.from(chatJson);
    final createResult = await _chatRepository.createChat(
      characterIds: _readStringList(chatMap['character_ids']),
      worldBookIds: _readStringList(chatMap['world_book_ids']),
    );
    final chat = createResult.getOrElse(
      () => throw const FormatException('Unable to create imported chat'),
    );
    await _chatRepository.updateChat(
      chat.copyWith(
        title: _readString(chatMap['title']),
        summary: _readString(chatMap['summary']),
        updatedAt: DateTime.now(),
      ),
    );

    final idMap = <String, String>{};
    for (final rawMessage in messageJson) {
      if (rawMessage is! Map) continue;
      final source = Map<String, dynamic>.from(rawMessage);
      final oldId = _readString(source['id']);
      if (oldId == null) continue;
      idMap[oldId] =
          'imported_${DateTime.now().microsecondsSinceEpoch}_${idMap.length}';
    }

    for (final rawMessage in messageJson) {
      if (rawMessage is! Map) continue;
      final source = Map<String, dynamic>.from(rawMessage);
      final oldId = _readString(source['id']);
      if (oldId == null || !idMap.containsKey(oldId)) continue;
      final oldParentId = _readString(source['parent_id']);
      final parentId = oldParentId == null ? null : idMap[oldParentId];
      final message = Message(
        id: idMap[oldId]!,
        chatId: chat.id,
        parentId: parentId,
        role: _readRole(source['role']),
        content: _readString(source['content']) ?? '',
        attachments: _readAttachments(source['attachments']),
        tokensUsed: _readInt(source['tokens_used']),
        createdAt: _readDate(source['created_at']) ?? DateTime.now(),
        isCanon: _readBool(source['is_canon']) ?? false,
        senderId: _readString(source['sender_id']),
      );
      await _chatRepository.saveMessage(message);
    }

    return chat.id;
  }

  Future<String> importSillyTavernJsonl(String jsonlContent) {
    return _importSillyTavernJsonlPayload(_parseSillyTavernJsonl(jsonlContent));
  }

  Map<String, dynamic> _messageToJson(Message message) {
    return {
      'id': message.id,
      'parent_id': message.parentId,
      'role': message.role.name,
      'content': message.content,
      'attachments': message.attachments
          ?.map(
            (attachment) => {
              'path': attachment.path,
              'mime_type': attachment.mimeType,
            },
          )
          .toList(),
      'tokens_used': message.tokensUsed,
      'created_at': message.createdAt.toIso8601String(),
      'is_canon': message.isCanon,
      'sender_id': message.senderId,
    };
  }

  Map<String, dynamic> _messageToSillyTavernJson(
    Message message, {
    required List<Message> allMessages,
    required String userName,
    required String defaultCharacterName,
    required Map<String, String> speakerNames,
  }) {
    final isUser = message.role == MessageRole.user;
    final isSystem = message.role == MessageRole.system;
    final siblings =
        allMessages
            .where(
              (candidate) =>
                  candidate.parentId == message.parentId &&
                  candidate.role == message.role,
            )
            .toList()
          ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final swipeIndex = siblings.indexWhere(
      (candidate) => candidate.id == message.id,
    );
    final swipes = siblings.length > 1
        ? siblings.map((candidate) => candidate.content).toList()
        : null;

    return {
      'name': _speakerNameForMessage(
        message,
        userName: userName,
        defaultCharacterName: defaultCharacterName,
        speakerNames: speakerNames,
      ),
      'is_user': isUser,
      'is_system': isSystem,
      'mes': message.content,
      'send_date': message.createdAt.toIso8601String(),
      ...swipes == null
          ? const <String, dynamic>{}
          : {'swipes': swipes, 'swipe_id': swipeIndex < 0 ? 0 : swipeIndex},
      'extra': {
        'playbook': {
          'id': message.id,
          'parent_id': message.parentId,
          'role': message.role.name,
          'sender_id': message.senderId,
          'is_canon': message.isCanon,
          'tokens_used': message.tokensUsed,
          'attachments': message.attachments
              ?.map(
                (attachment) => {
                  'path': attachment.path,
                  'mime_type': attachment.mimeType,
                },
              )
              .toList(),
        },
      },
    };
  }

  Object? _decodeJsonOrJsonl(String content) {
    try {
      return jsonDecode(content);
    } on FormatException {
      return _parseSillyTavernJsonl(content);
    }
  }

  _SillyTavernJsonlPayload _parseSillyTavernJsonl(String content) {
    final records = content
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .map((line) {
          final decoded = jsonDecode(line);
          if (decoded is! Map) {
            throw const FormatException('JSONL lines must be objects');
          }
          return Map<String, dynamic>.from(decoded);
        })
        .toList();
    if (records.isEmpty) {
      throw const FormatException('Chat JSONL is empty');
    }

    Map<String, dynamic> metadata = const {};
    String? userName;
    String? characterName;
    final first = records.first;
    final firstIsMessage =
        first.containsKey('mes') ||
        first.containsKey('is_user') ||
        first.containsKey('is_system');
    if (!firstIsMessage &&
        (first.containsKey('chat_metadata') ||
            first.containsKey('user_name') ||
            first.containsKey('character_name'))) {
      final header = records.removeAt(0);
      final rawMetadata = header['chat_metadata'];
      if (rawMetadata is Map) {
        metadata = Map<String, dynamic>.from(rawMetadata);
      }
      userName = _readString(header['user_name']);
      characterName = _readString(header['character_name']);
    }

    return _SillyTavernJsonlPayload(
      metadata: metadata,
      userName: userName,
      characterName: characterName,
      messages: records,
    );
  }

  Future<String> _importSillyTavernJsonlPayload(
    _SillyTavernJsonlPayload payload,
  ) async {
    final createResult = await _chatRepository.createChat(
      characterIds: const [],
    );
    final chat = createResult.getOrElse(
      () => throw const FormatException('Unable to create imported chat'),
    );
    final playbookMetadata = payload.metadata['playbook'];
    final playbookMap = playbookMetadata is Map
        ? Map<String, dynamic>.from(playbookMetadata)
        : const <String, dynamic>{};
    final title =
        _readString(playbookMap['title']) ??
        _readString(payload.metadata['title']) ??
        _readString(payload.metadata['chat_name']) ??
        'SillyTavern Import';
    final summary =
        _readString(playbookMap['summary']) ??
        'Imported from SillyTavern JSONL.';
    await _chatRepository.updateChat(
      chat.copyWith(title: title, summary: summary, updatedAt: DateTime.now()),
    );

    final idMap = <String, String>{};
    String? previousMainId;
    var lineIndex = 0;
    for (final record in payload.messages) {
      final playbook = _readPlaybookExtra(record);
      final role = _readSillyTavernRole(record, playbook['role']);
      final speakerName = _readString(record['name']);
      final senderId =
          _readString(playbook['sender_id']) ??
          _importedSpeakerSenderId(speakerName);
      final createdAt =
          _readSillyTavernDate(record['send_date']) ??
          DateTime.now().add(Duration(milliseconds: lineIndex));
      final sourceId = _readString(playbook['id']) ?? 'line_$lineIndex';
      final parentId =
          _readString(playbook['parent_id']).let(
            (sourceParentId) =>
                sourceParentId == null ? null : idMap[sourceParentId],
          ) ??
          previousMainId;
      final swipes = _readStringList(record['swipes']);
      final swipeIndex = _readInt(record['swipe_id']) ?? 0;
      final selectedContent = _selectedSwipeContent(
        swipes: swipes,
        swipeIndex: swipeIndex,
        fallback: _readString(record['mes']) ?? '',
      );
      final messageId =
          'st_${DateTime.now().microsecondsSinceEpoch}_${lineIndex}_0';
      final message = Message(
        id: messageId,
        chatId: chat.id,
        parentId: parentId,
        role: role,
        content: selectedContent,
        attachments: _readAttachments(playbook['attachments']),
        tokensUsed: _readInt(playbook['tokens_used']),
        createdAt: createdAt,
        isCanon: true,
        senderId: senderId,
      );
      await _chatRepository.saveMessage(message);
      idMap[sourceId] = messageId;

      var alternateIndex = 1;
      for (final swipe in swipes) {
        if (swipe == selectedContent) continue;
        final alternate = Message(
          id: 'st_${DateTime.now().microsecondsSinceEpoch}_${lineIndex}_$alternateIndex',
          chatId: chat.id,
          parentId: parentId,
          role: role,
          content: swipe,
          createdAt: createdAt.add(Duration(milliseconds: alternateIndex)),
          senderId: senderId,
        );
        await _chatRepository.saveMessage(alternate);
        alternateIndex += 1;
      }

      previousMainId = messageId;
      lineIndex += 1;
    }

    return chat.id;
  }

  Future<String> _importSillyTavernGroupPayload(
    Map<String, dynamic> payload,
  ) async {
    final playbook = payload['playbook'] is Map
        ? Map<String, dynamic>.from(payload['playbook'] as Map)
        : const <String, dynamic>{};
    final characterIds = _readStringList(playbook['character_ids']).isNotEmpty
        ? _readStringList(playbook['character_ids'])
        : _readStringList(payload['members']);
    final worldBookIds = _readStringList(playbook['world_book_ids']);

    final createResult = await _chatRepository.createChat(
      characterIds: characterIds,
      worldBookIds: worldBookIds,
    );
    final chat = createResult.getOrElse(
      () => throw const FormatException('Unable to create imported group chat'),
    );
    final title =
        _readString(playbook['title']) ??
        _readString(payload['name']) ??
        'SillyTavern Group';
    final importedSummary =
        _readString(playbook['summary']) ??
        _readString(payload['scenario']) ??
        'Imported from SillyTavern group JSON.';
    await _chatRepository.updateChat(
      chat.copyWith(
        title: title,
        summary: importedSummary,
        updatedAt: DateTime.now(),
      ),
    );

    return chat.id;
  }

  bool _isSillyTavernGroupPayload(Map<String, dynamic> payload) {
    return payload['members'] is List &&
        (payload.containsKey('chat_id') ||
            payload.containsKey('chats') ||
            payload.containsKey('disabled_members') ||
            payload.containsKey('activation_strategy'));
  }

  Map<String, dynamic> _readPlaybookExtra(Map<String, dynamic> record) {
    final extra = record['extra'];
    if (extra is! Map) return const {};
    final playbook = extra['playbook'];
    if (playbook is! Map) return const {};
    return Map<String, dynamic>.from(playbook);
  }

  MessageRole _readSillyTavernRole(
    Map<String, dynamic> record,
    Object? playbookRole,
  ) {
    final fromPlaybook = _readRole(playbookRole);
    if (playbookRole != null) return fromPlaybook;
    if (_readBool(record['is_system']) ?? false) return MessageRole.system;
    if (_readBool(record['is_user']) ?? false) return MessageRole.user;
    return MessageRole.assistant;
  }

  String _selectedSwipeContent({
    required List<String> swipes,
    required int swipeIndex,
    required String fallback,
  }) {
    if (swipes.isEmpty) return fallback;
    if (swipeIndex >= 0 && swipeIndex < swipes.length) {
      return swipes[swipeIndex];
    }
    return fallback.isNotEmpty ? fallback : swipes.first;
  }

  String? _importedSpeakerSenderId(String? speakerName) {
    if (speakerName == null || speakerName.trim().isEmpty) return null;
    return 'st:${speakerName.trim()}';
  }

  String _speakerNameForMessage(
    Message message, {
    required String userName,
    required String defaultCharacterName,
    required Map<String, String> speakerNames,
  }) {
    final importedName = _importedSpeakerName(message.senderId);
    if (importedName != null) return importedName;
    if (message.senderId == 'dm') return 'DM';
    if (message.senderId != null &&
        (speakerNames[message.senderId]?.trim().isNotEmpty ?? false)) {
      return speakerNames[message.senderId!]!;
    }
    if (message.role == MessageRole.user) return userName;
    if (message.role == MessageRole.system) return 'System';
    return defaultCharacterName;
  }

  String? _importedSpeakerName(String? senderId) {
    if (senderId == null || !senderId.startsWith('st:')) return null;
    final name = senderId.substring(3).trim();
    return name.isEmpty ? null : name;
  }

  String _groupNameFromMembers(
    List<String> characterIds,
    Map<String, String> speakerNames,
  ) {
    final names = characterIds
        .map((id) => speakerNames[id])
        .whereType<String>()
        .where((name) => name.trim().isNotEmpty)
        .take(3)
        .join(', ');
    return names.isEmpty ? 'Playbook Group' : 'Group: $names';
  }

  int _sillyTavernActivationStrategy(GroupChatActivationMode mode) {
    return switch (mode) {
      GroupChatActivationMode.natural => 0,
      GroupChatActivationMode.list || GroupChatActivationMode.order => 1,
    };
  }

  List<String> _readStringList(Object? value) {
    if (value is List) {
      return value
          .map((item) => item.toString())
          .where((item) => item.isNotEmpty)
          .toList();
    }
    return const [];
  }

  String? _readString(Object? value) {
    if (value is String && value.trim().isNotEmpty) return value;
    return null;
  }

  int? _readInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  bool? _readBool(Object? value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      final normalized = value.toLowerCase().trim();
      if (['true', '1', 'yes'].contains(normalized)) return true;
      if (['false', '0', 'no'].contains(normalized)) return false;
    }
    return null;
  }

  DateTime? _readDate(Object? value) {
    if (value is! String) return null;
    return DateTime.tryParse(value);
  }

  MessageRole _readRole(Object? value) {
    final name = value is String ? value : MessageRole.user.name;
    return MessageRole.values.firstWhere(
      (role) => role.name == name,
      orElse: () => MessageRole.user,
    );
  }

  DateTime? _readSillyTavernDate(Object? value) {
    if (value is num) {
      return DateTime.fromMillisecondsSinceEpoch(value.toInt());
    }
    if (value is String) {
      final parsedDate = DateTime.tryParse(value);
      if (parsedDate != null) return parsedDate;
      final parsedInt = int.tryParse(value);
      if (parsedInt != null) {
        return DateTime.fromMillisecondsSinceEpoch(parsedInt);
      }
    }
    return null;
  }

  List<MessageAttachment>? _readAttachments(Object? value) {
    if (value is! List) return null;
    final attachments = value
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .map(
          (item) => MessageAttachment(
            path: item['path'] as String? ?? '',
            mimeType:
                item['mime_type'] as String? ?? 'application/octet-stream',
          ),
        )
        .where((attachment) => attachment.path.isNotEmpty)
        .toList();
    return attachments.isEmpty ? null : attachments;
  }
}

class _SillyTavernJsonlPayload {
  final Map<String, dynamic> metadata;
  final String? userName;
  final String? characterName;
  final List<Map<String, dynamic>> messages;

  const _SillyTavernJsonlPayload({
    required this.metadata,
    required this.userName,
    required this.characterName,
    required this.messages,
  });
}

extension _NullableLet<T extends Object> on T? {
  R? let<R>(R? Function(T? value) transform) => transform(this);
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull {
    final iterator = this.iterator;
    if (iterator.moveNext()) return iterator.current;
    return null;
  }
}
