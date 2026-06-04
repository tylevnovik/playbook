import 'package:flutter/material.dart';
import '../../../../core/localization/app_localizations.dart';
import '../../../../domain/entities/character.dart';
import '../../../../domain/entities/group_chat_control.dart';
import '../../../../domain/entities/media_asset.dart';
import '../../../../domain/entities/world_book.dart';
import '../../../../domain/entities/story_state.dart';
import '../../../common/widgets/adaptive_image.dart';

class ChatDrawer extends StatefulWidget {
  final double initialTemperature;
  final int initialMaxTokens;
  final String? initialSystemPrompt;
  final Function(double, int, String?) onSettingsChanged;
  final List<MediaAsset> mediaAssets;
  final String? selectedBackgroundAssetId;
  final ValueChanged<String?> onBackgroundAssetChanged;
  final Map<String, String> selectedSpriteAssetIdsByCharacterId;
  final void Function(String characterId, String? assetId) onSpriteAssetChanged;

  final List<String> selectedCharacterIds;
  final List<Character> allAvailableCharacters;
  final Function(List<String>) onCharactersChanged;
  final GroupChatActivationMode initialGroupChatActivationMode;
  final Set<String> initialDisabledGroupCharacterIds;
  final Function(GroupChatActivationMode, Set<String>)
  onGroupChatControlChanged;

  final List<String> selectedWorldBookIds;
  final List<WorldBook> allAvailableWorldBooks;
  final Function(List<String>) onWorldBooksChanged;

  final List<StoryState> storyStates;
  final Function(StoryStateCategory, String) onAddStoryState;
  final Function(StoryState) onUpdateStoryState;
  final Function(String) onDeleteStoryState;

  const ChatDrawer({
    super.key,
    required this.initialTemperature,
    required this.initialMaxTokens,
    this.initialSystemPrompt,
    required this.onSettingsChanged,
    required this.mediaAssets,
    this.selectedBackgroundAssetId,
    required this.onBackgroundAssetChanged,
    this.selectedSpriteAssetIdsByCharacterId = const {},
    required this.onSpriteAssetChanged,
    required this.selectedCharacterIds,
    required this.allAvailableCharacters,
    required this.onCharactersChanged,
    this.initialGroupChatActivationMode = GroupChatActivationMode.natural,
    this.initialDisabledGroupCharacterIds = const {},
    required this.onGroupChatControlChanged,
    required this.selectedWorldBookIds,
    required this.allAvailableWorldBooks,
    required this.onWorldBooksChanged,
    required this.storyStates,
    required this.onAddStoryState,
    required this.onUpdateStoryState,
    required this.onDeleteStoryState,
  });

  @override
  State<ChatDrawer> createState() => _ChatDrawerState();
}

class _ChatDrawerState extends State<ChatDrawer> {
  static const _noBackgroundValue = '';
  static const _noSpriteValue = '';

