import 'package:equatable/equatable.dart';

import 'character.dart';

enum GroupChatActivationMode { natural, list, order }

class GroupChatControl extends Equatable {
  final GroupChatActivationMode activationMode;
  final Set<String> disabledCharacterIds;

  const GroupChatControl({
    this.activationMode = GroupChatActivationMode.natural,
    this.disabledCharacterIds = const {},
  });

  bool get hasDirective =>
      activationMode != GroupChatActivationMode.natural ||
      disabledCharacterIds.isNotEmpty;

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
    if (enabledCharacters.isNotEmpty) {
      lines.add('Enabled speakers: ${enabledCharacters.join(', ')}.');
    }
    if (disabledCharacters.isNotEmpty) {
      lines.add(
        'Disabled speakers: ${disabledCharacters.join(', ')}. Do not write dialogue or actions for them unless the user explicitly re-enables them.',
      );
    }
    return lines.join('\n');
  }

  @override
  List<Object?> get props => [activationMode, disabledCharacterIds];
}
