import 'dart:convert';

import '../../domain/entities/chat.dart';
import '../../domain/entities/group_chat_control.dart';

class ChatModel {
  static Chat fromMap(Map<String, dynamic> map) {
    return Chat(
      id: map['id'] as String,
      characterIds: map['character_ids'] != null
          ? List<String>.from(map['character_ids'] as List)
          : [],
      worldBookIds: map['world_book_ids'] != null
          ? List<String>.from(map['world_book_ids'] as List)
          : [],
      title: map['title'] as String?,
      summary: map['summary'] as String?,
      groupChatControl: _groupChatControlFromMap(map['group_chat_control']),
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }

  static Map<String, dynamic> toMap(Chat chat) {
    return {
      'id': chat.id,
      'character_ids': chat.characterIds,
      'world_book_ids': chat.worldBookIds,
      'title': chat.title,
      'summary': chat.summary,
      'group_chat_control': jsonEncode(chat.groupChatControl.toJson()),
      'created_at': chat.createdAt.toIso8601String(),
      'updated_at': chat.updatedAt.toIso8601String(),
    };
  }

  static GroupChatControl _groupChatControlFromMap(Object? value) {
    if (value is! String || value.trim().isEmpty) {
      return const GroupChatControl();
    }
    try {
      return GroupChatControl.fromJson(jsonDecode(value));
    } catch (_) {
      return const GroupChatControl();
    }
  }
}
