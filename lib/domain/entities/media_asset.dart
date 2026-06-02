import 'package:equatable/equatable.dart';

enum MediaAssetType { background, sprite, gallery }

class MediaAsset extends Equatable {
  final String id;
  final MediaAssetType type;
  final String title;
  final String dataUri;
  final String mimeType;
  final DateTime createdAt;

  const MediaAsset({
    required this.id,
    required this.type,
    required this.title,
    required this.dataUri,
    required this.mimeType,
    required this.createdAt,
  });

  MediaAsset copyWith({
    MediaAssetType? type,
    String? title,
    String? dataUri,
    String? mimeType,
    DateTime? createdAt,
  }) {
    return MediaAsset(
      id: id,
      type: type ?? this.type,
      title: title ?? this.title,
      dataUri: dataUri ?? this.dataUri,
      mimeType: mimeType ?? this.mimeType,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'type': type.name,
      'title': title,
      'data_uri': dataUri,
      'mime_type': mimeType,
      'created_at': createdAt.toIso8601String(),
    };
  }

  static MediaAsset fromJson(Map<String, dynamic> json) {
    final typeName = json['type'] as String? ?? MediaAssetType.gallery.name;
    return MediaAsset(
      id: json['id'] as String? ?? 'asset',
      type: MediaAssetType.values.firstWhere(
        (type) => type.name == typeName,
        orElse: () => MediaAssetType.gallery,
      ),
      title: json['title'] as String? ?? 'Asset',
      dataUri: json['data_uri'] as String? ?? '',
      mimeType: json['mime_type'] as String? ?? 'image/png',
      createdAt:
          DateTime.tryParse(json['created_at'] as String? ?? '') ??
          DateTime.now(),
    );
  }

  @override
  List<Object?> get props => [id, type, title, dataUri, mimeType, createdAt];
}
