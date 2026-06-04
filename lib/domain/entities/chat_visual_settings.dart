import 'package:equatable/equatable.dart';

class ChatVisualSettings extends Equatable {
  final String chatId;
  final String? backgroundAssetId;
  final Map<String, String> spriteAssetIdsByCharacterId;

  const ChatVisualSettings({
    required this.chatId,
    this.backgroundAssetId,
    this.spriteAssetIdsByCharacterId = const {},
  });

  ChatVisualSettings copyWith({
    String? backgroundAssetId,
    Map<String, String>? spriteAssetIdsByCharacterId,
    bool clearBackgroundAsset = false,
  }) {
    return ChatVisualSettings(
      chatId: chatId,
      backgroundAssetId: clearBackgroundAsset
          ? null
          : backgroundAssetId ?? this.backgroundAssetId,
      spriteAssetIdsByCharacterId:
          spriteAssetIdsByCharacterId ?? this.spriteAssetIdsByCharacterId,
    );
  }

  bool get hasVisualData =>
      backgroundAssetId != null || spriteAssetIdsByCharacterId.isNotEmpty;

  Map<String, dynamic> toJson() {
    return {
      'chat_id': chatId,
      'background_asset_id': backgroundAssetId,
      'sprite_asset_ids_by_character_id': spriteAssetIdsByCharacterId,
    };
  }

  static ChatVisualSettings fromJson(Map<String, dynamic> json) {
    final backgroundAssetId = (json['background_asset_id'] as String?)?.trim();
    return ChatVisualSettings(
      chatId: (json['chat_id'] as String? ?? '').trim(),
      backgroundAssetId: backgroundAssetId == null || backgroundAssetId.isEmpty
          ? null
          : backgroundAssetId,
      spriteAssetIdsByCharacterId: _stringMap(
        json['sprite_asset_ids_by_character_id'],
      ),
    );
  }

  static Map<String, String> _stringMap(Object? value) {
    if (value is! Map) return const {};
    final result = <String, String>{};
    for (final entry in value.entries) {
      final key = entry.key.toString().trim();
      final item = entry.value.toString().trim();
      if (key.isEmpty || item.isEmpty) continue;
      result[key] = item;
    }
    return result;
  }

  @override
  List<Object?> get props => [
    chatId,
    backgroundAssetId,
    spriteAssetIdsByCharacterId,
  ];
}
