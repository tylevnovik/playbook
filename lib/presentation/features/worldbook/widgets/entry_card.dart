import 'package:flutter/material.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../../domain/entities/world_book.dart';

class EntryCard extends StatelessWidget {
  final WorldBookEntry entry;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final Function(bool) onToggleEnabled;

  const EntryCard({
    super.key,
    required this.entry,
    required this.onEdit,
    required this.onDelete,
    required this.onToggleEnabled,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;
    final primaryKeywords = _readStringList(entry.metadata['primary_keywords']);
    final secondaryKeywords = _readStringList(
      entry.metadata['secondary_keywords'],
    );
    final displayedKeywords = primaryKeywords.isEmpty
        ? _withoutSecondaryKeywords(entry.keywords, secondaryKeywords)
        : primaryKeywords;
    final advancedLabels = _advancedLabels(loc);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ExpansionTile(
        title: Row(
          children: [
            Expanded(
              child: Text(
                entry.name,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  decoration: entry.enabled ? null : TextDecoration.lineThrough,
                ),
              ),
            ),
            Switch(value: entry.enabled, onChanged: onToggleEnabled),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    entry.category,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSecondaryContainer,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'Priority: ${entry.priority}',
                  style: theme.textTheme.labelSmall,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: displayedKeywords
                  .map(
                    (k) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: theme.colorScheme.outlineVariant,
                        ),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(k, style: theme.textTheme.labelSmall),
                    ),
                  )
                  .toList(),
            ),
            if (secondaryKeywords.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: secondaryKeywords
                    .map(
                      (keyword) => _ChipLabel(
                        label: keyword,
                        backgroundColor: theme.colorScheme.tertiaryContainer,
                        foregroundColor: theme.colorScheme.onTertiaryContainer,
                      ),
                    )
                    .toList(),
              ),
            ],
            if (advancedLabels.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: advancedLabels
                    .map(
                      (label) => _ChipLabel(
                        label: label,
                        backgroundColor:
                            theme.colorScheme.surfaceContainerHighest,
                        foregroundColor: theme.colorScheme.onSurfaceVariant,
                      ),
                    )
                    .toList(),
              ),
            ],
          ],
        ),
        children: [
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(entry.content, style: theme.textTheme.bodyMedium),
                const Divider(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton.icon(
                      icon: const Icon(Icons.edit, size: 18),
                      label: const Text('Edit'),
                      onPressed: onEdit,
                    ),
                    const SizedBox(width: 8),
                    TextButton.icon(
                      icon: Icon(
                        Icons.delete,
                        size: 18,
                        color: theme.colorScheme.error,
                      ),
                      label: Text(
                        'Delete',
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                      onPressed: onDelete,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<String> _advancedLabels(AppLocalizations loc) {
    final labels = <String>[];
    if (_readBool(entry.metadata['constant']) == true) {
      labels.add(loc.get('constantEntry'));
    }
    if (_readBool(entry.metadata['selective']) == true) {
      labels.add(loc.get('selectiveEntry'));
    }
    if (_readBool(entry.metadata['case_sensitive']) == true) {
      labels.add(loc.get('caseSensitiveMatch'));
    }
    if (_readBool(entry.metadata['match_whole_words']) == true) {
      labels.add(loc.get('wholeWordMatch'));
    }
    if (_readBool(entry.metadata['use_probability']) == true) {
      final probability = _readInt(entry.metadata['probability'], 100);
      labels.add(
        loc
            .get('triggerProbabilityValue')
            .replaceAll('{value}', probability.toString()),
      );
    }
    return labels;
  }

  List<String> _withoutSecondaryKeywords(
    List<String> keywords,
    List<String> secondaryKeywords,
  ) {
    final secondarySet = secondaryKeywords
        .map((keyword) => keyword.toLowerCase())
        .toSet();
    return keywords
        .where((keyword) => !secondarySet.contains(keyword.toLowerCase()))
        .toList();
  }

  List<String> _readStringList(Object? value) {
    if (value is List) {
      return value
          .map((item) => item.toString().trim())
          .where((item) => item.isNotEmpty)
          .toList();
    }
    if (value is String && value.trim().isNotEmpty) {
      return value
          .split(',')
          .map((item) => item.trim())
          .where((item) => item.isNotEmpty)
          .toList();
    }
    return const [];
  }

  bool? _readBool(Object? value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      final normalized = value.toLowerCase().trim();
      if (['true', '1', 'yes', 'on'].contains(normalized)) return true;
      if (['false', '0', 'no', 'off'].contains(normalized)) return false;
    }
    return null;
  }

  int _readInt(Object? value, int fallback) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? fallback;
    return fallback;
  }
}

class _ChipLabel extends StatelessWidget {
  final String label;
  final Color backgroundColor;
  final Color foregroundColor;

  const _ChipLabel({
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(color: foregroundColor),
      ),
    );
  }
}
