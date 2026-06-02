import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../core/di/injection.dart';
import '../../../core/localization/app_localizations.dart';
import '../../../core/utils/file_saver/file_saver.dart';
import '../../../domain/entities/world_book.dart';
import '../../../domain/repositories/world_book_repository.dart';
import '../../common/widgets/responsive_layout.dart';
import 'bloc/world_book_bloc.dart';
import 'widgets/entry_card.dart';

class WorldBookPage extends StatefulWidget {
  final String? worldBookId;

  const WorldBookPage({super.key, this.worldBookId});

  @override
  State<WorldBookPage> createState() => _WorldBookPageState();
}

class _WorldBookPageState extends State<WorldBookPage> {
  final _nameController = TextEditingController();
  final _descController = TextEditingController();

  final _entryNameController = TextEditingController();
  final _entryKeywordsController = TextEditingController();
  final _entryContentController = TextEditingController();
  final _entryCategoryController = TextEditingController();
  final _entryPriorityController = TextEditingController();
  final _entrySecondaryKeywordsController = TextEditingController();
  final _entryProbabilityController = TextEditingController();
  final _entryScanDepthController = TextEditingController();
  final _entryDelayController = TextEditingController();
  final _entryCooldownController = TextEditingController();
  final _entryStickyController = TextEditingController();

  bool _entryConstant = false;
  bool _entrySelective = false;
  bool _entryCaseSensitive = false;
  bool _entryMatchWholeWords = false;
  bool _entryUseProbability = false;
  String _entryPrimaryLogic = 'any';
  String _entrySecondaryLogic = 'any';

