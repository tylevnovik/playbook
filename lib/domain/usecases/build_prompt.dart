import 'package:dartz/dartz.dart';
import 'package:collection/collection.dart';
import '../../core/error/failures.dart';
import '../../core/utils/token_estimator.dart';
import '../entities/character.dart';
import '../entities/message.dart';
import '../entities/llm_config.dart';
import '../entities/story_state.dart';
import '../entities/world_book.dart';
import '../repositories/world_book_repository.dart';
import '../repositories/story_state_repository.dart';

class BuildPrompt {
  final WorldBookRepository worldBookRepository;
  final StoryStateRepository storyStateRepository;
  final Map<String, Map<String, _LockedWorldBookEntry>> _worldBookLocks = {};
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
  }) async {
    final promptMessages = <Message>[];
    int tokenBudget = config.contextWindow - config.maxTokens;

    // 1. System prompt
    final systemPrompt = _buildSystemPrompt(
      activeCharacter,
      allCharacters,
      username,
      userDescription,
      systemPromptOverride,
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
    if (worldBookIds.isNotEmpty) {
      final allMatchedEntries = <WorldBookEntry>[];
      final recentText = messages.reversed
          .take(12)
          .map((m) => m.content)
          .join(' ');
      for (final wbId in worldBookIds) {
        final entriesResult = await worldBookRepository.matchEntries(
          wbId,
          recentText,
        );
        entriesResult.fold(
          (failure) => null,
          (entries) => allMatchedEntries.addAll(entries),
        );
      }

      final selectedEntries = _selectWorldBookEntries(
        chatId: chatId,
        worldBookIds: worldBookIds,
        messageCount: messages.length,
        matchedEntries: allMatchedEntries,
      );

      if (selectedEntries.isNotEmpty) {
        final worldContext = selectedEntries.map((e) => e.content).join('\n\n');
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
    }

    // 5. Recent messages (fit as many as budget allows)
    final recentMessages = messages.reversed
        .take(config.contextWindow ~/ 200)
        .toList()
        .reversed;
    final userName = username ?? 'User';
    for (final msg in recentMessages) {
      final msgTokens = TokenEstimator.estimate(msg.content);
      if (tokenBudget - msgTokens < 0) break;
      tokenBudget -= msgTokens;

      // Format with speaker prefix so the LLM knows who is speaking
      String prefix = '';
      if (msg.senderId == 'dm') {
        prefix = '[DM]';
      } else if (msg.senderId != null) {
        final char =
            allCharacters.firstWhereOrNull((c) => c.id == msg.senderId) ??
            allAvailableCharacters.firstWhereOrNull(
              (c) => c.id == msg.senderId,
            );
        if (char != null) {
          prefix = '[${char.name}]';
        } else {
          prefix = '[Character]';
        }
      } else {
        prefix = '[$userName]';
      }

      final formattedContent = msg.content.trim().startsWith('[')
          ? msg.content
          : '$prefix: ${msg.content}';
      promptMessages.add(msg.copyWith(content: formattedContent));
    }

    return Right(promptMessages);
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

    locks.removeWhere((_, lock) => lock.expiresAtMessageCount < messageCount);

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
      final existing = locks[entry.id];
      locks[entry.id] = _LockedWorldBookEntry(
        entry: entry,
        order: existing?.order ?? _nextWorldBookLockOrder++,
        expiresAtMessageCount: messageCount + 4,
      );
    }

    final stableEntries = locks.values.toList()
      ..sort((a, b) => a.order.compareTo(b.order));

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

  String _buildSystemPrompt(
    Character? activeCharacter,
    List<Character> allCharacters,
    String? username,
    String? userDescription,
    String? systemPromptOverride,
  ) {
    final userName = username ?? 'User';
    final userDesc = userDescription ?? '';
    final customPrompt = systemPromptOverride?.trim().isNotEmpty == true
        ? systemPromptOverride!.trim()
        : activeCharacter?.systemPrompt ?? '';

    if (activeCharacter == null) {
      final characterPrompt = allCharacters.isNotEmpty
          ? '\n## Optional Characters in this Chat\n${allCharacters.map((c) => '- Name: ${c.name}\n  Description: ${c.description}').join('\n')}'
          : '';

      return '''You are a flexible chat, writing, and roleplay assistant.
No character is required for this conversation. If the user asks for story or roleplay output, you may narrate as [DM] and may use any optional character context below when it is relevant.$characterPrompt

$customPrompt

## Output Rules
1. Follow the user's latest intent first. If this is roleplay or story output, speaker-prefixed blocks are allowed.
2. Use `[DM]: narration` for environment, scene description, or action outcomes when a narrator voice is useful.
3. Only speak as a named character when the user has clearly asked for that character or provided enough context.
4. The user is named $userName. The user can also speak as [DM] or as a character using a `[Name]:` prefix in the history.
5. Do not add meta-commentary unless the user explicitly asks for explanation.

The user's description/role is: $userDesc''';
    }

    final otherChars = allCharacters.where((c) => c.id != activeCharacter.id);
    final otherCharsPrompt = otherChars.isNotEmpty
        ? '\n## Other Characters in this Group Chat\n${otherChars.map((c) => '- Name: ${c.name}\n  Description: ${c.description}').join('\n')}'
        : '';

    return '''You are a group chat roleplay orchestrator and narrator (DM).
Stay in character at all times. You can write narrations or describe scenes as [DM], and speak/act as any of the characters in the group chat:
- Name: ${activeCharacter.name} (Primary character)
  Description: ${activeCharacter.description}
$otherCharsPrompt

$customPrompt

## Critical Multi-Character / DM Rules
1. When generating a response, you can output dialogue/actions for characters, or scene narration as [DM].
2. Every block of content you output MUST start with a speaker label in brackets at the beginning of a line:
   - Use `[DM]: narration` for environment/scene description or action outcome.
   - Use `[Character Name]: content` for character dialogue and actions (e.g. `[${activeCharacter.name}]: ...`).
   Example:
   [DM]: Carter nods slowly.
   [${activeCharacter.name}]: "Who goes there?"
3. Not all characters must speak in every turn. Only generate output for characters who have something meaningful to say or react to in this context. If no character needs to speak, just use [DM] to describe the scene.
4. The user is named $userName. The user can also roleplay/speak as characters or as [DM]. Pay attention to who is speaking based on their `[Name]:` prefix in the history.
5. Do not include any meta-commentary, explanations, or quotes around the whole block. Only output the speaker-prefixed lines. Keep the tone engaging and atmospheric.

The user's description/role is: $userDesc''';
  }
}

class _LockedWorldBookEntry {
  final WorldBookEntry entry;
  final int order;
  final int expiresAtMessageCount;

  const _LockedWorldBookEntry({
    required this.entry,
    required this.order,
    required this.expiresAtMessageCount,
  });
}
