import '../../domain/entities/media_asset.dart';
import '../../domain/entities/message.dart';

String mediaAssetBase64Payload(MediaAsset asset) {
  final dataUri = asset.dataUri.trim();
  final commaIndex = dataUri.indexOf(',');
  if (dataUri.startsWith('data:') && commaIndex != -1) {
    return dataUri.substring(commaIndex + 1).trim();
  }
  return dataUri;
}

MessageAttachment mediaAssetToMessageAttachment(MediaAsset asset) {
  return MessageAttachment(
    path: mediaAssetBase64Payload(asset),
    mimeType: asset.mimeType,
  );
}