  bool _mobileShowEntries = false;

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    _entryNameController.dispose();
    _entryKeywordsController.dispose();
    _entryContentController.dispose();
    _entryCategoryController.dispose();
    _entryPriorityController.dispose();
    _entrySecondaryKeywordsController.dispose();
    _entryProbabilityController.dispose();
    _entryScanDepthController.dispose();
    _entryDelayController.dispose();
    _entryCooldownController.dispose();
    _entryStickyController.dispose();
    super.dispose();
  }

  void _showAddWorldBookDialog(BuildContext context, WorldBookBloc bloc) {
    final loc = AppLocalizations.of(context)!;
    _nameController.clear();
    _descController.clear();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(loc.get('addWorldBook')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameController,
              decoration: InputDecoration(labelText: loc.get('requiredName')),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _descController,
              decoration: InputDecoration(labelText: loc.get('description')),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(loc.get('cancel')),
          ),
          ElevatedButton(
            onPressed: () {
              final name = _nameController.text.trim();
              if (name.isNotEmpty) {
                bloc.add(
                  CreateWorldBookEvent(
                    name: name,
                    description: _descController.text.trim(),
                  ),
                );
                Navigator.pop(context);
              }
            },
            child: Text(loc.get('add')),
          ),
        ],
      ),
    );
  }

  Future<void> _importWorldBook(
    BuildContext context,
    WorldBookBloc bloc,
  ) async {
    final loc = AppLocalizations.of(context)!;

    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (result == null || result.files.isEmpty) return;

      final file = result.files.first;
      final content = file.bytes != null
          ? utf8.decode(file.bytes!)
          : file.path != null
          ? await File(file.path!).readAsString()
          : throw Exception(loc.get('fileReadFailed'));

      final importResult = await getIt<WorldBookRepository>().importWorldBook(
        content,
      );
      if (!context.mounted) return;

      importResult.fold(
        (failure) => ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${loc.get('importWorldBookFailed')}: ${failure.message}',
            ),
          ),
        ),
        (_) {
          bloc.add(LoadWorldBooks());
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(loc.get('importWorldBookSuccess'))),
          );
        },
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${loc.get('importWorldBookFailed')}: $e')),
      );
    }
  }

  Future<void> _exportWorldBook(
    BuildContext context,
    String worldBookId,
  ) async {
    final loc = AppLocalizations.of(context)!;
    try {
      final result = await getIt<WorldBookRepository>().exportWorldBook(
        worldBookId,
      );
      if (!context.mounted) return;

      await result.fold(
        (failure) async {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '${loc.get('exportWorldBookFailed')}: ${failure.message}',
              ),
            ),
          );
        },
        (jsonContent) async {
          final fileName =
              'playbook_world_book_${DateTime.now().millisecondsSinceEpoch}.json';
          await saveFileContent(jsonContent, fileName);
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(loc.get('exportWorldBookSuccess'))),
          );
        },
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${loc.get('exportWorldBookFailed')}: $e')),
      );
    }
  }

  void _showEntryFormDialog(
    BuildContext context,
    WorldBookBloc bloc,
    String worldBookId, {
    WorldBookEntry? entry,
  }) {
    final loc = AppLocalizations.of(context)!;
    _loadEntryForm(entry);

    showDialog(
      context: context,
      builder: (context) {
        final theme = Theme.of(context);
        return StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(
              entry == null ? loc.get('addEntry') : loc.get('editEntry'),
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _entryNameController,
                      decoration: InputDecoration(
                        labelText: loc.get('requiredName'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _entryKeywordsController,
                      decoration: InputDecoration(
                        labelText: loc.get('primaryKeywords'),
                        hintText: loc.get('keywordsHint'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _entrySecondaryKeywordsController,
                      decoration: InputDecoration(
                        labelText: loc.get('secondaryKeywords'),
                        hintText: loc.get('secondaryKeywordsHint'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _entryContentController,
                      maxLines: 5,
                      decoration: InputDecoration(
                        labelText: loc.get('content'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _entryCategoryController,
                            decoration: InputDecoration(
                              labelText: loc.get('category'),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _entryPriorityController,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: loc.get('priority'),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 28),
                    Text(
                      loc.get('advancedTriggers'),
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: _entryPrimaryLogic,
                            decoration: InputDecoration(
                              labelText: loc.get('primaryLogic'),
                            ),
                            items: _logicItems(loc),
                            onChanged: (value) {
                              if (value == null) return;
                              setDialogState(() {
                                _entryPrimaryLogic = value;
                              });
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: _entrySecondaryLogic,
                            decoration: InputDecoration(
                              labelText: loc.get('secondaryLogic'),
                            ),
                            items: _logicItems(loc),
                            onChanged: (value) {
                              if (value == null) return;
                              setDialogState(() {
                                _entrySecondaryLogic = value;
                              });
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(loc.get('constantEntry')),
                      value: _entryConstant,
                      onChanged: (value) {
                        setDialogState(() {
                          _entryConstant = value;
                        });
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(loc.get('selectiveEntry')),
                      value: _entrySelective,
                      onChanged: (value) {
                        setDialogState(() {
                          _entrySelective = value;
                        });
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(loc.get('caseSensitiveMatch')),
                      value: _entryCaseSensitive,
                      onChanged: (value) {
                        setDialogState(() {
                          _entryCaseSensitive = value;
                        });
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(loc.get('wholeWordMatch')),
                      value: _entryMatchWholeWords,
                      onChanged: (value) {
                        setDialogState(() {
                          _entryMatchWholeWords = value;
                        });
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(loc.get('useProbability')),
                      value: _entryUseProbability,
                      onChanged: (value) {
                        setDialogState(() {
                          _entryUseProbability = value;
                        });
                      },
                    ),
                    if (_entryUseProbability) ...[
                      const SizedBox(height: 8),
                      TextField(
                        controller: _entryProbabilityController,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: loc.get('triggerProbability'),
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _entryScanDepthController,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: loc.get('scanDepth'),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _entryStickyController,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: loc.get('stickyTurns'),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _entryDelayController,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: loc.get('delayTurns'),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _entryCooldownController,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: loc.get('cooldownTurns'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(loc.get('cancel')),
              ),
              ElevatedButton(
                onPressed: () {
                  final name = _entryNameController.text.trim();
                  final content = _entryContentController.text.trim();
                  final primaryKeywords = _parseKeywords(
                    _entryKeywordsController.text,
                  );
                  final secondaryKeywords = _parseKeywords(
                    _entrySecondaryKeywordsController.text,
                  );
                  final keywords = _mergeKeywords(
                    primaryKeywords,
                    secondaryKeywords,
                  );

                  if (name.isNotEmpty &&
                      content.isNotEmpty &&
                      (keywords.isNotEmpty || _entryConstant)) {
                    final newEntry = WorldBookEntry(
                      id: entry?.id ?? '',
                      worldBookId: worldBookId,
                      name: name,
                      keywords: keywords.isEmpty ? ['always'] : keywords,
                      content: content,
                      category: _entryCategoryController.text.trim().isEmpty
                          ? 'general'
                          : _entryCategoryController.text.trim(),
                      priority:
                          int.tryParse(_entryPriorityController.text) ?? 0,
                      enabled: entry?.enabled ?? true,
                      metadata: _buildEntryMetadata(
                        entry?.metadata ?? const {},
                        primaryKeywords,
                        secondaryKeywords,
                      ),
                      createdAt: entry?.createdAt ?? DateTime.now(),
                      updatedAt: DateTime.now(),
                    );
                    bloc.add(SaveEntryEvent(newEntry));
                    Navigator.pop(context);
                  }
                },
                child: Text(loc.get('save')),
              ),
            ],
          ),
        );
      },
    );
  }

  void _loadEntryForm(WorldBookEntry? entry) {
    if (entry != null) {
      final secondaryKeywords = _readStringList(
        entry.metadata['secondary_keywords'],
      );
      final primaryKeywords = _readStringList(
        entry.metadata['primary_keywords'],
      );

      _entryNameController.text = entry.name;
      _entryKeywordsController.text =
          (primaryKeywords.isEmpty ? entry.keywords : primaryKeywords).join(
            ', ',
          );
      _entrySecondaryKeywordsController.text = secondaryKeywords.join(', ');
      _entryContentController.text = entry.content;
      _entryCategoryController.text = entry.category;
      _entryPriorityController.text = entry.priority.toString();
      _entryConstant =
          _readBool(entry.metadata['constant']) ??
          _hasAlwaysKeyword(entry.keywords);
      _entrySelective =
          _readBool(entry.metadata['selective']) ??
          secondaryKeywords.isNotEmpty;
      _entryCaseSensitive =
          _readBool(entry.metadata['case_sensitive']) ?? false;
      _entryMatchWholeWords =
          _readBool(entry.metadata['match_whole_words']) ?? false;
      _entryUseProbability =
          _readBool(entry.metadata['use_probability']) ?? false;
      _entryPrimaryLogic = _readLogic(entry.metadata['primary_logic']);
      _entrySecondaryLogic = _readLogic(entry.metadata['secondary_logic']);
      _entryProbabilityController.text = _readInt(
        entry.metadata['probability'],
        fallback: 100,
      ).toString();
      _entryScanDepthController.text = _readInt(
        entry.metadata['scan_depth'],
        fallback: 4,
      ).toString();
      _entryDelayController.text = _readInt(
        entry.metadata['delay'],
        fallback: 0,
      ).toString();
      _entryCooldownController.text = _readInt(
        entry.metadata['cooldown'],
        fallback: 0,
      ).toString();
      _entryStickyController.text = _readInt(
        entry.metadata['sticky'],
        fallback: 0,
      ).toString();
    } else {
      _entryNameController.clear();
      _entryKeywordsController.clear();
      _entrySecondaryKeywordsController.clear();
      _entryContentController.clear();
      _entryCategoryController.text = 'general';
      _entryPriorityController.text = '0';
      _entryConstant = false;
      _entrySelective = false;
      _entryCaseSensitive = false;
      _entryMatchWholeWords = false;
      _entryUseProbability = false;
      _entryPrimaryLogic = 'any';
      _entrySecondaryLogic = 'any';
      _entryProbabilityController.text = '100';
      _entryScanDepthController.text = '4';
      _entryDelayController.text = '0';
      _entryCooldownController.text = '0';
      _entryStickyController.text = '0';
    }
  }

  List<DropdownMenuItem<String>> _logicItems(AppLocalizations loc) {
    return [
      DropdownMenuItem(value: 'any', child: Text(loc.get('logicAny'))),
      DropdownMenuItem(value: 'all', child: Text(loc.get('logicAll'))),
    ];
  }

  List<String> _parseKeywords(String value) {
    return value
        .split(',')
        .map((keyword) => keyword.trim())
        .where((keyword) => keyword.isNotEmpty)
        .toList();
  }

  List<String> _mergeKeywords(
    List<String> primaryKeywords,
    List<String> secondaryKeywords,
  ) {
    final seen = <String>{};
    final merged = <String>[];
    for (final keyword in [...primaryKeywords, ...secondaryKeywords]) {
      final key = keyword.toLowerCase();
      if (seen.add(key)) merged.add(keyword);
    }
    return merged;
  }

  Map<String, dynamic> _buildEntryMetadata(
    Map<String, dynamic> existing,
    List<String> primaryKeywords,
    List<String> secondaryKeywords,
  ) {
    final metadata = Map<String, dynamic>.from(existing);
    metadata['primary_keywords'] = primaryKeywords;
    metadata['secondary_keywords'] = secondaryKeywords;
    metadata['constant'] = _entryConstant;
    metadata['selective'] = _entrySelective;
    metadata['primary_logic'] = _entryPrimaryLogic;
    metadata['secondary_logic'] = _entrySecondaryLogic;
    metadata['case_sensitive'] = _entryCaseSensitive;
    metadata['match_whole_words'] = _entryMatchWholeWords;
    metadata['use_probability'] = _entryUseProbability;
    metadata['probability'] = _readBoundedInt(
      _entryProbabilityController.text,
      fallback: 100,
      min: 0,
      max: 100,
    );
    metadata['scan_depth'] = _readBoundedInt(
      _entryScanDepthController.text,
      fallback: 4,
      min: 0,
      max: 200,
    );
    metadata['delay'] = _readBoundedInt(
      _entryDelayController.text,
      fallback: 0,
      min: 0,
      max: 200,
    );
    metadata['cooldown'] = _readBoundedInt(
      _entryCooldownController.text,
      fallback: 0,
      min: 0,
      max: 200,
    );
    metadata['sticky'] = _readBoundedInt(
      _entryStickyController.text,
      fallback: 0,
      min: 0,
      max: 200,
    );
    return metadata;
  }

  List<String> _readStringList(Object? value) {
    if (value is List) {
      return value
          .map((item) => item.toString().trim())
          .where((item) => item.isNotEmpty)
          .toList();
    }
    if (value is String && value.trim().isNotEmpty) {
      return _parseKeywords(value);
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

  int _readInt(Object? value, {required int fallback}) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? fallback;
    return fallback;
  }

  int _readBoundedInt(
    String value, {
    required int fallback,
    required int min,
    required int max,
  }) {
    return (int.tryParse(value.trim()) ?? fallback).clamp(min, max).toInt();
  }

  String _readLogic(Object? value) {
    if (value is num) return value == 1 ? 'all' : 'any';
    if (value is String) {
      final normalized = value.toLowerCase().trim();
      if (normalized.contains('all') || normalized == 'and') return 'all';
    }
    return 'any';
  }

  bool _hasAlwaysKeyword(List<String> keywords) {
    return keywords.any((keyword) {
      final normalized = keyword.toLowerCase().trim();
      return normalized == '*' ||
          normalized == 'always' ||
          normalized == 'always-on' ||
          normalized == 'always_on';
    });
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    return BlocProvider(
      create: (_) =>
          WorldBookBloc(getIt<WorldBookRepository>())..add(LoadWorldBooks()),
      child: BlocBuilder<WorldBookBloc, WorldBookState>(
        builder: (context, state) {
          final theme = Theme.of(context);
          final bloc = context.read<WorldBookBloc>();

          if (state is WorldBookLoading) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }

          if (state is WorldBookError) {
            return Scaffold(
              appBar: AppBar(title: Text(loc.get('worldBooks'))),
              body: Center(
                child: Text(
                  state.message,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            );
          }

          if (state is WorldBookLoaded) {
            return ResponsiveLayout(
              mobileBody: _buildMobileBody(context, state, bloc, theme),
              desktopBody: _buildDesktopBody(context, state, bloc, theme),
            );
          }

          return Scaffold(body: Center(child: Text(loc.get('loading'))));
        },
      ),
    );
  }

  Widget _buildMobileBody(
    BuildContext context,
    WorldBookLoaded state,
    WorldBookBloc bloc,
    ThemeData theme,
  ) {
    final loc = AppLocalizations.of(context)!;
    final books = state.worldBooks;
    final selectedId = state.selectedWorldBookId;
    final entries = state.entries;

    if (books.isEmpty) {
      return Scaffold(
        appBar: AppBar(
          title: Text(loc.get('worldBooks')),
          actions: [
            IconButton(
              icon: const Icon(Icons.psychology_outlined),
              tooltip: loc.get('aiSettingsExtractor'),
              onPressed: () => context.go('/extractor'),
            ),
            IconButton(
              icon: const Icon(Icons.upload_file_outlined),
              tooltip: loc.get('importWorldBook'),
              onPressed: () => _importWorldBook(context, bloc),
            ),
          ],
        ),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.folder_off_outlined,
                size: 64,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 16),
              Text(loc.get('noWorldBooks'), style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Text(
                loc.get('tapToCreateBook'),
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                icon: const Icon(Icons.auto_awesome_outlined),
                label: Text(loc.get('addExampleWorldBooks')),
                onPressed: () {
                  bloc.add(CreateExampleWorldBooks());
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(loc.get('examplesAdded'))),
                  );
                },
              ),
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton(
          onPressed: () => _showAddWorldBookDialog(context, bloc),
          child: const Icon(Icons.add),
        ),
      );
    }

    if (_mobileShowEntries && selectedId != null) {
      final selectedBook = books.firstWhere(
        (b) => b.id == selectedId,
        orElse: () => books.first,
      );
      return Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () {
              setState(() {
                _mobileShowEntries = false;
              });
            },
          ),
          title: Text(selectedBook.name),
          actions: [
            IconButton(
              icon: const Icon(Icons.download_outlined),
              tooltip: loc.get('exportWorldBook'),
              onPressed: () => _exportWorldBook(context, selectedBook.id),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: loc.get('delete'),
              onPressed: () {
                setState(() {
                  _mobileShowEntries = false;
                });
                bloc.add(DeleteWorldBookEvent(selectedBook.id));
              },
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Row(
                children: [
                  Text(
                    '${loc.get('entries')} (${entries.length})',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const Spacer(),
                  ElevatedButton.icon(
                    icon: const Icon(Icons.add),
                    label: Text(loc.get('addEntry')),
                    onPressed: () =>
                        _showEntryFormDialog(context, bloc, selectedId),
                  ),
                ],
              ),
            ),
            Expanded(
              child: entries.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.auto_stories_outlined,
                            size: 48,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            loc.get('noEntries'),
                            style: theme.textTheme.bodyLarge,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            loc.get('clickToAddEntry'),
                            style: theme.textTheme.bodyMedium,
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: entries.length,
                      itemBuilder: (context, index) {
                        final entry = entries[index];
                        return EntryCard(
                          entry: entry,
                          onEdit: () => _showEntryFormDialog(
                            context,
                            bloc,
                            selectedId,
                            entry: entry,
                          ),
                          onDelete: () {
                            bloc.add(DeleteEntryEvent(entry.id, selectedId));
                          },
                          onToggleEnabled: (val) {
                            final toggled = WorldBookEntry(
                              id: entry.id,
                              worldBookId: entry.worldBookId,
                              name: entry.name,
                              keywords: entry.keywords,
                              content: entry.content,
                              category: entry.category,
                              priority: entry.priority,
                              enabled: val,
                              metadata: entry.metadata,
                              createdAt: entry.createdAt,
                              updatedAt: DateTime.now(),
                            );
                            bloc.add(SaveEntryEvent(toggled));
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(loc.get('worldBooks')),
        actions: [
          IconButton(
            icon: const Icon(Icons.psychology_outlined),
            tooltip: loc.get('aiSettingsExtractor'),
            onPressed: () => context.go('/extractor'),
          ),
          IconButton(
            icon: const Icon(Icons.upload_file_outlined),
            tooltip: loc.get('importWorldBook'),
            onPressed: () => _importWorldBook(context, bloc),
          ),
          IconButton(
            icon: const Icon(Icons.create_new_folder_outlined),
            tooltip: loc.get('newWorldBook'),
            onPressed: () => _showAddWorldBookDialog(context, bloc),
          ),
        ],
      ),
      body: ListView.builder(
        itemCount: books.length,
        itemBuilder: (context, index) {
          final book = books[index];
          return ListTile(
            leading: const Icon(Icons.book_outlined),
            title: Text(book.name),
            subtitle: book.description != null
                ? Text(
                    book.description!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  )
                : null,
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              bloc.add(LoadEntriesEvent(book.id));
              setState(() {
                _mobileShowEntries = true;
              });
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showAddWorldBookDialog(context, bloc),
        child: const Icon(Icons.add),
      ),
    );
  }

  Widget _buildDesktopBody(
    BuildContext context,
    WorldBookLoaded state,
    WorldBookBloc bloc,
    ThemeData theme,
  ) {
    final loc = AppLocalizations.of(context)!;
    final books = state.worldBooks;
    final selectedId = state.selectedWorldBookId;
    final entries = state.entries;

    return Scaffold(
      appBar: AppBar(
        title: Text(loc.get('worldBooks')),
        actions: [
          IconButton(
            icon: const Icon(Icons.psychology_outlined),
            tooltip: loc.get('aiSettingsExtractor'),
            onPressed: () => context.go('/extractor'),
          ),
          IconButton(
            icon: const Icon(Icons.upload_file_outlined),
            tooltip: loc.get('importWorldBook'),
            onPressed: () => _importWorldBook(context, bloc),
          ),
          IconButton(
            icon: const Icon(Icons.create_new_folder_outlined),
            tooltip: loc.get('newWorldBook'),
            onPressed: () => _showAddWorldBookDialog(context, bloc),
          ),
        ],
      ),
      body: books.isEmpty
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.folder_off_outlined,
                    size: 64,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    loc.get('noWorldBooks'),
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    loc.get('tapToCreateBook'),
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.auto_awesome_outlined),
                    label: Text(loc.get('addExampleWorldBooks')),
                    onPressed: () {
                      bloc.add(CreateExampleWorldBooks());
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(loc.get('examplesAdded'))),
                      );
                    },
                  ),
                ],
              ),
            )
          : Row(
              children: [
                Container(
                  width: 280,
                  decoration: BoxDecoration(
                    border: Border(
                      right: BorderSide(
                        color: theme.colorScheme.outlineVariant,
                      ),
                    ),
                  ),
                  child: ListView.builder(
                    itemCount: books.length,
                    itemBuilder: (context, index) {
                      final book = books[index];
                      final isSelected = book.id == selectedId;
                      return ListTile(
                        title: Text(
                          book.name,
                          style: TextStyle(
                            fontWeight: isSelected
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                        subtitle: book.description != null
                            ? Text(
                                book.description!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              )
                            : null,
                        selected: isSelected,
                        selectedTileColor: theme.colorScheme.primaryContainer
                            .withValues(alpha: 0.3),
                        trailing: isSelected
                            ? IconButton(
                                icon: const Icon(
                                  Icons.delete_outline,
                                  size: 20,
                                ),
                                tooltip: loc.get('delete'),
                                onPressed: () {
                                  bloc.add(DeleteWorldBookEvent(book.id));
                                },
                              )
                            : null,
                        onTap: () {
                          bloc.add(LoadEntriesEvent(book.id));
                        },
                      );
                    },
                  ),
                ),
                Expanded(
                  child: selectedId == null
                      ? Center(child: Text(loc.get('selectWorldBook')))
                      : Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(16.0),
                              child: Row(
                                children: [
                                  Text(
                                    '${loc.get('entries')} (${entries.length})',
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontWeight: FontWeight.bold),
                                  ),
                                  const Spacer(),
                                  OutlinedButton.icon(
                                    icon: const Icon(Icons.download_outlined),
                                    label: Text(loc.get('exportWorldBook')),
                                    onPressed: () =>
                                        _exportWorldBook(context, selectedId),
                                  ),
                                  const SizedBox(width: 8),
                                  ElevatedButton.icon(
                                    icon: const Icon(Icons.add),
                                    label: Text(loc.get('addEntry')),
                                    onPressed: () => _showEntryFormDialog(
                                      context,
                                      bloc,
                                      selectedId,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: entries.isEmpty
                                  ? Center(
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            Icons.auto_stories_outlined,
                                            size: 48,
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                          const SizedBox(height: 16),
                                          Text(
                                            loc.get('noEntries'),
                                            style: theme.textTheme.bodyLarge,
                                          ),
                                          const SizedBox(height: 8),
                                          Text(
                                            loc.get('clickToAddEntry'),
                                            style: theme.textTheme.bodyMedium,
                                          ),
                                        ],
                                      ),
                                    )
                                  : ListView.builder(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                      ),
                                      itemCount: entries.length,
                                      itemBuilder: (context, index) {
                                        final entry = entries[index];
                                        return EntryCard(
                                          entry: entry,
                                          onEdit: () => _showEntryFormDialog(
                                            context,
                                            bloc,
                                            selectedId,
                                            entry: entry,
                                          ),
                                          onDelete: () {
                                            bloc.add(
                                              DeleteEntryEvent(
                                                entry.id,
                                                selectedId,
                                              ),
                                            );
                                          },
                                          onToggleEnabled: (val) {
                                            final toggled = WorldBookEntry(
                                              id: entry.id,
                                              worldBookId: entry.worldBookId,
                                              name: entry.name,
                                              keywords: entry.keywords,
                                              content: entry.content,
                                              category: entry.category,
                                              priority: entry.priority,
                                              enabled: val,
                                              metadata: entry.metadata,
                                              createdAt: entry.createdAt,
                                              updatedAt: DateTime.now(),
                                            );
                                            bloc.add(SaveEntryEvent(toggled));
                                          },
                                        );
                                      },
                                    ),
                            ),
                          ],
                        ),
                ),
              ],
            ),
    );
  }
}
