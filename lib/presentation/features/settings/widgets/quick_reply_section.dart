import 'package:flutter/material.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../../domain/entities/quick_reply.dart';

class QuickReplySection extends StatefulWidget {
  final List<QuickReply> quickReplies;
  final void Function(QuickReply) onSaveReply;
  final void Function(QuickReply) onAddReply;
  final void Function(String) onDeleteReply;

  const QuickReplySection({
    super.key,
    required this.quickReplies,
    required this.onSaveReply,
    required this.onAddReply,
    required this.onDeleteReply,
  });

  @override
  State<QuickReplySection> createState() => _QuickReplySectionState();
}

class _QuickReplySectionState extends State<QuickReplySection> {
  String? _editingReplyId;

  @override
  void didUpdateWidget(covariant QuickReplySection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_editingReplyId == null ||
        !widget.quickReplies.any((reply) => reply.id == _editingReplyId)) {
      _editingReplyId = widget.quickReplies.firstOrNull?.id;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;
    final replies = widget.quickReplies;
    final editingId = _editingReplyId ?? replies.firstOrNull?.id;
    final editingReply = replies.firstWhere(
      (reply) => reply.id == editingId,
      orElse: () => replies.first,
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
                    loc.get('quickRepliesTitle'),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                FilledButton.icon(
                  icon: const Icon(Icons.add),
                  label: Text(loc.get('addQuickReply')),
                  onPressed: _addReply,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              loc.get('quickRepliesHelp'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: replies.map((reply) {
                return ChoiceChip(
                  selected: reply.id == editingReply.id,
                  avatar: Icon(
                    reply.isBuiltIn ? Icons.lock_outline : Icons.bolt_outlined,
                    size: 16,
                  ),
                  label: Text(reply.title),
                  onSelected: (_) => setState(() => _editingReplyId = reply.id),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            _QuickReplyEditor(
              key: ValueKey(editingReply.id),
              reply: editingReply,
              onSaveReply: widget.onSaveReply,
              onDeleteReply: editingReply.isBuiltIn
                  ? null
                  : () => widget.onDeleteReply(editingReply.id),
              onDuplicate: () => _duplicateReply(editingReply),
            ),
          ],
        ),
      ),
    );
  }

  void _addReply() {
    final loc = AppLocalizations.of(context)!;
    final reply = QuickReply(
      id: 'quick_${DateTime.now().millisecondsSinceEpoch}',
      title: loc.get('customQuickReply'),
      content: '',
    );
    widget.onAddReply(reply);
    setState(() => _editingReplyId = reply.id);
  }

  void _duplicateReply(QuickReply source) {
    final loc = AppLocalizations.of(context)!;
    final reply = source.copyWith(
      id: 'quick_${DateTime.now().millisecondsSinceEpoch}',
      title: '${source.title} ${loc.get('copySuffix')}',
      isBuiltIn: false,
    );
    widget.onAddReply(reply);
    setState(() => _editingReplyId = reply.id);
  }
}

class _QuickReplyEditor extends StatefulWidget {
  final QuickReply reply;
  final void Function(QuickReply) onSaveReply;
  final VoidCallback? onDeleteReply;
  final VoidCallback onDuplicate;

  const _QuickReplyEditor({
    super.key,
    required this.reply,
    required this.onSaveReply,
    required this.onDeleteReply,
    required this.onDuplicate,
  });

  @override
  State<_QuickReplyEditor> createState() => _QuickReplyEditorState();
}

class _QuickReplyEditorState extends State<_QuickReplyEditor> {
  late final TextEditingController _titleController;
  late final TextEditingController _contentController;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.reply.title);
    _contentController = TextEditingController(text: widget.reply.content);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;
    final readOnly = widget.reply.isBuiltIn;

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
              controller: _titleController,
              readOnly: readOnly,
              decoration: InputDecoration(labelText: loc.get('quickReplyName')),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _contentController,
              readOnly: readOnly,
              minLines: 3,
              maxLines: 8,
              decoration: InputDecoration(
                labelText: loc.get('quickReplyContent'),
                helperText: loc.get('quickReplyVariablesHelp'),
                alignLabelWithHint: true,
                border: const OutlineInputBorder(),
              ),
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
                  label: Text(loc.get('duplicateQuickReply')),
                  onPressed: widget.onDuplicate,
                ),
                if (widget.onDeleteReply != null)
                  TextButton.icon(
                    icon: const Icon(Icons.delete_outline),
                    label: Text(loc.get('delete')),
                    style: TextButton.styleFrom(
                      foregroundColor: theme.colorScheme.error,
                    ),
                    onPressed: widget.onDeleteReply,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _save() {
    widget.onSaveReply(
      widget.reply.copyWith(
        title: _titleController.text.trim().isEmpty
            ? widget.reply.title
            : _titleController.text.trim(),
        content: _contentController.text.trim(),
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
