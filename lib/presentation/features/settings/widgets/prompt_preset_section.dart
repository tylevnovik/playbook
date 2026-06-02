import 'package:flutter/material.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../../domain/entities/prompt_preset.dart';

class PromptPresetSection extends StatefulWidget {
  final List<PromptPreset> promptPresets;
  final String defaultPromptPresetId;
  final void Function(PromptPreset) onSavePreset;
  final void Function(PromptPreset) onAddPreset;
  final void Function(String) onDeletePreset;
  final void Function(String) onSetDefaultPreset;
  final void Function(PromptPreset) onExportPreset;
  final VoidCallback onImportPreset;

  const PromptPresetSection({
    super.key,
    required this.promptPresets,
    required this.defaultPromptPresetId,
    required this.onSavePreset,
    required this.onAddPreset,
    required this.onDeletePreset,
    required this.onSetDefaultPreset,
    required this.onExportPreset,
    required this.onImportPreset,
  });

  @override
  State<PromptPresetSection> createState() => _PromptPresetSectionState();
}

class _PromptPresetSectionState extends State<PromptPresetSection> {
  String? _editingPresetId;

  @override
  void didUpdateWidget(covariant PromptPresetSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_editingPresetId == null ||
        !widget.promptPresets.any((preset) => preset.id == _editingPresetId)) {
      _editingPresetId = widget.defaultPromptPresetId;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;
    final presets = widget.promptPresets;
    final editingId = _editingPresetId ?? widget.defaultPromptPresetId;
    final editingPreset = presets.firstWhere(
      (preset) => preset.id == editingId,
      orElse: () => presets.first,
    );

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
                    loc.get('promptPresetTitle'),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.upload_file_outlined),
                  tooltip: loc.get('importPromptPreset'),
                  onPressed: widget.onImportPreset,
                ),
                FilledButton.icon(
                  icon: const Icon(Icons.add),
                  label: Text(loc.get('addPromptPreset')),
                  onPressed: _addPreset,
                ),
              ],
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              key: ValueKey('default_prompt_${widget.defaultPromptPresetId}'),
              initialValue: widget.defaultPromptPresetId,
              decoration: InputDecoration(
                labelText: loc.get('defaultPromptPreset'),
              ),
              items: presets.map((preset) {
                return DropdownMenuItem(
                  value: preset.id,
                  child: Text(preset.name),
                );
              }).toList(),
              onChanged: (val) {
                if (val == null) return;
                widget.onSetDefaultPreset(val);
                setState(() => _editingPresetId = val);
              },
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: presets.map((preset) {
                return ChoiceChip(
                  selected: preset.id == editingPreset.id,
                  avatar: Icon(
                    preset.id == widget.defaultPromptPresetId
                        ? Icons.star
                        : preset.isBuiltIn
                        ? Icons.lock_outline
                        : Icons.tune_outlined,
                    size: 16,
                  ),
                  label: Text(preset.name),
                  onSelected: (_) =>
                      setState(() => _editingPresetId = preset.id),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            _PromptPresetEditor(
              key: ValueKey(editingPreset.id),
              preset: editingPreset,
              isDefault: editingPreset.id == widget.defaultPromptPresetId,
              onSavePreset: widget.onSavePreset,
              onDeletePreset: editingPreset.isBuiltIn
                  ? null
                  : () => widget.onDeletePreset(editingPreset.id),
              onSetDefault: () => widget.onSetDefaultPreset(editingPreset.id),
              onDuplicate: () => _duplicatePreset(editingPreset),
              onExportPreset: () => widget.onExportPreset(editingPreset),
            ),
          ],
        ),
      ),
    );
  }

  void _addPreset() {
    final loc = AppLocalizations.of(context)!;
    final preset = PromptPreset(
      id: 'prompt_${DateTime.now().millisecondsSinceEpoch}',
      name: loc.get('customPromptPreset'),
      description: '',
      contextTemplate: PromptPreset.defaultContextTemplate,
      instructTemplate: PromptPreset.defaultInstructTemplate,
    );
    widget.onAddPreset(preset);
    setState(() => _editingPresetId = preset.id);
  }

  void _duplicatePreset(PromptPreset source) {
    final loc = AppLocalizations.of(context)!;
    final preset = source.copyWith(
      id: 'prompt_${DateTime.now().millisecondsSinceEpoch}',
      name: '${source.name} ${loc.get('copySuffix')}',
      isBuiltIn: false,
    );
    widget.onAddPreset(preset);
    setState(() => _editingPresetId = preset.id);
  }
}

class _PromptPresetEditor extends StatefulWidget {
  final PromptPreset preset;
  final bool isDefault;
  final void Function(PromptPreset) onSavePreset;
  final VoidCallback? onDeletePreset;
  final VoidCallback onSetDefault;
  final VoidCallback onDuplicate;
  final VoidCallback onExportPreset;

