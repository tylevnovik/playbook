import 'package:dartz/dartz.dart';
import 'package:collection/collection.dart';
import '../../core/error/failures.dart';
import '../../core/utils/text_replacement_engine.dart';
import '../../core/utils/token_estimator.dart';
import '../entities/character.dart';
import '../entities/group_chat_control.dart';
import '../entities/message.dart';
import '../entities/llm_config.dart';
import '../entities/persona.dart';
import '../entities/story_state.dart';
import '../entities/text_replacement_rule.dart';
import '../entities/world_book.dart';
import '../entities/prompt_preset.dart';
import '../repositories/world_book_repository.dart';
import '../repositories/story_state_repository.dart';

class BuildPrompt {
  final WorldBookRepository worldBookRepository;
  final StoryStateRepository storyStateRepository;
  final Map<String, Map<String, _LockedWorldBookEntry>> _worldBookLocks = {};
  final Map<String, Map<String, int>> _worldBookCooldowns = {};
  int _nextWorldBookLockOrder = 0;

  BuildPrompt({
    required this.worldBookRepository,
    required this.storyStateRepository,
  });

  Future<Either<Failure, List<Message>>> call({
    required String chatId,
    Character? activeCharacter,
    required List<Character> allCharacters,
    required List<String> worldBookIds,
    required List<Message> messages,
    required LlmConfig config,
    String? username,
    String? userDescription,
    String? systemPromptOverride,
    String? summary,
    List<Character> allAvailableCharacters = const [],
    PromptPreset? promptPreset,
    List<UserPersona> personas = const [],
    List<TextReplacementRule> textReplacementRules = const [],
    GroupChatControl groupChatControl = const GroupChatControl(),
  }) async {
    final promptMessages = <Message>[];
    final activePreset = promptPreset ?? PromptPreset.builtInPresets().first;
    int tokenBudget = config.contextWindow - config.maxTokens;

    // 1. System prompt
    final systemPrompt = _buildSystemPrompt(
      activeCharacter,
      allCharacters,
      username,
      userDescription,
      systemPromptOverride,
      activePreset,
      groupChatControl,
    );
    promptMessages.add(
      Message(
        id: 'system',
        chatId: '',
        role: MessageRole.system,
        content: systemPrompt,
        createdAt: DateTime.now(),
      ),
    );
    tokenBudget -= TokenEstimator.estimate(systemPrompt);

    // 2. Summary stays near the top because it changes much less often than
    // recent messages and usually benefits from provider-side prompt caching.
    if (summary != null && summary.isNotEmpty) {
      tokenBudget -= TokenEstimator.estimate(summary);
      if (tokenBudget > 0) {
        promptMessages.add(
          Message(
            id: 'summary',
            chatId: '',
            role: MessageRole.system,
            content: '## Previous Conversation Summary\n$summary',
            createdAt: DateTime.now(),
          ),
        );
      }
    }

    // 3. Dynamic Story States
    final storyStatesResult = await storyStateRepository.getActiveStoryStates(
      chatId,
    );
    final activeStates = storyStatesResult.fold(
      (_) => <StoryState>[],
      (list) => list,
    );
    if (activeStates.isNotEmpty) {
      final characterStates = activeStates.where(
        (s) => s.category == StoryStateCategory.character,
      );
      final locationStates = activeStates.where(
        (s) => s.category == StoryStateCategory.location,
      );
      final eventStates = activeStates.where(
        (s) => s.category == StoryStateCategory.event,
      );
      final relationshipStates = activeStates.where(
        (s) => s.category == StoryStateCategory.relationship,
      );
      final tabooStates = activeStates.where(
        (s) => s.category == StoryStateCategory.taboo,
      );
      final styleStates = activeStates.where(
        (s) => s.category == StoryStateCategory.style,
      );

      final stateBuffer = StringBuffer();
      stateBuffer.writeln('## Current Story & World States');

      if (characterStates.isNotEmpty) {
        stateBuffer.writeln('\n### Character States');
        for (final s in characterStates) {
          stateBuffer.writeln('- ${s.content}');
        }
      }
      if (locationStates.isNotEmpty) {
        stateBuffer.writeln('\n### Location States');
        for (final s in locationStates) {
          stateBuffer.writeln('- ${s.content}');
        }
      }
      if (relationshipStates.isNotEmpty) {
        stateBuffer.writeln('\n### Character Relationships');
        for (final s in relationshipStates) {
          stateBuffer.writeln('- ${s.content}');
        }
      }
      if (eventStates.isNotEmpty) {
        stateBuffer.writeln('\n### Event States & Foreshadowing');
        for (final s in eventStates) {
          stateBuffer.writeln('- ${s.content}');
        }
      }
      if (tabooStates.isNotEmpty) {
        stateBuffer.writeln('\n### Taboos (Never do these)');
        for (final s in tabooStates) {
          stateBuffer.writeln('- ${s.content}');
        }
      }
      if (styleStates.isNotEmpty) {
        stateBuffer.writeln('\n### Style Constraints');
        for (final s in styleStates) {
          stateBuffer.writeln('- ${s.content}');
        }
      }

      final statesContext = stateBuffer.toString();
      tokenBudget -= TokenEstimator.estimate(statesContext);
      if (tokenBudget > 0) {
        promptMessages.add(
          Message(
            id: 'story_states_context',
            chatId: '',
            role: MessageRole.system,
            content: statesContext,
            createdAt: DateTime.now(),
          ),
        );
      }
    }

    // 4. World book entries stay close to recent messages because they are
    // driven by changing conversation text. A short lock avoids prefix jitter.
    String? postHistoryWorldContext;
    if (worldBookIds.isNotEmpty) {
      final recentMessageTexts = messages.reversed
          .take(12)
          .map((m) => m.content)
          .toList();
      final recentText = recentMessageTexts.join(' ');
      final allMatchedEntries = await _collectWorldBookEntries(
        worldBookIds: worldBookIds,
        seedText: recentText,
        seedChunks: recentMessageTexts,
      );

      final selectedEntries = _selectWorldBookEntries(
        chatId: chatId,
        worldBookIds: worldBookIds,
        messageCount: messages.length,
        matchedEntries: allMatchedEntries,
      );

      final beforeEntries = selectedEntries
          .where((entry) => !_isAfterPositionWorldBookEntry(entry))
          .toList();
      final afterEntries = selectedEntries
          .where(_isAfterPositionWorldBookEntry)
          .toList();

      if (beforeEntries.isNotEmpty) {
        final worldContext = _formatWorldContext(beforeEntries);
        tokenBudget -= TokenEstimator.estimate(worldContext);
        if (tokenBudget > 0) {
          promptMessages.add(
            Message(
              id: 'world_context',
              chatId: '',
              role: MessageRole.system,
              content: '## World Context\n$worldContext',
              createdAt: DateTime.now(),
            ),
          );
        }
      }
      if (afterEntries.isNotEmpty) {
        postHistoryWorldContext = _formatWorldContext(afterEntries);
      }
    }

    // 5. Recent messages (fit as many as budget allows)
    final recentMessages = messages.reversed
        .take(config.contextWindow ~/ 200)
        .toList()
        .reversed;
    final userName = username ?? 'User';
    for (final msg in recentMessages) {
      final transformedContent = applyTextReplacementRules(
        msg.content,
        textReplacementRules,
      );
      final msgTokens = TokenEstimator.estimate(transformedContent);
      if (tokenBudget - msgTokens < 0) break;
      tokenBudget -= msgTokens;

      // Format with speaker prefix so the LLM knows who is speaking
      String prefix = '';
      if (msg.senderId == 'dm') {
        prefix = '[DM]';
      } else if (msg.senderId != null) {
        final importedSpeakerName = _importedSpeakerName(msg.senderId);
        final persona = importedSpeakerName == null
            ? _personaForSenderId(msg.senderId, personas)
            : null;
        final char = persona == null && importedSpeakerName == null
            ? allCharacters.firstWhereOrNull((c) => c.id == msg.senderId) ??
                  allAvailableCharacters.firstWhereOrNull(
                    (c) => c.id == msg.senderId,
                  )
            : null;
        if (importedSpeakerName != null) {
          prefix = '[$importedSpeakerName]';
        } else if (persona != null) {
          prefix = '[${persona.name}]';
        } else if (char != null) {
          prefix = '[${char.name}]';
        } else {
          prefix = '[Character]';
        }
      } else {
        prefix = '[$userName]';
      }

      final formattedContent = transformedContent.trim().startsWith('[')
          ? transformedContent
          : _formatHistoryMessage(
              activePreset,
              speaker: prefix.replaceAll(RegExp(r'^\[|\]$'), ''),
              message: transformedContent,
            );
      promptMessages.add(msg.copyWith(content: formattedContent));
    }

    if (postHistoryWorldContext != null) {
      tokenBudget -= TokenEstimator.estimate(postHistoryWorldContext);
      if (tokenBudget > 0) {
        promptMessages.add(
          Message(
            id: 'world_context_after',
            chatId: '',
            role: MessageRole.system,
            content: '## World Context\n$postHistoryWorldContext',
            createdAt: DateTime.now(),
          ),
        );
      }
    }

    return Right(promptMessages);
  }

