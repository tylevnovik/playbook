import 'package:equatable/equatable.dart';

import 'group_chat_control.dart';

class Chat extends Equatable {
  final String id;
  final List<String> characterIds;
  final List<String> worldBookIds;
  final String? title;
  final String? summary;
  final GroupChatControl groupChatControl;
  final DateTime createdAt;
  final DateTime updatedAt;

  const Chat({
    required this.id,
    required this.characterIds,
    required this.worldBookIds,
    this.title,
    this.summary,
    this.groupChatControl = const GroupChatControl(),
    required this.createdAt,
    required this.updatedAt,
  });

  Chat copyWith({
    List<String>? characterIds,
    List<String>? worldBookIds,
    String? title,
    String? summary,
    GroupChatControl? groupChatControl,
    DateTime? updatedAt,
  }) {
    return Chat(
      id: id,
      characterIds: characterIds ?? this.characterIds,
      worldBookIds: worldBookIds ?? this.worldBookIds,
      title: title ?? this.title,
      summary: summary ?? this.summary,
      groupChatControl: groupChatControl ?? this.groupChatControl,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [
    id,
    characterIds,
    worldBookIds,
    title,
    summary,
    groupChatControl,
    createdAt,
    updatedAt,
  ];
}