  late double _temperature;
  late int _maxTokens;
  late String _selectedBackgroundAssetId;
  late Map<String, String> _selectedSpriteAssetIdsByCharacterId;
  late GroupChatActivationMode _groupChatActivationMode;
  late Set<String> _disabledGroupCharacterIds;
  final _promptController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _temperature = widget.initialTemperature;
    _maxTokens = widget.initialMaxTokens;
    _selectedBackgroundAssetId =
        widget.selectedBackgroundAssetId ?? _noBackgroundValue;
    _selectedSpriteAssetIdsByCharacterId = Map<String, String>.from(
      widget.selectedSpriteAssetIdsByCharacterId,
    );
    _groupChatActivationMode = widget.initialGroupChatActivationMode;
    _disabledGroupCharacterIds = Set<String>.from(
      widget.initialDisabledGroupCharacterIds,
    );
    _promptController.text = widget.initialSystemPrompt ?? '';
  }

  @override
  void didUpdateWidget(covariant ChatDrawer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedBackgroundAssetId !=
        widget.selectedBackgroundAssetId) {
      _selectedBackgroundAssetId =
          widget.selectedBackgroundAssetId ?? _noBackgroundValue;
    }
    _selectedSpriteAssetIdsByCharacterId = Map<String, String>.from(
      widget.selectedSpriteAssetIdsByCharacterId,
    );
  }

  @override
  void dispose() {
    _promptController.dispose();
    super.dispose();
  }

  void _triggerChanged() {
    widget.onSettingsChanged(
      _temperature,
      _maxTokens,
      _promptController.text.trim().isEmpty
          ? null
          : _promptController.text.trim(),
    );
  }

  void _triggerGroupChatControlChanged() {
    widget.onGroupChatControlChanged(
      _groupChatActivationMode,
      Set<String>.from(_disabledGroupCharacterIds),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;
    final selectedCharacters = widget.allAvailableCharacters
        .where(
          (character) => widget.selectedCharacterIds.contains(character.id),
        )
        .toList();
    final backgroundAssets = widget.mediaAssets
        .where((asset) => asset.type == MediaAssetType.background)
        .toList();
    final spriteAssets = widget.mediaAssets
        .where((asset) => asset.type == MediaAssetType.sprite)
        .toList();

    return Drawer(
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16.0),
          children: [
            Text(
              loc.get('sessionConfiguration'),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 24),

            // Temperature slider
            Text(
              loc
                  .get('temperatureValue')
                  .replaceAll('{value}', _temperature.toStringAsFixed(1)),
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            Slider(
              value: _temperature,
              min: 0.0,
              max: 2.0,
              divisions: 20,
              label: _temperature.toStringAsFixed(1),
              onChanged: (val) {
                setState(() {
                  _temperature = val;
                });
                _triggerChanged();
              },
            ),
            Text(
              loc.get('temperatureHelp'),
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),

            // Max Tokens
            Text(
              loc
                  .get('maxResponseTokensValue')
                  .replaceAll('{value}', '$_maxTokens'),
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Slider(
                    value: _maxTokens.toDouble(),
                    min: 100,
                    max: 4000,
                    divisions: 39,
                    label: '$_maxTokens',
                    onChanged: (val) {
                      setState(() {
                        _maxTokens = val.toInt();
                      });
                      _triggerChanged();
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),

            // System prompt override
            Text(
              loc.get('systemInstructionOverride'),
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _promptController,
              maxLines: 6,
              decoration: InputDecoration(
                hintText: loc.get('systemInstructionHint'),
                helperText: loc.get('systemInstructionOverrideHelp'),
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => _triggerChanged(),
            ),
            const SizedBox(height: 24),
            _buildBackgroundSection(theme, loc, backgroundAssets),
            const SizedBox(height: 24),
            _buildSpriteSection(theme, loc, selectedCharacters, spriteAssets),
            const SizedBox(height: 24),
            const Divider(),
            const SizedBox(height: 12),

            // Select characters
            Text(
              loc.get('chatParticipants'),
              style: theme.textTheme.bodyLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            ...widget.allAvailableCharacters.map((char) {
              final isSelected = widget.selectedCharacterIds.contains(char.id);
              return CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(char.name),
                value: isSelected,
                secondary: CircleAvatar(
                  radius: 16,
                  backgroundImage: adaptiveImageProvider(char.avatarPath),
                  child: char.avatarPath == null || char.avatarPath!.isEmpty
                      ? Text(
                          char.name.isNotEmpty
                              ? char.name[0].toUpperCase()
                              : '?',
                        )
                      : null,
                ),
                onChanged: (val) {
                  final newIds = List<String>.from(widget.selectedCharacterIds);
                  if (val == true) {
                    newIds.add(char.id);
                  } else {
                    // 确保至少保留一个角色（可选，如果可以空就不限制）
                    newIds.remove(char.id);
                  }
                  widget.onCharactersChanged(newIds);
                },
              );
            }),
            if (selectedCharacters.length > 1) ...[
              const SizedBox(height: 12),
              _buildGroupChatSchedulingSection(
                context,
                theme,
                loc,
                selectedCharacters,
              ),
            ],
            const SizedBox(height: 24),
            const Divider(),
            const SizedBox(height: 12),

            // Select world books
            Text(
              loc.get('linkedWorldBooks'),
              style: theme.textTheme.bodyLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            widget.allAvailableWorldBooks.isEmpty
                ? Text(
                    loc.get('noAvailableWorldBooks'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  )
                : Column(
                    children: widget.allAvailableWorldBooks.map((wb) {
                      final isSelected = widget.selectedWorldBookIds.contains(
                        wb.id,
                      );
                      return CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(wb.name),
                        subtitle:
                            wb.description != null && wb.description!.isNotEmpty
                            ? Text(
                                wb.description!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              )
                            : null,
                        value: isSelected,
                        onChanged: (val) {
                          final newIds = List<String>.from(
                            widget.selectedWorldBookIds,
                          );
                          if (val == true) {
                            newIds.add(wb.id);
                          } else {
                            newIds.remove(wb.id);
                          }
                          widget.onWorldBooksChanged(newIds);
                        },
                      );
                    }).toList(),
                  ),
            const SizedBox(height: 24),
            const Divider(),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  loc.get('storyStateTracking'),
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.add_circle_outline),
                  tooltip: loc.get('addStoryState'),
                  onPressed: () => _showAddStoryStateDialog(context),
                ),
              ],
            ),
            const SizedBox(height: 8),
            widget.storyStates.isEmpty
                ? Text(
                    loc.get('noStoryStates'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  )
                : Column(
                    children: widget.storyStates.map((state) {
                      return Card(
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8.0,
                            vertical: 4.0,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Chip(
                                    label: Text(
                                      _categoryLabel(state.category),
                                      style: const TextStyle(fontSize: 10),
                                    ),
                                    padding: EdgeInsets.zero,
                                    materialTapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  const Spacer(),
                                  Switch(
                                    value: state.isActive,
                                    materialTapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    onChanged: (val) {
                                      widget.onUpdateStoryState(
                                        state.copyWith(isActive: val),
                                      );
                                    },
                                  ),
                                  IconButton(
                                    icon: const Icon(
                                      Icons.edit_outlined,
                                      size: 16,
                                    ),
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () => _showEditStoryStateDialog(
                                      context,
                                      state,
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(
                                      Icons.delete_outline,
                                      size: 16,
                                    ),
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () =>
                                        widget.onDeleteStoryState(state.id),
                                  ),
                                ],
                              ),
                              Padding(
                                padding: const EdgeInsets.only(
                                  bottom: 8.0,
                                  left: 4.0,
                                ),
                                child: Text(
                                  state.content,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    decoration: state.isActive
                                        ? null
                                        : TextDecoration.lineThrough,
                                    color: state.isActive
                                        ? null
                                        : theme.colorScheme.onSurfaceVariant
                                              .withValues(alpha: 0.5),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
          ],
        ),
      ),
    );
  }

  Widget _buildBackgroundSection(
    ThemeData theme,
    AppLocalizations loc,
    List<MediaAsset> backgroundAssets,
  ) {
    final selectedAsset = _backgroundAssetById(
      backgroundAssets,
      _selectedBackgroundAssetId,
    );
    final selectedValue = selectedAsset == null
        ? _noBackgroundValue
        : selectedAsset.id;
    final provider = selectedAsset == null
        ? null
        : adaptiveImageProvider(selectedAsset.dataUri);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          loc.get('sceneBackground'),
          style: theme.textTheme.bodyLarge?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          initialValue: selectedValue,
          decoration: InputDecoration(
            labelText: loc.get('sceneBackground'),
            border: const OutlineInputBorder(),
          ),
          items: [
            DropdownMenuItem(
              value: _noBackgroundValue,
              child: Text(loc.get('sceneBackgroundNone')),
            ),
            ...backgroundAssets.map(
              (asset) => DropdownMenuItem(
                value: asset.id,
                child: Text(asset.title, overflow: TextOverflow.ellipsis),
              ),
            ),
          ],
          onChanged: backgroundAssets.isEmpty
              ? null
              : (value) {
                  final nextValue = value ?? _noBackgroundValue;
                  setState(() {
                    _selectedBackgroundAssetId = nextValue;
                  });
                  widget.onBackgroundAssetChanged(
                    nextValue == _noBackgroundValue ? null : nextValue,
                  );
                },
        ),
        if (backgroundAssets.isEmpty) ...[
          const SizedBox(height: 8),
          Text(
            loc.get('noBackgroundAssets'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        if (provider != null) ...[
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: 96,
              width: double.infinity,
              child: Image(image: provider, fit: BoxFit.cover),
            ),
          ),
        ],
      ],
    );
  }

  MediaAsset? _backgroundAssetById(List<MediaAsset> assets, String id) {
    for (final asset in assets) {
      if (asset.id == id) return asset;
    }
    return null;
  }

  Widget _buildSpriteSection(
    ThemeData theme,
    AppLocalizations loc,
    List<Character> selectedCharacters,
    List<MediaAsset> spriteAssets,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          loc.get('characterSprites'),
          style: theme.textTheme.bodyLarge?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        if (selectedCharacters.isEmpty)
          Text(
            loc.get('noSelectedCharactersForSprites'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          )
        else if (spriteAssets.isEmpty)
          Text(
            loc.get('noSpriteAssets'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          )
        else
          ...selectedCharacters.map(
            (character) => _buildCharacterSpriteSelector(
              theme,
              loc,
              character,
              spriteAssets,
            ),
          ),
      ],
    );
  }

  Widget _buildCharacterSpriteSelector(
    ThemeData theme,
    AppLocalizations loc,
    Character character,
    List<MediaAsset> spriteAssets,
  ) {
    final selectedAsset = _spriteAssetById(
      spriteAssets,
      _selectedSpriteAssetIdsByCharacterId[character.id] ?? _noSpriteValue,
    );
    final selectedValue = selectedAsset == null
        ? _noSpriteValue
        : selectedAsset.id;
    final provider = selectedAsset == null
        ? null
        : adaptiveImageProvider(selectedAsset.dataUri);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<String>(
            key: ValueKey(
              'sprite-${character.id}-$selectedValue-${spriteAssets.length}',
            ),
            initialValue: selectedValue,
            decoration: InputDecoration(
              labelText: loc
                  .get('characterSpriteFor')
                  .replaceAll('{name}', character.name),
              border: const OutlineInputBorder(),
            ),
            items: [
              DropdownMenuItem(
                value: _noSpriteValue,
                child: Text(loc.get('characterSpriteNone')),
              ),
              ...spriteAssets.map(
                (asset) => DropdownMenuItem(
                  value: asset.id,
                  child: Text(asset.title, overflow: TextOverflow.ellipsis),
                ),
              ),
            ],
            onChanged: (value) {
              final nextValue = value ?? _noSpriteValue;
              setState(() {
                if (nextValue == _noSpriteValue) {
                  _selectedSpriteAssetIdsByCharacterId.remove(character.id);
                } else {
                  _selectedSpriteAssetIdsByCharacterId[character.id] =
                      nextValue;
                }
              });
              widget.onSpriteAssetChanged(
                character.id,
                nextValue == _noSpriteValue ? null : nextValue,
              );
            },
          ),
          if (selectedAsset != null && provider != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      border: Border.all(
                        color: theme.colorScheme.outlineVariant,
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: SizedBox(
                      width: 48,
                      height: 64,
                      child: Image(image: provider, fit: BoxFit.contain),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    selectedAsset.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  MediaAsset? _spriteAssetById(List<MediaAsset> assets, String id) {
    for (final asset in assets) {
      if (asset.id == id) return asset;
    }
    return null;
  }

  Widget _buildGroupChatSchedulingSection(
    BuildContext context,
    ThemeData theme,
    AppLocalizations loc,
    List<Character> selectedCharacters,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          loc.get('groupChatScheduling'),
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        SegmentedButton<GroupChatActivationMode>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(
              value: GroupChatActivationMode.natural,
              icon: const Icon(Icons.auto_awesome_outlined),
              label: Text(loc.get('groupModeNatural')),
            ),
            ButtonSegment(
              value: GroupChatActivationMode.list,
              icon: const Icon(Icons.format_list_bulleted_outlined),
              label: Text(loc.get('groupModeList')),
            ),
            ButtonSegment(
              value: GroupChatActivationMode.order,
              icon: const Icon(Icons.low_priority_outlined),
              label: Text(loc.get('groupModeOrder')),
            ),
          ],
          selected: {_groupChatActivationMode},
          onSelectionChanged: (selection) {
            setState(() {
              _groupChatActivationMode = selection.single;
            });
            _triggerGroupChatControlChanged();
          },
        ),
        const SizedBox(height: 8),
        Text(
          _groupModeHelp(loc, _groupChatActivationMode),
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          loc.get('groupDisabledSpeakers'),
          style: theme.textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        ...selectedCharacters.map((character) {
          final isDisabled = _disabledGroupCharacterIds.contains(character.id);
          return CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(character.name),
            subtitle: isDisabled ? Text(loc.get('groupSpeakerDisabled')) : null,
            value: isDisabled,
            secondary: CircleAvatar(
              radius: 14,
              backgroundImage: adaptiveImageProvider(character.avatarPath),
              child:
                  character.avatarPath == null || character.avatarPath!.isEmpty
                  ? Text(
                      character.name.isNotEmpty
                          ? character.name[0].toUpperCase()
                          : '?',
                      style: theme.textTheme.labelSmall,
                    )
                  : null,
            ),
            onChanged: (value) {
              setState(() {
                if (value == true) {
                  _disabledGroupCharacterIds.add(character.id);
                } else {
                  _disabledGroupCharacterIds.remove(character.id);
                }
              });
              _triggerGroupChatControlChanged();
            },
          );
        }),
      ],
    );
  }

  String _groupModeHelp(AppLocalizations loc, GroupChatActivationMode mode) {
    return switch (mode) {
      GroupChatActivationMode.natural => loc.get('groupModeNaturalHelp'),
      GroupChatActivationMode.list => loc.get('groupModeListHelp'),
      GroupChatActivationMode.order => loc.get('groupModeOrderHelp'),
    };
  }

  String _categoryLabel(StoryStateCategory cat) {
    final loc = AppLocalizations.of(context)!;
    switch (cat) {
      case StoryStateCategory.character:
        return loc.get('storyStateCharacter');
      case StoryStateCategory.location:
        return loc.get('storyStateLocation');
      case StoryStateCategory.event:
        return loc.get('storyStateEvent');
      case StoryStateCategory.relationship:
        return loc.get('storyStateRelationship');
      case StoryStateCategory.taboo:
        return loc.get('storyStateTaboo');
      case StoryStateCategory.style:
        return loc.get('storyStateStyle');
    }
  }

  void _showAddStoryStateDialog(BuildContext context) {
    StoryStateCategory selectedCategory = StoryStateCategory.event;
    final contentController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) {
        final loc = AppLocalizations.of(ctx)!;
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(loc.get('addStoryStateDialog')),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<StoryStateCategory>(
                    initialValue: selectedCategory,
                    decoration: InputDecoration(
                      labelText: loc.get('storyStateCategory'),
                    ),
                    items: StoryStateCategory.values.map((cat) {
                      return DropdownMenuItem(
                        value: cat,
                        child: Text(_categoryLabel(cat)),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setDialogState(() {
                          selectedCategory = val;
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: contentController,
                    maxLines: 4,
                    decoration: InputDecoration(
                      labelText: loc.get('storyStateContentLabel'),
                      border: const OutlineInputBorder(),
                      hintText: loc.get('storyStateContentHint'),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(loc.get('cancel')),
                ),
                FilledButton(
                  onPressed: () {
                    final text = contentController.text.trim();
                    if (text.isNotEmpty) {
                      widget.onAddStoryState(selectedCategory, text);
                    }
                    Navigator.pop(ctx);
                  },
                  child: Text(loc.get('add')),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showEditStoryStateDialog(BuildContext context, StoryState state) {
    StoryStateCategory selectedCategory = state.category;
    final contentController = TextEditingController(text: state.content);

    showDialog(
      context: context,
      builder: (ctx) {
        final loc = AppLocalizations.of(ctx)!;
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(loc.get('editStoryStateDialog')),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<StoryStateCategory>(
                    initialValue: selectedCategory,
                    decoration: InputDecoration(
                      labelText: loc.get('storyStateCategory'),
                    ),
                    items: StoryStateCategory.values.map((cat) {
                      return DropdownMenuItem(
                        value: cat,
                        child: Text(_categoryLabel(cat)),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setDialogState(() {
                          selectedCategory = val;
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: contentController,
                    maxLines: 4,
                    decoration: InputDecoration(
                      labelText: loc.get('storyStateContentLabel'),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(loc.get('cancel')),
                ),
                FilledButton(
                  onPressed: () {
                    final text = contentController.text.trim();
                    if (text.isNotEmpty) {
                      widget.onUpdateStoryState(
                        state.copyWith(
                          category: selectedCategory,
                          content: text,
                        ),
                      );
                    }
                    Navigator.pop(ctx);
                  },
                  child: Text(loc.get('save')),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
