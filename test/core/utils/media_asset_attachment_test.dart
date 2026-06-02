import 'package:flutter_test/flutter_test.dart';

import 'package:playbook/core/utils/media_asset_attachment.dart';
import 'package:playbook/domain/entities/media_asset.dart';

void main() {
  test('mediaAssetToMessageAttachment strips data uri prefix', () {
    final asset = MediaAsset(
      id: 'asset1',
      type: MediaAssetType.gallery,
      title: 'Map',
      dataUri: 'data:image/png;base64,aGVsbG8=',
      mimeType: 'image/png',
      createdAt: DateTime(2026, 6, 3),
    );

    final attachment = mediaAssetToMessageAttachment(asset);

    expect(attachment.path, 'aGVsbG8=');
    expect(attachment.mimeType, 'image/png');
  });

  test('mediaAssetBase64Payload preserves raw base64 payloads', () {
    final asset = MediaAsset(
      id: 'asset2',
      type: MediaAssetType.gallery,
      title: 'Raw',
      dataUri: 'YWJj',
      mimeType: 'image/jpeg',
      createdAt: DateTime(2026, 6, 3),
    );

    expect(mediaAssetBase64Payload(asset), 'YWJj');
  });
}
