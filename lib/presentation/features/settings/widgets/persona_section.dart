import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../../domain/entities/persona.dart';
import '../../../common/widgets/adaptive_image.dart';

class PersonaSection extends StatelessWidget {
  final List<UserPersona> personas;
  final String defaultPersonaId;
  final void Function(UserPersona) onSavePersona;
  final void Function(UserPersona) onAddPersona;
  final void Function(String) onDeletePersona;
  final void Function(String) onSetDefaultPersona;

  const PersonaSection({
    super.key,
    required this.personas,
    required this.defaultPersonaId,
    required this.onSavePersona,
    required this.onAddPersona,
    required this.onDeletePersona,
    required this.onSetDefaultPersona,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    loc.get('personaSectionTitle'),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                FilledButton.icon(
                  icon: const Icon(Icons.add),
                  label: Text(loc.get('addPersona')),
                  onPressed: () => _addPersona(context),
                ),
              ],
            ),
            const SizedBox(height: 16),
            ...personas.map(
              (persona) => _PersonaTile(
                persona: persona,
                isDefault: persona.id == defaultPersonaId,
                onEdit: () => _showPersonaDialog(context, persona),
                onDelete: persona.isBuiltIn
                    ? null
                    : () => onDeletePersona(persona.id),
                onSetDefault: () => onSetDefaultPersona(persona.id),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _addPersona(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final persona = UserPersona(
      id: 'persona_${DateTime.now().millisecondsSinceEpoch}',
      name: loc.get('newPersonaName'),
    );
    _showPersonaDialog(context, persona, isNew: true);
  }

  void _showPersonaDialog(
    BuildContext context,
    UserPersona persona, {
    bool isNew = false,
  }) {
    final loc = AppLocalizations.of(context)!;
    final nameController = TextEditingController(text: persona.name);
    final descriptionController = TextEditingController(
      text: persona.description,
    );
    String? avatarPath = persona.avatarPath;

    Future<void> pickAvatar(StateSetter setDialogState) async {
      final picker = ImagePicker();
      final image = await picker.pickImage(source: ImageSource.gallery);
      if (image == null) return;
      final bytes = await image.readAsBytes();
      final mimeType = image.mimeType ?? _mimeTypeFromPath(image.path);
      setDialogState(() {
        avatarPath = 'data:$mimeType;base64,${base64Encode(bytes)}';
      });
    }

    void save(BuildContext dialogContext) {
      final name = nameController.text.trim();
      if (name.isEmpty) return;
      final savedPersona = persona.copyWith(
        name: name,
        description: descriptionController.text.trim(),
        avatarPath: avatarPath,
        clearAvatarPath: avatarPath == null,
      );
      if (isNew) {
        onAddPersona(savedPersona);
      } else {
        onSavePersona(savedPersona);
      }
      Navigator.pop(dialogContext);
    }

    showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final theme = Theme.of(context);
          final hasAvatar = avatarPath != null && avatarPath!.trim().isNotEmpty;
          return AlertDialog(
            title: Text(loc.get('editPersona')),
            content: SizedBox(
              width: 520,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 32,
                        backgroundColor: theme.colorScheme.tertiaryContainer,
                        backgroundImage: adaptiveImageProvider(avatarPath),
                        child: hasAvatar
                            ? null
                            : Text(
                                persona.name.isEmpty
                                    ? '?'
                                    : persona.name[0].toUpperCase(),
                                style: TextStyle(
                                  color: theme.colorScheme.onTertiaryContainer,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                      ),
                      const SizedBox(width: 12),
                      FilledButton.tonalIcon(
                        icon: const Icon(Icons.image_outlined),
                        label: Text(loc.get('tapToChangeAvatar')),
                        onPressed: () => pickAvatar(setDialogState),
                      ),
                      if (hasAvatar) ...[
                        const SizedBox(width: 8),
                        IconButton(
                          icon: const Icon(Icons.delete_outline),
                          tooltip: loc.get('removeAvatar'),
                          onPressed: () {
                            setDialogState(() {
                              avatarPath = null;
                            });
                          },
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: nameController,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: loc.get('personaName'),
                    ),
                    onSubmitted: (_) => save(dialogContext),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: descriptionController,
                    minLines: 4,
                    maxLines: 6,
                    decoration: InputDecoration(
                      labelText: loc.get('personaDescription'),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(loc.get('cancel')),
              ),
              FilledButton(
                onPressed: () => save(dialogContext),
                child: Text(loc.get('save')),
              ),
            ],
          );
        },
      ),
    ).whenComplete(() {
      nameController.dispose();
      descriptionController.dispose();
    });
  }

  String _mimeTypeFromPath(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.gif')) return 'image/gif';
    return 'image/jpeg';
  }
}

class _PersonaTile extends StatelessWidget {
  final UserPersona persona;
  final bool isDefault;
  final VoidCallback onEdit;
  final VoidCallback? onDelete;
  final VoidCallback onSetDefault;

  const _PersonaTile({
    required this.persona,
    required this.isDefault,
    required this.onEdit,
    required this.onDelete,
    required this.onSetDefault,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;
    final hasAvatar =
        persona.avatarPath != null && persona.avatarPath!.trim().isNotEmpty;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        backgroundColor: theme.colorScheme.tertiaryContainer,
        backgroundImage: adaptiveImageProvider(persona.avatarPath),
        child: hasAvatar
            ? null
            : Text(
                persona.name.isEmpty ? '?' : persona.name[0].toUpperCase(),
                style: TextStyle(color: theme.colorScheme.onTertiaryContainer),
              ),
      ),
      title: Row(
        children: [
          Flexible(child: Text(persona.name, overflow: TextOverflow.ellipsis)),
          if (isDefault) ...[
            const SizedBox(width: 8),
            Chip(
              label: Text(loc.get('defaultPersona')),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ],
      ),
      subtitle: Text(
        persona.description.isEmpty
            ? loc.get('personaNoDescription')
            : persona.description,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Wrap(
        spacing: 4,
        children: [
          if (!isDefault)
            IconButton(
              icon: const Icon(Icons.star_border),
              tooltip: loc.get('setDefaultPersona'),
              onPressed: onSetDefault,
            ),
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: loc.get('edit'),
            onPressed: onEdit,
          ),
          if (onDelete != null)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: loc.get('delete'),
              onPressed: onDelete,
            ),
        ],
      ),
    );
  }
}
