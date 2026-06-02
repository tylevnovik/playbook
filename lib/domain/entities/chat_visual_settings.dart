import 'package:equatable/equatable.dart';

class ChatVisualSettings extends Equatable {
  final String chatId;
  final String? backgroundAssetId;

  const ChatVisualSettings({required this.chatId, this.backgroundAssetId});

  ChatVisualSettings copyWith({
    String? backgroundAssetId,
    bool clearBackgroundAsset = false,
  }) {
    return ChatVisualSettings(
      chatId: chatId,
      backgroundAssetId: clearBackgroundAsset
          ? null
          : backgroundAssetId ?? this.backgroundAssetId,
    );
  }

  Map<String, dynamic> toJson() {
    return {'chat_id': chatId, 'background_asset_id': backgroundAssetId};
  }

  static ChatVisualSettings fromJson(Map<String, dynamic> json) {
    final backgroundAssetId = (json['background_asset_id'] as String?)?.trim();
    return ChatVisualSettings(
      chatId: (json['chat_id'] as String? ?? '').trim(),
      backgroundAssetId: backgroundAssetId == null || backgroundAssetId.isEmpty
          ? null
          : backgroundAssetId,
    );
  }

  @override
  List<Object?> get props => [chatId, backgroundAssetId];
}
