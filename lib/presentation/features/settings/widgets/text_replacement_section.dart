import 'package:flutter/material.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../../domain/entities/text_replacement_rule.dart';

class TextReplacementSection extends StatefulWidget {
  final List<TextReplacementRule> rules;
  final void Function(TextReplacementRule) onSaveRule;
  final void Function(TextReplacementRule) onAddRule;
  final void Function(String) onDeleteRule;

  const TextReplacementSection({
    super.key,
    required this.rules,
    required this.onSaveRule,
    required this.onAddRule,
    required this.onDeleteRule,
  });

  @override
  State<TextReplacementSection> createState() => _TextReplacementSectionState();
}

class _TextReplacementSectionState extends State<TextReplacementSection> {
  String? _editingRuleId;

  @override
  void didUpdateWidget(covariant TextReplacementSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_editingRuleId == null ||
        !widget.rules.any((rule) => rule.id == _editingRuleId)) {
      _editingRuleId = widget.rules.firstOrNull?.id;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;
    final rules = widget.rules;
    final editingId = _editingRuleId ?? rules.firstOrNull?.id;
    final editingRule = rules.firstWhere(
      (rule) => rule.id == editingId,
      orElse: () => rules.isEmpty ? _blankRule(loc) : rules.first,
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
                    loc.get('textReplacementRulesTitle'),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                FilledButton.icon(
                  icon: const Icon(Icons.add),
                  label: Text(loc.get('addTextReplacementRule')),
                  onPressed: _addRule,
                ),
              ],
            ),
            if (rules.isEmpty) ...[
              const SizedBox(height: 12),
              Text(
                loc.get('noTextReplacementRules'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ] else ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: rules.map((rule) {
                  return ChoiceChip(
                    selected: rule.id == editingRule.id,
                    avatar: Icon(
                      rule.enabled
                          ? Icons.find_replace_outlined
                          : Icons.visibility_off_outlined,
                      size: 16,
                    ),
                    label: Text(rule.name),
                    onSelected: (_) => setState(() => _editingRuleId = rule.id),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              _TextReplacementEditor(
                key: ValueKey(editingRule.id),
                rule: editingRule,
                onSaveRule: widget.onSaveRule,
                onDeleteRule: editingRule.isBuiltIn
                    ? null
                    : () => widget.onDeleteRule(editingRule.id),
                onDuplicate: () => _duplicateRule(editingRule),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _addRule() {
    final loc = AppLocalizations.of(context)!;
    final rule = TextReplacementRule(
      id: 'replacement_${DateTime.now().millisecondsSinceEpoch}',
      name: loc.get('customTextReplacementRule'),
      pattern: '',
      replacement: '',
    );
    widget.onAddRule(rule);
    setState(() => _editingRuleId = rule.id);
  }

  void _duplicateRule(TextReplacementRule source) {
    final loc = AppLocalizations.of(context)!;
    final rule = source.copyWith(
      id: 'replacement_${DateTime.now().millisecondsSinceEpoch}',
      name: '${source.name} ${loc.get('copySuffix')}',
      isBuiltIn: false,
    );
    widget.onAddRule(rule);
    setState(() => _editingRuleId = rule.id);
  }

  TextReplacementRule _blankRule(AppLocalizations loc) {
    return TextReplacementRule(
      id: 'blank',
      name: loc.get('customTextReplacementRule'),
      pattern: '',
      replacement: '',
      enabled: false,
    );
  }
}

class _TextReplacementEditor extends StatefulWidget {
  final TextReplacementRule rule;
  final void Function(TextReplacementRule) onSaveRule;
  final VoidCallback? onDeleteRule;
  final VoidCallback onDuplicate;

  const _TextReplacementEditor({
    super.key,
    required this.rule,
    required this.onSaveRule,
    required this.onDeleteRule,
    required this.onDuplicate,
  });

  @override
  State<_TextReplacementEditor> createState() => _TextReplacementEditorState();
}

class _TextReplacementEditorState extends State<_TextReplacementEditor> {
  late final TextEditingController _nameController;
  late final TextEditingController _patternController;
  late final TextEditingController _replacementController;
  late bool _enabled;
  late bool _isRegex;
  late bool _caseSensitive;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.rule.name);
    _patternController = TextEditingController(text: widget.rule.pattern);
    _replacementController = TextEditingController(
      text: widget.rule.replacement,
    );
    _enabled = widget.rule.enabled;
    _isRegex = widget.rule.isRegex;
    _caseSensitive = widget.rule.caseSensitive;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _patternController.dispose();
    _replacementController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;
    final readOnly = widget.rule.isBuiltIn;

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
            TextField(
              controller: _nameController,
              readOnly: readOnly,
              decoration: InputDecoration(
                labelText: loc.get('textReplacementRuleName'),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _patternController,
              readOnly: readOnly,
              minLines: 1,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: loc.get('textReplacementPattern'),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _replacementController,
              readOnly: readOnly,
              minLines: 1,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: loc.get('textReplacementReplacement'),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(loc.get('textReplacementEnabled')),
              value: _enabled,
              onChanged: readOnly
                  ? null
                  : (value) => setState(() => _enabled = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(loc.get('textReplacementRegex')),
              value: _isRegex,
              onChanged: readOnly
                  ? null
                  : (value) => setState(() => _isRegex = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(loc.get('textReplacementCaseSensitive')),
              value: _caseSensitive,
              onChanged: readOnly
                  ? null
                  : (value) => setState(() => _caseSensitive = value),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  icon: const Icon(Icons.save_outlined),
                  label: Text(loc.get('save')),
                  onPressed: readOnly ? null : _save,
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.copy_outlined),
                  label: Text(loc.get('duplicateTextReplacementRule')),
                  onPressed: widget.onDuplicate,
                ),
                if (widget.onDeleteRule != null)
                  TextButton.icon(
                    icon: const Icon(Icons.delete_outline),
                    label: Text(loc.get('delete')),
                    style: TextButton.styleFrom(
                      foregroundColor: theme.colorScheme.error,
                    ),
                    onPressed: widget.onDeleteRule,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _save() {
    widget.onSaveRule(
      widget.rule.copyWith(
        name: _nameController.text.trim().isEmpty
            ? widget.rule.name
            : _nameController.text.trim(),
        pattern: _patternController.text.trim(),
        replacement: _replacementController.text,
        enabled: _enabled,
        isRegex: _isRegex,
        caseSensitive: _caseSensitive,
      ),
    );
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull {
    final iterator = this.iterator;
    if (iterator.moveNext()) return iterator.current;
    return null;
  }
}
