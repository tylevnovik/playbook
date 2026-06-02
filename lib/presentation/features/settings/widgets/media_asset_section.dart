import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../../domain/entities/media_asset.dart';
import '../../../common/widgets/adaptive_image.dart';

class MediaAssetSection extends StatefulWidget {
  final List<MediaAsset> assets;
  final void Function(MediaAsset) onAddAsset;
  final void Function(MediaAsset) onSaveAsset;
  final void Function(String) onDeleteAsset;

  const MediaAssetSection({
    super.key,
    required this.assets,
    required this.onAddAsset,
    required this.onSaveAsset,
    required this.onDeleteAsset,
  });

  @override
  State<MediaAssetSection> createState() => _MediaAssetSectionState();
}

class _MediaAssetSectionState extends State<MediaAssetSection> {
  MediaAssetType _newAssetType = MediaAssetType.background;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    loc.get('mediaAssetsTitle'),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                FilledButton.icon(
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: Text(loc.get('importMediaAsset')),
                  onPressed: _pickAsset,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              loc.get('mediaAssetsHelp'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<MediaAssetType>(
              initialValue: _newAssetType,
              decoration: InputDecoration(labelText: loc.get('assetType')),
              items: MediaAssetType.values.map((type) {
                return DropdownMenuItem(
                  value: type,
                  child: Text(_assetTypeLabel(loc, type)),
                );
              }).toList(),
              onChanged: (value) {
                if (value != null) setState(() => _newAssetType = value);
              },
            ),
            const SizedBox(height: 16),
            if (widget.assets.isEmpty)
              Text(
                loc.get('noMediaAssets'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              )
            else
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: widget.assets.map((asset) {
                  return _MediaAssetCard(
                    asset: asset,
                    label: _assetTypeLabel(loc, asset.type),
                    onChangeType: (type) =>
                        widget.onSaveAsset(asset.copyWith(type: type)),
                    onDelete: () => widget.onDeleteAsset(asset.id),
                  );
                }).toList(),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickAsset() async {
    final picker = ImagePicker();
    final image = await picker.pickImage(source: ImageSource.gallery);
    if (image == null) return;

    final bytes = await image.readAsBytes();
    final mimeType = image.mimeType ?? _mimeTypeFromPath(image.path);
    final title = image.name.trim().isEmpty
        ? 'Asset ${widget.assets.length + 1}'
        : image.name.trim();
    widget.onAddAsset(
      MediaAsset(
        id: 'asset_${DateTime.now().millisecondsSinceEpoch}',
        type: _newAssetType,
        title: title,
        dataUri: 'data:$mimeType;base64,${base64Encode(bytes)}',
        mimeType: mimeType,
        createdAt: DateTime.now(),
      ),
    );
  }

  String _assetTypeLabel(AppLocalizations loc, MediaAssetType type) {
    return switch (type) {
      MediaAssetType.background => loc.get('assetTypeBackground'),
      MediaAssetType.sprite => loc.get('assetTypeSprite'),
      MediaAssetType.gallery => loc.get('assetTypeGallery'),
    };
  }
}

class _MediaAssetCard extends StatelessWidget {
  final MediaAsset asset;
  final String label;
  final void Function(MediaAssetType) onChangeType;
  final VoidCallback onDelete;

  const _MediaAssetCard({
    required this.asset,
    required this.label,
    required this.onChangeType,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;

    return SizedBox(
      width: 180,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: theme.colorScheme.outlineVariant),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Padding(
          padding: const EdgeInsets.all(8.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 16 / 10,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image(
                    image: adaptiveImageProvider(asset.dataUri)!,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                asset.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge,
              ),
              const SizedBox(height: 4),
              DropdownButtonFormField<MediaAssetType>(
                initialValue: asset.type,
                isDense: true,
                decoration: InputDecoration(labelText: loc.get('assetType')),
                items: MediaAssetType.values.map((type) {
                  return DropdownMenuItem(
                    value: type,
                    child: Text(_assetTypeLabel(loc, type)),
                  );
                }).toList(),
                onChanged: (value) {
                  if (value != null) onChangeType(value);
                },
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Chip(
                    label: Text(label),
                    visualDensity: VisualDensity.compact,
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: loc.get('delete'),
                    onPressed: onDelete,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _assetTypeLabel(AppLocalizations loc, MediaAssetType type) {
    return switch (type) {
      MediaAssetType.background => loc.get('assetTypeBackground'),
      MediaAssetType.sprite => loc.get('assetTypeSprite'),
      MediaAssetType.gallery => loc.get('assetTypeGallery'),
    };
  }
}

String _mimeTypeFromPath(String path) {
  final lower = path.toLowerCase();
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.webp')) return 'image/webp';
  if (lower.endsWith('.gif')) return 'image/gif';
  return 'image/jpeg';
}
