import 'package:equatable/equatable.dart';

class QuickReply extends Equatable {
  final String id;
  final String title;
  final String content;
  final bool isBuiltIn;

  const QuickReply({
    required this.id,
    required this.title,
    required this.content,
    this.isBuiltIn = false,
  });

  QuickReply copyWith({
    String? id,
    String? title,
    String? content,
    bool? isBuiltIn,
  }) {
    return QuickReply(
      id: id ?? this.id,
      title: title ?? this.title,
      content: content ?? this.content,
      isBuiltIn: isBuiltIn ?? this.isBuiltIn,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'content': content,
      'is_built_in': isBuiltIn,
    };
  }

  static QuickReply fromJson(Map<String, dynamic> json) {
    return QuickReply(
      id: json['id'] as String? ?? 'quick_reply',
      title: json['title'] as String? ?? 'Quick Reply',
      content: json['content'] as String? ?? '',
      isBuiltIn: json['is_built_in'] as bool? ?? false,
    );
  }

  static List<QuickReply> builtInReplies() {
    return const [
      QuickReply(
        id: 'builtin_continue',
        title: 'Continue',
        content: '请自然续写上一段，保持当前节奏和人物状态。',
        isBuiltIn: true,
      ),
      QuickReply(
        id: 'builtin_narrate',
        title: 'DM narration',
        content: '/dm 请推进场景，只写旁白、环境变化和行动后果。',
        isBuiltIn: true,
      ),
      QuickReply(
        id: 'builtin_character_beat',
        title: 'Character beat',
        content: '请让 {{char}} 根据当前情境做出一小段自然回应。',
        isBuiltIn: true,
      ),
    ];
  }

  @override
  List<Object?> get props => [id, title, content, isBuiltIn];
}