  Future<List<WorldBookEntry>> _collectWorldBookEntries({
    required List<String> worldBookIds,
    required String seedText,
    List<String> seedChunks = const [],
  }) async {
    final selected = <String, WorldBookEntry>{};
    var frontierText = seedText;

    for (var round = 0; round < 3; round++) {
      if (frontierText.trim().isEmpty && round > 0) break;

      final roundMatches = <WorldBookEntry>[];
      for (final wbId in worldBookIds) {
        final entriesResult = await worldBookRepository.matchEntries(
          wbId,
          frontierText,
          scanChunks: round == 0 ? seedChunks : const [],
        );
        entriesResult.fold(
          (_) => null,
          (entries) => roundMatches.addAll(entries),
        );
      }

      final newEntries = <WorldBookEntry>[];
      for (final entry in roundMatches) {
        if (selected.containsKey(entry.id)) continue;
        selected[entry.id] = entry;
        newEntries.add(entry);
      }
      if (newEntries.isEmpty) break;

      frontierText = newEntries
          .map((entry) => '${entry.name}\n${entry.content}')
          .join('\n\n');
    }

    return selected.values.toList();
  }

  List<WorldBookEntry> _selectWorldBookEntries({
    required String chatId,
    required List<String> worldBookIds,
    required int messageCount,
    required List<WorldBookEntry> matchedEntries,
  }) {
    final cacheKey = '$chatId:${worldBookIds.join('|')}';
    final locks = _worldBookLocks.putIfAbsent(
      cacheKey,
      () => <String, _LockedWorldBookEntry>{},
    );
    final cooldowns = _worldBookCooldowns.putIfAbsent(
      cacheKey,
      () => <String, int>{},
    );

    cooldowns.removeWhere((_, cooldownUntil) => cooldownUntil < messageCount);
    final expiredLocks = locks.entries
        .where((entry) => entry.value.expiresAtMessageCount < messageCount)
        .toList();
    for (final expired in expiredLocks) {
      final cooldownTurns = _readWorldBookIntMetadata(
        expired.value.entry.metadata,
        const ['cooldown'],
        fallback: 0,
      ).clamp(0, 200);
      if (cooldownTurns > 0) {
        cooldowns[expired.key] = messageCount + cooldownTurns - 1;
      }
      locks.remove(expired.key);
    }

    final uniqueMatches = <String, WorldBookEntry>{};
    for (final entry in matchedEntries) {
      final existing = uniqueMatches[entry.id];
      if (existing == null || entry.priority > existing.priority) {
        uniqueMatches[entry.id] = entry;
      }
    }

    final sortedNewMatches = uniqueMatches.values.toList()
      ..sort((a, b) {
        final priorityCompare = b.priority.compareTo(a.priority);
        if (priorityCompare != 0) return priorityCompare;
        return a.name.compareTo(b.name);
      });

    for (final entry in sortedNewMatches) {
      final cooldownUntil = cooldowns[entry.id];
      if (cooldownUntil != null && cooldownUntil >= messageCount) {
        continue;
      }
      final existing = locks[entry.id];
      final delayTurns = _readWorldBookIntMetadata(entry.metadata, const [
        'delay',
      ], fallback: 0).clamp(0, 200);
      final stickyTurns = _readWorldBookIntMetadata(entry.metadata, const [
        'sticky',
      ], fallback: 4).clamp(0, 200);
      final activeAtMessageCount =
          existing?.activeAtMessageCount ?? messageCount + delayTurns;
      final existingIsPending =
          existing != null && existing.activeAtMessageCount > messageCount;
      final expiresFromActivation = existing == null || existingIsPending;
      locks[entry.id] = _LockedWorldBookEntry(
        entry: entry,
        order: existing?.order ?? _nextWorldBookLockOrder++,
        activeAtMessageCount: activeAtMessageCount,
        expiresAtMessageCount: expiresFromActivation
            ? activeAtMessageCount + stickyTurns
            : messageCount + stickyTurns,
      );
    }

    final stableEntries =
        locks.values
            .where((lock) => lock.activeAtMessageCount <= messageCount)
            .toList()
          ..sort((a, b) {
            final priorityCompare = b.entry.priority.compareTo(
              a.entry.priority,
            );
            if (priorityCompare != 0) return priorityCompare;
            return a.order.compareTo(b.order);
          });

    final selectedEntries = <WorldBookEntry>[];
    var worldContextTokens = 0;
    for (final lock in stableEntries) {
      final entryTokens = TokenEstimator.estimate(lock.entry.content);
      if (selectedEntries.isNotEmpty &&
          worldContextTokens + entryTokens > 1200) {
        continue;
      }
      selectedEntries.add(lock.entry);
      worldContextTokens += entryTokens;
      if (selectedEntries.length >= 12) break;
    }

    return selectedEntries;
  }