  const _PromptPresetEditor({
    super.key,
    required this.preset,
    required this.isDefault,
    required this.onSavePreset,
    required this.onDeletePreset,
    required this.onSetDefault,
    required this.onDuplicate,
    required this.onExportPreset,
  });

  @override
  State<_PromptPresetEditor> createState() => _PromptPresetEditorState();
}

class _PromptPresetEditorState extends State<_PromptPresetEditor> {
  late final TextEditingController _nameController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _contextController;
  late final TextEditingController _instructController;
  late final TextEditingController _systemController;
  late final TextEditingController _separatorController;
  late final TextEditingController _stopController;
  late final TextEditingController _macrosController;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.preset.name);
    _descriptionController = TextEditingController(
      text: widget.preset.description,
    );
    _contextController = TextEditingController(
      text: widget.preset.contextTemplate,
    );
    _instructController = TextEditingController(
      text: widget.preset.instructTemplate,
    );
    _systemController = TextEditingController(text: widget.preset.systemPrompt);
    _separatorController = TextEditingController(
      text: widget.preset.exampleSeparator,
    );
    _stopController = TextEditingController(
      text: widget.preset.stopStrings.join('\n'),
    );
    _macrosController = TextEditingController(
      text: widget.preset.macros.entries
          .map((entry) => '${entry.key}=${entry.value}')
          .join('\n'),
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    _contextController.dispose();
    _instructController.dispose();
    _systemController.dispose();
    _separatorController.dispose();
    _stopController.dispose();
    _macrosController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;
    final readOnly = widget.preset.isBuiltIn;

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.preset.name,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (!widget.isDefault)
                  IconButton(
                    icon: const Icon(Icons.star_border),
                    tooltip: loc.get('setDefaultPromptPreset'),
                    onPressed: widget.onSetDefault,
                  ),
                IconButton(
                  icon: const Icon(Icons.copy_outlined),
                  tooltip: loc.get('duplicate'),
                  onPressed: widget.onDuplicate,
                ),
                IconButton(
                  icon: const Icon(Icons.download_outlined),
                  tooltip: loc.get('exportPromptPreset'),
                  onPressed: widget.onExportPreset,
                ),
                if (widget.onDeletePreset != null)
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: loc.get('delete'),
                    onPressed: widget.onDeletePreset,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              loc.get('promptPresetVariables'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _nameController,
              enabled: !readOnly,
              decoration: InputDecoration(labelText: loc.get('presetName')),
              onChanged: (_) => _save(),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _descriptionController,
              enabled: !readOnly,
              decoration: InputDecoration(
                labelText: loc.get('presetDescription'),
              ),
              onChanged: (_) => _save(),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _contextController,
              enabled: !readOnly,
              minLines: 8,
              maxLines: 12,
              decoration: InputDecoration(
                labelText: loc.get('contextTemplate'),
              ),
              onChanged: (_) => _save(),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _instructController,
              enabled: !readOnly,
              decoration: InputDecoration(
                labelText: loc.get('instructTemplate'),
              ),
              onChanged: (_) => _save(),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _systemController,
              enabled: !readOnly,
              minLines: 2,
              maxLines: 5,
              decoration: InputDecoration(
                labelText: loc.get('presetSystemPrompt'),
              ),
              onChanged: (_) => _save(),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _separatorController,
              enabled: !readOnly,
              decoration: InputDecoration(
                labelText: loc.get('exampleSeparator'),
              ),
              onChanged: (_) => _save(),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _stopController,
              enabled: !readOnly,
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: loc.get('stopStrings'),
                hintText: loc.get('stopStringsHint'),
              ),
              onChanged: (_) => _save(),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _macrosController,
              enabled: !readOnly,
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: loc.get('macros'),
                hintText: loc.get('macrosHint'),
              ),
              onChanged: (_) => _save(),
            ),
          ],
        ),
      ),
    );
  }

  void _save() {
    if (widget.preset.isBuiltIn) return;
    widget.onSavePreset(
      widget.preset.copyWith(
        name: _nameController.text,
        description: _descriptionController.text,
        contextTemplate: _contextController.text,
        instructTemplate: _instructController.text,
        systemPrompt: _systemController.text,
        exampleSeparator: _separatorController.text,
        stopStrings: _readLines(_stopController.text),
        macros: _readMacros(_macrosController.text),
      ),
    );
  }

  List<String> _readLines(String value) {
    return value
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
  }

  Map<String, String> _readMacros(String value) {
    final macros = <String, String>{};
    for (final line in value.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final separator = trimmed.indexOf('=');
      if (separator <= 0) continue;
      final key = trimmed.substring(0, separator).trim();
      final val = trimmed.substring(separator + 1).trim();
      if (key.isNotEmpty) macros[key] = val;
    }
    return macros;
  }
}
