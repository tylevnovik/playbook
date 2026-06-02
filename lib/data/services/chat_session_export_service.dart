import 'dart:convert';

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

  Future<String> importChat(String jsonContent) async {
    final decoded = jsonDecode(jsonContent);
    if (decoded is! Map) {
      throw const FormatException('Chat session JSON must be an object');
    }
    final payload = Map<String, dynamic>.from(decoded);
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
