import 'package:equatable/equatable.dart';

import 'character.dart';

enum GroupChatActivationMode { natural, list, order }

enum GroupChatGenerationMode { swap, append, appendDisabled }

class GroupChatControl extends Equatable {
  static const defaultAutoModeDelaySeconds = 5;

  final GroupChatActivationMode activationMode;
  final GroupChatGenerationMode generationMode;
  final Set<String> disabledCharacterIds;
  final int autoModeDelaySeconds;
  final List<String> queuedCharacterIds;
  final Map<String, String> depthPromptsByCharacterId;

  const GroupChatControl({
    this.activationMode = GroupChatActivationMode.natural,
    this.generationMode = GroupChatGenerationMode.swap,
    this.disabledCharacterIds = const {},
    this.autoModeDelaySeconds = defaultAutoModeDelaySeconds,
    this.queuedCharacterIds = const [],
    this.depthPromptsByCharacterId = const {},
  });

  bool get hasDirective =>
      activationMode != GroupChatActivationMode.natural ||
      generationMode != GroupChatGenerationMode.swap ||
      disabledCharacterIds.isNotEmpty ||
      autoModeDelaySeconds != defaultAutoModeDelaySeconds ||
      queuedCharacterIds.isNotEmpty ||
      depthPromptsByCharacterId.values.any((value) => value.trim().isNotEmpty);

  GroupChatControl copyWith({
    GroupChatActivationMode? activationMode,
    GroupChatGenerationMode? generationMode,
    Set<String>? disabledCharacterIds,
    int? autoModeDelaySeconds,
    List<String>? queuedCharacterIds,
    Map<String, String>? depthPromptsByCharacterId,
  }) {
    return GroupChatControl(
      activationMode: activationMode ?? this.activationMode,
      generationMode: generationMode ?? this.generationMode,
      disabledCharacterIds: disabledCharacterIds ?? this.disabledCharacterIds,
      autoModeDelaySeconds: autoModeDelaySeconds ?? this.autoModeDelaySeconds,
      queuedCharacterIds: queuedCharacterIds ?? this.queuedCharacterIds,
      depthPromptsByCharacterId:
          depthPromptsByCharacterId ?? this.depthPromptsByCharacterId,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'activation_mode': activationMode.name,
      'generation_mode': generationMode.name,
      'disabled_character_ids': disabledCharacterIds.toList(),
      'auto_mode_delay_seconds': autoModeDelaySeconds,
      'queued_character_ids': queuedCharacterIds,
      'depth_prompts_by_character_id': depthPromptsByCharacterId,
    };
  }

  factory GroupChatControl.fromJson(Object? value) {
    if (value is! Map) return const GroupChatControl();
    final map = Map<String, dynamic>.from(value);
    final delay =
        _readInt(map['auto_mode_delay_seconds']) ??
        _readInt(map['auto_mode_delay']) ??
        defaultAutoModeDelaySeconds;
    return GroupChatControl(
      activationMode: _readEnum(
        map['activation_mode'],
        GroupChatActivationMode.values,
        GroupChatActivationMode.natural,
      ),
      generationMode: _readEnum(
        map['generation_mode'],
        GroupChatGenerationMode.values,
        GroupChatGenerationMode.swap,
      ),
      disabledCharacterIds: _readStringList(
        map['disabled_character_ids'],
      ).toSet(),
      autoModeDelaySeconds: delay < 1 ? defaultAutoModeDelaySeconds : delay,
      queuedCharacterIds: _readStringList(map['queued_character_ids']),
      depthPromptsByCharacterId: _readStringMap(
        map['depth_prompts_by_character_id'],
      ),
    );
  }