  String _formatWorldContext(List<WorldBookEntry> entries) {
    return entries
        .map((entry) => '### ${entry.name}\n${entry.content}')
        .join('\n\n');
  }

  bool _isAfterPositionWorldBookEntry(WorldBookEntry entry) {
    final position = _readWorldBookPosition(entry.metadata);
    return position == 1 || position == 3 || position == 6;
  }

  int _readWorldBookPosition(Map<String, dynamic> metadata) {
    final raw = metadata['raw'];
    final rawPosition = raw is Map ? raw['position'] : null;
    return _coerceWorldBookPosition(metadata['position']) ??
        _coerceWorldBookPosition(rawPosition) ??
        0;
  }

  int? _coerceWorldBookPosition(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) {
      final parsed = int.tryParse(value);
      if (parsed != null) return parsed;
      final normalized = value.toLowerCase().trim();
      if (normalized.contains('after') || normalized.contains('bottom')) {
        return 1;
      }
      if (normalized.contains('before') || normalized.contains('top')) {
        return 0;
      }
    }
    return null;
  }

  int _readWorldBookIntMetadata(
    Map<String, dynamic> metadata,
    List<String> keys, {
    required int fallback,
  }) {
    final raw = metadata['raw'];
    for (final key in keys) {
      final value = _coerceWorldBookInt(metadata[key]);
      if (value != null) return value;
    }
    if (raw is Map) {
      for (final key in keys) {
        final value = _coerceWorldBookInt(raw[key]);
        if (value != null) return value;
      }
    }
    return fallback;
  }

  int? _coerceWorldBookInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  String _buildSystemPrompt(
    Character? activeCharacter,
    List<Character> allCharacters,
    String? username,
    String? userDescription,
    String? systemPromptOverride,
    PromptPreset promptPreset,
    GroupChatControl groupChatControl,
  ) {
    final userName = username ?? 'User';
    final userDesc = userDescription ?? '';
    final selectedCharacters = _orderCharacters(allCharacters, activeCharacter);
    final groupChatDirective = groupChatControl.buildPromptDirective(
      selectedCharacters,
    );
    final customPrompt = systemPromptOverride?.trim().isNotEmpty == true
        ? systemPromptOverride!.trim()
        : _buildCharacterInstructions(selectedCharacters, promptPreset);
    final customSections = [
      if (customPrompt.isNotEmpty) customPrompt,
      if (groupChatDirective.isNotEmpty) groupChatDirective,
    ].join('\n\n');

    if (selectedCharacters.isEmpty) {
      return _renderSystemTemplate(
        promptPreset,
        variables: {
          'base_system_prompt':
              'You are a flexible chat, writing, and roleplay assistant.\n'
              'No character is required for this conversation. If the user asks for story or roleplay output, you may narrate as [DM].',
          'preset_system_prompt': promptPreset.systemPrompt,
          'character_section': '',
          'character_instructions_section': customSections.isEmpty
              ? ''
              : '## Session Instructions\n$customSections',
          'user': userName,
          'user_description': userDesc,
        },
      );
    }

    final characterRoster = selectedCharacters
        .map((c) => _formatCharacterForPrompt(c, promptPreset))
        .join('\n');
    final customSection = customSections.isNotEmpty
        ? '\n\n## Character Instructions\n$customSections'
        : '';

    return _renderSystemTemplate(
      promptPreset,
      variables: {
        'base_system_prompt':
            'You are a group chat roleplay orchestrator and narrator (DM).\n'
            'Stay in character at all times. You can write narrations or describe scenes as [DM], and speak/act as any of the selected characters in this chat.',
        'preset_system_prompt': promptPreset.systemPrompt,
        'character_section': '## Characters in this Chat\n$characterRoster',
        'character_instructions_section': customSection.trim(),
        'user': userName,
        'user_description': userDesc,
      },
    );
  }

  List<Character> _orderCharacters(
    List<Character> allCharacters,
    Character? activeCharacter,
  ) {
    if (activeCharacter == null) return allCharacters;

    final ordered = <Character>[activeCharacter];
    for (final character in allCharacters) {
      if (character.id != activeCharacter.id) {
        ordered.add(character);
      }
    }
    return ordered;
  }

  String _buildCharacterInstructions(
    List<Character> characters,
    PromptPreset promptPreset,
  ) {
    final instructions = <String>[];
    for (final character in characters) {
      final systemPrompt = character.systemPrompt?.trim();
      final examples = character.exampleMessages?.trim();
      if ((systemPrompt == null || systemPrompt.isEmpty) &&
          (examples == null || examples.isEmpty)) {
        continue;
      }
      final sections = [
        if (systemPrompt != null && systemPrompt.isNotEmpty) systemPrompt,
        if (examples != null && examples.isNotEmpty)
          '${promptPreset.exampleSeparator}\n$examples',
      ];
      instructions.add('### ${character.name}\n${sections.join('\n\n')}');
    }
    return instructions.join('\n\n');
  }

  String _formatCharacterForPrompt(
    Character character,
    PromptPreset promptPreset,
  ) {
    final lines = [
      '- Name: ${character.name}',
      '  Description: ${character.description}',
      if (character.greeting.trim().isNotEmpty)
        '  Greeting: ${character.greeting}',
    ];
    return _applyMacros(lines.join('\n'), promptPreset);
  }

  String _formatHistoryMessage(
    PromptPreset promptPreset, {
    required String speaker,
    required String message,
  }) {
    final template = promptPreset.instructTemplate.trim().isEmpty
        ? PromptPreset.defaultInstructTemplate
        : promptPreset.instructTemplate;
    return _applyMacros(
      _renderTemplate(template, {'speaker': speaker, 'message': message}),
      promptPreset,
    );
  }

  String _renderSystemTemplate(
    PromptPreset promptPreset, {
    required Map<String, String> variables,
  }) {
    return _applyMacros(
      _renderTemplate(
        promptPreset.contextTemplate,
        variables,
      ).replaceAll(RegExp(r'\n{3,}'), '\n\n').trim(),
      promptPreset,
    );
  }

  String _renderTemplate(String template, Map<String, String> variables) {
    var rendered = template;
    for (final entry in variables.entries) {
      rendered = rendered
          .replaceAll('{{${entry.key}}}', entry.value)
          .replaceAll('{${entry.key}}', entry.value);
    }
    return rendered;
  }

  String _applyMacros(String value, PromptPreset promptPreset) {
    var rendered = value;
    for (final entry in promptPreset.macros.entries) {
      rendered = rendered
          .replaceAll('{{${entry.key}}}', entry.value)
          .replaceAll('{${entry.key}}', entry.value);
    }
    return rendered;
  }

  UserPersona? _personaForSenderId(
    String? senderId,
    List<UserPersona> personas,
  ) {
    if (senderId == null || !senderId.startsWith('persona:')) return null;
    final id = senderId.substring('persona:'.length);
    return personas.firstWhereOrNull((persona) => persona.id == id);
  }

  String? _importedSpeakerName(String? senderId) {
    if (senderId == null || !senderId.startsWith('st:')) return null;
    final name = senderId.substring(3).trim();
    return name.isEmpty ? null : name;
  }
}

class _LockedWorldBookEntry {
  final WorldBookEntry entry;
  final int order;
  final int activeAtMessageCount;
  final int expiresAtMessageCount;

  const _LockedWorldBookEntry({
    required this.entry,
    required this.order,
    required this.activeAtMessageCount,
    required this.expiresAtMessageCount,
  });
}