  String buildPromptDirective(List<Character> selectedCharacters) {
    if (!hasDirective || selectedCharacters.length < 2) return '';

    final enabledCharacters = selectedCharacters
        .where((character) => !disabledCharacterIds.contains(character.id))
        .map((character) => character.name.trim())
        .where((name) => name.isNotEmpty)
        .toList();
    final disabledCharacters = selectedCharacters
        .where((character) => disabledCharacterIds.contains(character.id))
        .map((character) => character.name.trim())
        .where((name) => name.isNotEmpty)
        .toList();
    final charactersById = {
      for (final character in selectedCharacters) character.id: character,
    };

    final lines = <String>['## Group Chat Scheduling'];
    switch (activationMode) {
      case GroupChatActivationMode.natural:
        lines.add(
          'Use natural activation: choose the speaker or narrator turn that best fits the current scene.',
        );
      case GroupChatActivationMode.list:
        lines.add(
          'Use list activation: include a concise response block for each enabled character in roster order when the scene calls for character dialogue.',
        );
      case GroupChatActivationMode.order:
        lines.add(
          'Use order activation: continue with the next enabled character in roster order, using [DM] only for narration or scene transitions.',
        );
    }
    switch (generationMode) {
      case GroupChatGenerationMode.swap:
        lines.add(
          'Use swap generation mode: focus on the currently selected speaker unless the activation rule asks for another speaker.',
        );
      case GroupChatGenerationMode.append:
        lines.add(
          'Use append generation mode: keep all enabled group members available as context and write a coordinated group continuation.',
        );
      case GroupChatGenerationMode.appendDisabled:
        lines.add(
          'Use append-disabled generation mode: keep disabled members available as background context, but do not write their active dialogue unless directly asked.',
        );
    }
    if (enabledCharacters.isNotEmpty) {
      lines.add('Enabled speakers: ${enabledCharacters.join(', ')}.');
    }
    if (disabledCharacters.isNotEmpty) {
      lines.add(
        'Disabled speakers: ${disabledCharacters.join(', ')}. Do not write dialogue or actions for them unless the user explicitly re-enables them.',
      );
    }
    if (autoModeDelaySeconds != defaultAutoModeDelaySeconds) {
      lines.add(
        'Auto mode delay: use a ${autoModeDelaySeconds}s pacing interval between automatic group turns.',
      );
    }
    final queuedNames = queuedCharacterIds
        .map((id) => charactersById[id]?.name.trim())
        .whereType<String>()
        .where((name) => name.isNotEmpty)
        .toList();
    if (queuedNames.isNotEmpty) {
      lines.add(
        'Queued speakers: ${queuedNames.join(' -> ')}. Prefer this queue order before falling back to the activation mode.',
      );
    }
    for (final character in selectedCharacters) {
      final prompt = depthPromptsByCharacterId[character.id]?.trim();
      if (prompt == null || prompt.isEmpty) continue;
      final name = character.name.trim().isEmpty
          ? character.id
          : character.name.trim();
      lines.add('Depth prompt for $name: $prompt');
    }
    return lines.join('\n');
  }

  @override
  List<Object?> get props => [
    activationMode,
    generationMode,
    disabledCharacterIds,
    autoModeDelaySeconds,
    queuedCharacterIds,
    depthPromptsByCharacterId,
  ];

  static T _readEnum<T extends Enum>(
    Object? value,
    List<T> values,
    T fallback,
  ) {
    if (value is String) {
      final normalized = value.trim();
      for (final item in values) {
        if (item.name == normalized) return item;
      }
    }
    return fallback;
  }

  static int? _readInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  static List<String> _readStringList(Object? value) {
    if (value is! List) return const [];
    return value
        .map((item) => item.toString().trim())
        .where((item) => item.isNotEmpty)
        .toList();
  }

  static Map<String, String> _readStringMap(Object? value) {
    if (value is! Map) return const {};
    final result = <String, String>{};
    value.forEach((key, rawValue) {
      final id = key.toString().trim();
      final text = rawValue.toString().trim();
      if (id.isNotEmpty && text.isNotEmpty) {
        result[id] = text;
      }
    });
    return result;
  }
}
