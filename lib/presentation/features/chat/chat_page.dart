import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:collection/collection.dart';
import 'package:go_router/go_router.dart';
import '../../../core/di/injection.dart';
import '../../../core/localization/app_localizations.dart';
import '../../../core/utils/file_saver/file_saver.dart';
import '../../../data/services/chat_auto_backup_service.dart';
import '../../../data/services/chat_session_export_service.dart';
import '../../../domain/entities/group_chat_control.dart';
import '../../../domain/entities/media_asset.dart';
import '../../../domain/entities/message.dart';
import '../../../domain/entities/story_state.dart';
import '../../../domain/repositories/chat_repository.dart';
import '../../../domain/usecases/build_prompt_preview.dart';
import '../../../domain/usecases/load_character.dart';
import '../../../domain/usecases/manage_chat.dart';
import '../../../domain/usecases/rewrite_chat_message.dart';
import '../../../domain/usecases/stream_chat_message.dart';
import '../../../domain/repositories/story_state_repository.dart';
import '../../../domain/repositories/settings_repository.dart';
import '../../../domain/repositories/world_book_repository.dart';
import '../../common/widgets/desktop_chat_sidebar.dart';
import '../../common/widgets/responsive_layout.dart';
import '../../common/widgets/adaptive_image.dart';
import '../../common/widgets/error_dialog.dart';
import '../../common/utils/chat_display.dart';
import '../home/bloc/home_bloc.dart';
import 'bloc/chat_bloc.dart';
import 'bloc/chat_event.dart';
import 'bloc/chat_state.dart';
import 'widgets/chat_bubble.dart';
import 'widgets/chat_input.dart';
import 'widgets/chat_drawer.dart';

enum _ChatExportFormat {
  playbookJson,
  autoBackupJson,
  sillyTavernJsonl,
  sillyTavernGroup,
}

class ChatPage extends StatefulWidget {
  final String chatId;

  const ChatPage({super.key, required this.chatId});

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _scrollController = ScrollController();

  double _temperature = 0.7;
  int _maxTokens = 1000;
  String? _systemPromptOverride;
  bool _sessionSettingsTouched = false;
  GroupChatControl _groupChatControl = const GroupChatControl();
  String? _lastObservedChatId;
  String? _lastObservedChatTitle;
  String? _lastSyncedGroupControlChatId;
  bool _hasObservedLoadedChat = false;

  void _scrollToBottom() {
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _refreshHomeListWhenTitleChanges(
    BuildContext context,
    ChatLoaded state,
  ) {
    final currentTitle = state.chat.title?.trim();
    final sameChat = _lastObservedChatId == state.chat.id;
    final shouldRefresh =
        (!_hasObservedLoadedChat &&
            currentTitle != null &&
            currentTitle.isNotEmpty) ||
        (_hasObservedLoadedChat &&
            sameChat &&
            _lastObservedChatTitle != currentTitle);

    _lastObservedChatId = state.chat.id;
    _lastObservedChatTitle = currentTitle;
    _hasObservedLoadedChat = true;

    if (shouldRefresh) {
      context.read<HomeBloc>().add(LoadCharacters());
    }
  }

  GroupChatControl _currentGroupChatControl() {
    return _groupChatControl;
  }

  void _syncGroupChatControlFromLoadedState(ChatLoaded state) {
    if (_lastSyncedGroupControlChatId == state.chat.id) return;
    _groupChatControl = state.chat.groupChatControl;
    _lastSyncedGroupControlChatId = state.chat.id;
  }

  Future<void> _exportChatSession(
    BuildContext context,
    ChatLoaded state,
    _ChatExportFormat format,
  ) async {
    final loc = AppLocalizations.of(context)!;
    try {
      final service = ChatSessionExportService(getIt<ChatRepository>());
      final safeTitle = _safeFilePart(chatDisplayTitle(state.chat, loc));
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final content = switch (format) {
        _ChatExportFormat.playbookJson => await service.exportChat(
          state.chat.id,
        ),
        _ChatExportFormat.autoBackupJson => await service.exportAutoBackup(
          state.chat.id,
        ),
        _ChatExportFormat.sillyTavernJsonl =>
          await service.exportSillyTavernJsonl(
            state.chat.id,
            userName: state.username,
            speakerNames: _speakerNamesForExport(state),
          ),
        _ChatExportFormat.sillyTavernGroup =>
          await service.exportSillyTavernGroup(
            state.chat.id,
            speakerNames: _speakerNamesForExport(state),
            groupChatControl: _currentGroupChatControl(),
          ),
      };
      final fileName = switch (format) {
        _ChatExportFormat.playbookJson =>
          'playbook_chat_${safeTitle}_$timestamp.json',
        _ChatExportFormat.autoBackupJson =>
          ChatSessionExportService.autoBackupFileName(
            chatId: state.chat.id,
            title: safeTitle,
          ),
        _ChatExportFormat.sillyTavernJsonl =>
          'sillytavern_chat_${safeTitle}_$timestamp.jsonl',
        _ChatExportFormat.sillyTavernGroup =>
          'sillytavern_group_${safeTitle}_$timestamp.json',
      };
      await saveFileContent(
        content,
        fileName,
        mimeType: switch (format) {
          _ChatExportFormat.sillyTavernJsonl => 'application/x-jsonlines',
          _ChatExportFormat.playbookJson ||
          _ChatExportFormat.autoBackupJson ||
          _ChatExportFormat.sillyTavernGroup => 'application/json',
        },
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(loc.get('exportChatSessionSuccess'))),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${loc.get('exportChatSessionFailed')}: $e')),
      );
    }
  }

  Map<String, String> _speakerNamesForExport(ChatLoaded state) {
    return {
      for (final character in state.allAvailableCharacters)
        character.id: character.name,
      for (final persona in state.personas)
        'persona:${persona.id}': persona.name,
      'dm': 'DM',
    };
  }

  Widget _buildExportMenu(BuildContext context, ChatLoaded state) {
    final loc = AppLocalizations.of(context)!;
    return PopupMenuButton<_ChatExportFormat>(
      icon: const Icon(Icons.download_outlined),
      tooltip: loc.get('exportChatSession'),
      onSelected: (format) => _exportChatSession(context, state, format),
      itemBuilder: (context) => [
        PopupMenuItem(
          value: _ChatExportFormat.playbookJson,
          child: Text(loc.get('exportChatSession')),
        ),
        PopupMenuItem(
          value: _ChatExportFormat.autoBackupJson,
          child: Text(loc.get('exportChatAutoBackup')),
        ),
        PopupMenuItem(
          value: _ChatExportFormat.sillyTavernJsonl,
          child: Text(loc.get('exportSillyTavernJsonl')),
        ),
        PopupMenuItem(
          value: _ChatExportFormat.sillyTavernGroup,
          child: Text(loc.get('exportSillyTavernGroup')),
        ),
      ],
    );
  }

  void _showChatStatsDialog(BuildContext context, ChatLoaded state) {
    final loc = AppLocalizations.of(context)!;
    final statsFuture = ChatSessionExportService(
      getIt<ChatRepository>(),
    ).calculateStats(state.chat.id);

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(loc.get('chatStats')),
          content: SizedBox(
            width: 520,
            child: FutureBuilder<ChatSessionStats>(
              future: statsFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const SizedBox(
                    height: 160,
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (snapshot.hasError || snapshot.data == null) {
                  return Text(loc.get('chatStatsFailed'));
                }
                return _buildChatStatsContent(context, snapshot.data!);
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(loc.get('close')),
            ),
          ],
        );
      },
    );
  }

  Widget _buildChatStatsContent(BuildContext context, ChatSessionStats stats) {
    final loc = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final recentTurns = stats.turns.reversed.take(6).toList().reversed.toList();

    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 420),
      child: ListView(
        shrinkWrap: true,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Chip(
                label: Text(
                  loc
                      .get('chatStatsMessages')
                      .replaceAll('{count}', '${stats.messageCount}'),
                ),
              ),
              Chip(
                label: Text(
                  loc
                      .get('chatStatsTokens')
                      .replaceAll('{count}', '${stats.totalTokens}'),
                ),
              ),
              Chip(
                label: Text(
                  loc
                      .get('chatStatsTurns')
                      .replaceAll('{count}', '${stats.turns.length}'),
                ),
              ),
              Chip(
                label: Text(
                  loc
                      .get('chatStatsBranches')
                      .replaceAll('{count}', '${stats.branchCandidateCount}'),
                ),
              ),
              Chip(
                label: Text(
                  loc
                      .get('chatStatsAttachments')
                      .replaceAll('{count}', '${stats.attachmentCount}'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            loc
                .get('chatStatsRoles')
                .replaceAll('{user}', '${stats.userMessageCount}')
                .replaceAll('{assistant}', '${stats.assistantMessageCount}')
                .replaceAll('{system}', '${stats.systemMessageCount}'),
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 6),
          Text(
            loc
                .get('chatStatsTokenRoles')
                .replaceAll('{user}', '${stats.userTokens}')
                .replaceAll('{assistant}', '${stats.assistantTokens}')
                .replaceAll('{system}', '${stats.systemTokens}'),
            style: theme.textTheme.bodyMedium,
          ),
          if (recentTurns.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              loc.get('chatStatsRecentTurns'),
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            ...recentTurns.map((turn) {
              final index = stats.turns.indexOf(turn) + 1;
              return ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  loc
                      .get('chatStatsTurnLine')
                      .replaceAll('{index}', '$index')
                      .replaceAll('{total}', '${turn.totalTokens}'),
                ),
                subtitle: Text(
                  loc
                      .get('chatStatsTurnDetail')
                      .replaceAll('{user}', '${turn.userTokens}')
                      .replaceAll('{assistant}', '${turn.assistantTokens}')
                      .replaceAll(
                        '{messages}',
                        '${turn.assistantMessageIds.length}',
                      ),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  String _safeFilePart(String value) {
    final cleaned = value
        .replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_')
        .replaceAll(RegExp(r'\s+'), '_')
        .trim();
    if (cleaned.isEmpty) return 'session';
    return cleaned.length > 48 ? cleaned.substring(0, 48) : cleaned;
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    return BlocProvider(
      create: (context) => ChatBloc(
        loadCharacter: getIt<LoadCharacter>(),
        manageChat: getIt<ManageChat>(),
        storyStateRepository: getIt<StoryStateRepository>(),
        settingsRepository: getIt<SettingsRepository>(),
        worldBookRepository: getIt<WorldBookRepository>(),
        rewriteChatMessage: getIt<RewriteChatMessage>(),
        streamChatMessage: getIt<StreamChatMessage>(),
        chatAutoBackupService: ChatAutoBackupService(
          ChatSessionExportService(getIt<ChatRepository>()),
        ),
      )..add(LoadChat(chatId: widget.chatId)),
      child: BlocConsumer<ChatBloc, ChatState>(
        listener: (context, state) {
          if (state is ChatLoaded) {
            _syncGroupChatControlFromLoadedState(state);
            _refreshHomeListWhenTitleChanges(context, state);
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => _scrollToBottom(),
            );
            if (state.generationError != null) {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text(state.generationError!)));
            }
          } else if (state is ChatError) {
            ErrorDialog.show(
              context,
              title: loc.get('generationFailed'),
              message: state.message,
              onRetry: () {
                context.read<ChatBloc>().add(LoadChat(chatId: widget.chatId));
              },
            );
          }
        },
        builder: (context, state) {
          return ResponsiveLayout(
            mobileBody: _buildMobileBody(context, state),
            desktopBody: _buildDesktopBody(context, state),
          );
        },
      ),
    );
  }

  Widget _buildMobileBody(BuildContext context, ChatState state) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;

    if (state is ChatLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (state is ChatError) {
      return Scaffold(
        appBar: AppBar(title: Text(loc.get('error'))),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Text(
              state.message,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        ),
      );
    }

    if (state is ChatLoaded) {
      _syncGroupChatControlFromLoadedState(state);
      final messages = state.messages;

      return Scaffold(
        appBar: AppBar(
          title: _buildAppBarTitle(context, state),
          actions: [
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: loc.get('renameChat'),
              onPressed: () => _showRenameChatDialog(context, state),
            ),
            IconButton(
              icon: const Icon(Icons.manage_search_outlined),
              tooltip: loc.get('promptPreview'),
              onPressed: () => _showPromptPreviewDialog(context, state),
            ),
            IconButton(
              icon: const Icon(Icons.query_stats_outlined),
              tooltip: loc.get('chatStats'),
              onPressed: () => _showChatStatsDialog(context, state),
            ),
            _buildExportMenu(context, state),
            IconButton(
              icon: const Icon(Icons.psychology),
              tooltip: loc.get('aiWorldSettingsExtractor'),
              onPressed: () => context.go('/extractor?chatId=${widget.chatId}'),
            ),
            Builder(
              builder: (context) => IconButton(
                icon: const Icon(Icons.tune),
                tooltip: loc.get('chatSettings'),
                onPressed: () => Scaffold.of(context).openEndDrawer(),
              ),
            ),
          ],
        ),
        endDrawer: ChatDrawer(
          initialTemperature: _temperature,
          initialMaxTokens: _maxTokens,
          initialSystemPrompt: _systemPromptOverride,
          onSettingsChanged: (temp, maxT, prompt) {
            setState(() {
              _sessionSettingsTouched = true;
              _temperature = temp;
              _maxTokens = maxT;
              _systemPromptOverride = prompt;
            });
          },
          mediaAssets: state.mediaAssets,
          selectedBackgroundAssetId: state.backgroundAssetId,
          onBackgroundAssetChanged: (assetId) {
            context.read<ChatBloc>().add(UpdateChatBackgroundAsset(assetId));
          },
          selectedSpriteAssetIdsByCharacterId:
              state.spriteAssetIdsByCharacterId,
          onSpriteAssetChanged: (characterId, assetId) {
            context.read<ChatBloc>().add(
              UpdateChatSpriteAsset(characterId: characterId, assetId: assetId),
            );
          },
          selectedCharacterIds: state.chat.characterIds,
          allAvailableCharacters: state.allAvailableCharacters,
          onCharactersChanged: (newIds) {
            context.read<ChatBloc>().add(UpdateChatCharacters(newIds));
          },
          initialGroupChatControl: _groupChatControl,
          onGroupChatControlChanged: (control) {
            setState(() {
              _groupChatControl = control;
            });
            context.read<ChatBloc>().add(UpdateChatGroupControl(control));
          },
          selectedWorldBookIds: state.chat.worldBookIds,
          allAvailableWorldBooks: state.allAvailableWorldBooks,
          onWorldBooksChanged: (newIds) {
            context.read<ChatBloc>().add(UpdateChatWorldBooks(newIds));
          },
          storyStates: state.storyStates,
          onAddStoryState: (category, content) {
            context.read<ChatBloc>().add(
              AddStoryState(category: category, content: content),
            );
          },
          onUpdateStoryState: (storyState) {
            context.read<ChatBloc>().add(UpdateStoryStateEvent(storyState));
          },
          onDeleteStoryState: (id) {
            context.read<ChatBloc>().add(DeleteStoryStateEvent(id));
          },
        ),
        body: _buildChatBody(context, state, messages),
      );
    }

    return Scaffold(body: Center(child: Text(loc.get('loading'))));
  }

  Widget _buildDesktopBody(BuildContext context, ChatState state) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;

    if (state is ChatLoading) {
      return Row(
        children: [
          DesktopChatSidebar(selectedChatId: widget.chatId),
          const Expanded(child: Center(child: CircularProgressIndicator())),
        ],
      );
    }

    if (state is ChatError) {
      return Row(
        children: [
          DesktopChatSidebar(selectedChatId: widget.chatId),
          Expanded(
            child: Scaffold(
              appBar: AppBar(title: Text(loc.get('error'))),
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Text(
                    state.message,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    if (state is ChatLoaded) {
      _syncGroupChatControlFromLoadedState(state);
      final messages = state.messages;

      return Row(
        children: [
          DesktopChatSidebar(selectedChatId: widget.chatId),
          Expanded(
            child: Scaffold(
              appBar: AppBar(
                title: _buildAppBarTitle(context, state),
                actions: [
                  IconButton(
                    icon: const Icon(Icons.edit_outlined),
                    tooltip: loc.get('renameChat'),
                    onPressed: () => _showRenameChatDialog(context, state),
                  ),
                  IconButton(
                    icon: const Icon(Icons.manage_search_outlined),
                    tooltip: loc.get('promptPreview'),
                    onPressed: () => _showPromptPreviewDialog(context, state),
                  ),
                  IconButton(
                    icon: const Icon(Icons.query_stats_outlined),
                    tooltip: loc.get('chatStats'),
                    onPressed: () => _showChatStatsDialog(context, state),
                  ),
                  _buildExportMenu(context, state),
                  IconButton(
                    icon: const Icon(Icons.psychology),
                    tooltip: loc.get('aiWorldSettingsExtractor'),
                    onPressed: () =>
                        context.go('/extractor?chatId=${widget.chatId}'),
                  ),
                  Builder(
                    builder: (context) => IconButton(
                      icon: const Icon(Icons.tune),
                      tooltip: loc.get('chatSettings'),
                      onPressed: () => Scaffold.of(context).openEndDrawer(),
                    ),
                  ),
                ],
              ),
              endDrawer: ChatDrawer(
                initialTemperature: _temperature,
                initialMaxTokens: _maxTokens,
                initialSystemPrompt: _systemPromptOverride,
                onSettingsChanged: (temp, maxT, prompt) {
                  setState(() {
                    _sessionSettingsTouched = true;
                    _temperature = temp;
                    _maxTokens = maxT;
                    _systemPromptOverride = prompt;
                  });
                },
                mediaAssets: state.mediaAssets,
                selectedBackgroundAssetId: state.backgroundAssetId,
                onBackgroundAssetChanged: (assetId) {
                  context.read<ChatBloc>().add(
                    UpdateChatBackgroundAsset(assetId),
                  );
                },
                selectedSpriteAssetIdsByCharacterId:
                    state.spriteAssetIdsByCharacterId,
                onSpriteAssetChanged: (characterId, assetId) {
                  context.read<ChatBloc>().add(
                    UpdateChatSpriteAsset(
                      characterId: characterId,
                      assetId: assetId,
                    ),
                  );
                },
                selectedCharacterIds: state.chat.characterIds,
                allAvailableCharacters: state.allAvailableCharacters,
                onCharactersChanged: (newIds) {
                  context.read<ChatBloc>().add(UpdateChatCharacters(newIds));
                },
                initialGroupChatControl: _groupChatControl,
                onGroupChatControlChanged: (control) {
                  setState(() {
                    _groupChatControl = control;
                  });
                  context.read<ChatBloc>().add(UpdateChatGroupControl(control));
                },
                selectedWorldBookIds: state.chat.worldBookIds,
                allAvailableWorldBooks: state.allAvailableWorldBooks,
                onWorldBooksChanged: (newIds) {
                  context.read<ChatBloc>().add(UpdateChatWorldBooks(newIds));
                },
                storyStates: state.storyStates,
                onAddStoryState: (category, content) {
                  context.read<ChatBloc>().add(
                    AddStoryState(category: category, content: content),
                  );
                },
                onUpdateStoryState: (storyState) {
                  context.read<ChatBloc>().add(
                    UpdateStoryStateEvent(storyState),
                  );
                },
                onDeleteStoryState: (id) {
                  context.read<ChatBloc>().add(DeleteStoryStateEvent(id));
                },
              ),
              body: _buildChatBody(context, state, messages),
            ),
          ),
        ],
      );
    }

    return Row(
      children: [
        DesktopChatSidebar(selectedChatId: widget.chatId),
        Expanded(child: Center(child: Text(loc.get('loading')))),
      ],
    );
  }

  Widget _buildChatBody(
    BuildContext context,
    ChatLoaded state,
    List<Message> messages,
  ) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;
    final backgroundAsset = state.mediaAssets.firstWhereOrNull(
      (asset) =>
          asset.type == MediaAssetType.background &&
          asset.id == state.backgroundAssetId,
    );
    final backgroundProvider = backgroundAsset == null
        ? null
        : adaptiveImageProvider(backgroundAsset.dataUri);

    return Stack(
      children: [
        if (backgroundProvider != null) ...[
          Positioned.fill(
            child: Image(image: backgroundProvider, fit: BoxFit.cover),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: theme.colorScheme.surface.withValues(alpha: 0.70),
              ),
            ),
          ),
        ],
        Column(
          children: [
            Expanded(
              child: messages.isEmpty
                  ? Center(
                      child: Text(
                        loc.get('startChatting'),
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      itemCount: messages.length,
                      itemBuilder: (context, index) {
                        final msg = messages[index];
                        return _buildChatBubble(context, state, msg);
                      },
                    ),
            ),
            _buildDirectorControls(context, state),
            ChatInput(
              isSending: state.isSending,
              chatCharacters: state.characters,
              allAvailableCharacters: state.allAvailableCharacters,
              personas: state.personas,
              quickReplies: state.quickReplies,
              mediaAssets: state.mediaAssets,
              defaultPersonaId: state.defaultPersonaId,
              username: state.username,
              onSend: (text, attachments, senderId) {
                context.read<ChatBloc>().add(
                  SendChatMessage(
                    text,
                    attachments: attachments.isEmpty ? null : attachments,
                    senderId: senderId,
                    temperature: _sessionSettingsTouched ? _temperature : null,
                    maxTokens: _sessionSettingsTouched ? _maxTokens : null,
                    systemPromptOverride: _sessionSettingsTouched
                        ? _systemPromptOverride
                        : null,
                    groupChatControl: _currentGroupChatControl(),
                  ),
                );
              },
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildAppBarTitle(BuildContext context, ChatLoaded state) {
    final loc = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final title = chatDisplayTitle(state.chat, loc);
    final participantSummary = _participantSummary(context, state);
    final participantTooltip = _participantTooltip(context, state);

    return Tooltip(
      message: participantTooltip,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 2),
          Row(
            children: [
              Icon(
                Icons.people_alt_outlined,
                size: 13,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  participantSummary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _participantSummary(BuildContext context, ChatLoaded state) {
    final loc = AppLocalizations.of(context)!;
    final names = state.characters
        .map((character) => character.name.trim())
        .where((name) => name.isNotEmpty)
        .toList();
    if (names.isEmpty) {
      return loc.get('noParticipants');
    }

    final separator = loc.locale.languageCode == 'zh' ? '、' : ', ';
    final visibleNames = names.take(2).join(separator);
    if (names.length <= 2) {
      return loc
          .get('chatParticipantNames')
          .replaceAll('{names}', visibleNames);
    }

    return loc
        .get('chatParticipantNamesMore')
        .replaceAll('{names}', visibleNames)
        .replaceAll('{count}', '${names.length - 2}');
  }

  String _participantTooltip(BuildContext context, ChatLoaded state) {
    final loc = AppLocalizations.of(context)!;
    final names = state.characters
        .map((character) => character.name.trim())
        .where((name) => name.isNotEmpty)
        .toList();
    if (names.isEmpty) {
      return loc.get('noParticipants');
    }

    final separator = loc.locale.languageCode == 'zh' ? '、' : ', ';
    return loc
        .get('chatParticipantsTooltip')
        .replaceAll('{names}', names.join(separator));
  }

  Widget _buildDirectorControls(BuildContext context, ChatLoaded state) {
    final loc = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          top: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            ActionChip(
              avatar: const Icon(Icons.record_voice_over_outlined, size: 16),
              label: Text(loc.get('directorCharacterReply')),
              onPressed: state.isSending
                  ? null
                  : () => _showCharacterDirectorDialog(context, state),
            ),
            const SizedBox(width: 8),
            ActionChip(
              avatar: const Icon(Icons.theater_comedy_outlined, size: 16),
              label: Text(loc.get('directorNarrateOnly')),
              onPressed: state.isSending
                  ? null
                  : () => _sendDirectorCommand(
                      context,
                      loc.get('directorNarrateOnlyPrompt'),
                    ),
            ),
            const SizedBox(width: 8),
            ActionChip(
              avatar: const Icon(Icons.playlist_add_outlined, size: 16),
              label: Text(loc.get('directorContinue')),
              onPressed: state.isSending
                  ? null
                  : () => _sendDirectorCommand(
                      context,
                      loc.get('directorContinuePrompt'),
                    ),
            ),
            const SizedBox(width: 8),
            ActionChip(
              avatar: const Icon(Icons.compress_outlined, size: 16),
              label: Text(loc.get('directorRestrained')),
              onPressed: state.isSending
                  ? null
                  : () => _sendDirectorCommand(
                      context,
                      loc.get('directorRestrainedPrompt'),
                    ),
            ),
            const SizedBox(width: 8),
            ActionChip(
              avatar: const Icon(Icons.auto_awesome_outlined, size: 16),
              label: Text(loc.get('directorDramatic')),
              onPressed: state.isSending
                  ? null
                  : () => _sendDirectorCommand(
                      context,
                      loc.get('directorDramaticPrompt'),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  void _sendDirectorCommand(BuildContext context, String command) {
    context.read<ChatBloc>().add(
      SendChatMessage(
        command,
        temperature: _sessionSettingsTouched ? _temperature : null,
        maxTokens: _sessionSettingsTouched ? _maxTokens : null,
        systemPromptOverride: _sessionSettingsTouched
            ? _systemPromptOverride
            : null,
        groupChatControl: _currentGroupChatControl(),
      ),
    );
  }

  void _showCharacterDirectorDialog(BuildContext context, ChatLoaded state) {
    final loc = AppLocalizations.of(context)!;
    final characters = state.characters;
    if (characters.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(loc.get('noParticipants'))));
      return;
    }

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(loc.get('directorCharacterReply')),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: characters.length,
              itemBuilder: (context, index) {
                final character = characters[index];
                return ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: Text(character.name),
                  subtitle: Text(
                    character.description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () {
                    Navigator.pop(dialogContext);
                    _sendDirectorCommand(
                      context,
                      loc
                          .get('directorCharacterReplyPrompt')
                          .replaceAll('{name}', character.name),
                    );
                  },
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(loc.get('cancel')),
            ),
          ],
        );
      },
    );
  }

  void _showPromptPreviewDialog(BuildContext context, ChatLoaded state) {
    final loc = AppLocalizations.of(context)!;
    final previewFuture = getIt<BuildPromptPreview>()(
      chat: state.chat,
      characters: state.characters,
      allAvailableCharacters: state.allAvailableCharacters,
      messages: state.messages,
      temperature: _sessionSettingsTouched ? _temperature : null,
      maxTokens: _sessionSettingsTouched ? _maxTokens : null,
      systemPromptOverride: _sessionSettingsTouched
          ? _systemPromptOverride
          : null,
      groupChatControl: _currentGroupChatControl(),
    );

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(loc.get('promptPreview')),
          content: SizedBox(
            width: 720,
            child: FutureBuilder(
              future: previewFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const SizedBox(
                    height: 180,
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                final result = snapshot.data;
                if (result == null) {
                  return Text(loc.get('promptPreviewFailed'));
                }

                return result.fold(
                  (failure) => Text(failure.message),
                  (preview) => _buildPromptPreviewContent(context, preview),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(loc.get('close')),
            ),
          ],
        );
      },
    );
  }

  Widget _buildPromptPreviewContent(
    BuildContext context,
    PromptPreview preview,
  ) {
    final loc = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 560),
      child: ListView(
        shrinkWrap: true,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Chip(label: Text(preview.config.model)),
              Chip(label: Text(preview.promptPreset.name)),
              Chip(
                label: Text(
                  loc
                      .get('promptPreviewTemperature')
                      .replaceAll(
                        '{value}',
                        preview.config.temperature.toStringAsFixed(1),
                      ),
                ),
              ),
              Chip(
                label: Text(
                  loc
                      .get('promptPreviewTokens')
                      .replaceAll('{count}', '${preview.estimatedTokens}'),
                ),
              ),
              Chip(
                label: Text(
                  loc
                      .get('promptPreviewTokenizerProfile')
                      .replaceAll('{profile}', preview.tokenizerProfileLabel),
                ),
              ),
              ...preview.comparisonEstimates.map(
                (estimate) => Chip(
                  label: Text(
                    loc
                        .get('promptPreviewTokenizerEstimate')
                        .replaceAll('{profile}', estimate.label)
                        .replaceAll('{count}', '${estimate.tokens}'),
                  ),
                ),
              ),
              if (preview.config.stopStrings.isNotEmpty)
                Chip(
                  label: Text(
                    loc
                        .get('promptPreviewStopStrings')
                        .replaceAll(
                          '{count}',
                          '${preview.config.stopStrings.length}',
                        ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          ...preview.sections.map((section) {
            final title = _promptSectionTitle(context, section.id);
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ExpansionTile(
                initiallyExpanded: section.id == 'system',
                title: Text(title),
                subtitle: Text(
                  '${loc.get('promptPreviewRole').replaceAll('{role}', section.role)} · '
                  '${loc.get('promptPreviewSource').replaceAll('{source}', _promptSourceLabel(context, section.source))} · '
                  '${loc.get('promptPreviewTokens').replaceAll('{count}', '${section.estimatedTokens}')}',
                ),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SelectableText(
                      section.content,
                      style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  String _promptSectionTitle(BuildContext context, String id) {
    final loc = AppLocalizations.of(context)!;
    return switch (id) {
      'system' => loc.get('promptSectionSystem'),
      'summary' => loc.get('promptSectionSummary'),
      'world_context' => loc.get('promptSectionWorld'),
      'story_states_context' => loc.get('promptSectionStoryStates'),
      _ => loc.get('promptSectionRecentMessage'),
    };
  }

  String _promptSourceLabel(BuildContext context, String source) {
    final loc = AppLocalizations.of(context)!;
    return switch (source) {
      'prompt_preset' => loc.get('promptSourcePreset'),
      'chat_summary' => loc.get('promptSourceSummary'),
      'story_states' => loc.get('promptSourceStoryStates'),
      'world_books' => loc.get('promptSourceWorldBooks'),
      'conversation_history' => loc.get('promptSourceHistory'),
      _ => source,
    };
  }

  void _showRenameChatDialog(BuildContext context, ChatLoaded state) {
    final loc = AppLocalizations.of(context)!;
    final existingTitle = state.chat.title?.trim();
    final titleController = TextEditingController(
      text: existingTitle != null && existingTitle.isNotEmpty
          ? existingTitle
          : '',
    );

    void saveTitle(BuildContext dialogContext) {
      final title = titleController.text.trim();
      if (title.isEmpty) {
        return;
      }
      context.read<ChatBloc>().add(UpdateChatTitle(title));
      Navigator.pop(dialogContext);
    }

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(loc.get('renameChat')),
          content: TextField(
            controller: titleController,
            autofocus: true,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              labelText: loc.get('chatTitleLabel'),
              hintText: loc.get('chatTitleHint'),
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (_) => saveTitle(dialogContext),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(loc.get('cancel')),
            ),
            FilledButton(
              onPressed: () => saveTitle(dialogContext),
              child: Text(loc.get('save')),
            ),
          ],
        );
      },
    ).whenComplete(titleController.dispose);
  }

  void _showExtractToWorldBookDialog(
    BuildContext context,
    ChatLoaded state,
    String text,
  ) {
    final nameController = TextEditingController(
      text: text.length > 20 ? '${text.substring(0, 17)}...' : text,
    );
    final keywordsController = TextEditingController();
    final contentController = TextEditingController(text: text);
    String category = 'general';
    String? selectedWbId = state.worldBooks.isNotEmpty
        ? state.worldBooks.first.id
        : null;

    showDialog(
      context: context,
      builder: (dialogCtx) {
        final loc = AppLocalizations.of(dialogCtx)!;
        return AlertDialog(
          title: Text(loc.get('extractToWorldBook')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  decoration: InputDecoration(labelText: loc.get('entryName')),
                ),
                TextField(
                  controller: keywordsController,
                  decoration: InputDecoration(
                    labelText: loc.get('triggerKeywordsComma'),
                  ),
                ),
                TextField(
                  controller: contentController,
                  maxLines: 5,
                  decoration: InputDecoration(
                    labelText: loc.get('settingContent'),
                  ),
                ),
                DropdownButtonFormField<String>(
                  initialValue: category,
                  decoration: InputDecoration(labelText: loc.get('category')),
                  items: [
                    DropdownMenuItem(
                      value: 'general',
                      child: Text(loc.get('categoryGeneral')),
                    ),
                    DropdownMenuItem(
                      value: 'character',
                      child: Text(loc.get('storyStateCharacter')),
                    ),
                    DropdownMenuItem(
                      value: 'location',
                      child: Text(loc.get('storyStateLocation')),
                    ),
                    DropdownMenuItem(
                      value: 'event',
                      child: Text(loc.get('storyStateEvent')),
                    ),
                  ],
                  onChanged: (val) {
                    if (val != null) category = val;
                  },
                ),
                if (state.worldBooks.isNotEmpty)
                  DropdownButtonFormField<String>(
                    initialValue: selectedWbId,
                    decoration: InputDecoration(
                      labelText: loc.get('selectWorldBookField'),
                    ),
                    items: state.worldBooks.map((wb) {
                      return DropdownMenuItem(
                        value: wb.id,
                        child: Text(wb.name),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) selectedWbId = val;
                    },
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(top: 8.0),
                    child: Text(
                      loc.get('noWorldBookAutoCreate'),
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx),
              child: Text(loc.get('cancel')),
            ),
            ElevatedButton(
              onPressed: () {
                final entryName = nameController.text.trim();
                final entryContent = contentController.text.trim();
                final kwList = keywordsController.text
                    .split(',')
                    .map((k) => k.trim())
                    .where((k) => k.isNotEmpty)
                    .toList();

                if (entryName.isEmpty || entryContent.isEmpty) {
                  return;
                }

                Navigator.pop(dialogCtx);

                context.read<ChatBloc>().add(
                  ImportExtractedEntities(
                    characters: const [],
                    entries: [
                      {
                        'name': entryName,
                        'keywords': kwList,
                        'content': entryContent,
                        'category': category,
                        'priority': 0,
                      },
                    ],
                  ),
                );

                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(loc.get('extractToWorldBookSuccess'))),
                );
              },
              child: Text(loc.get('save')),
            ),
          ],
        );
      },
    );
  }

  Widget _buildChatBubble(BuildContext context, ChatLoaded state, Message msg) {
    final parentId = msg.parentId;
    int branchCount = 1;
    int currentBranchIndex = 0;
    if (parentId != null) {
      final siblings = state.branches[parentId] ?? [];
      branchCount = siblings.length;
      currentBranchIndex = siblings.indexWhere((m) => m.id == msg.id);
      if (currentBranchIndex == -1) currentBranchIndex = 0;
    }

    final senderChar =
        state.characters.firstWhereOrNull((c) => c.id == msg.senderId) ??
        (state.characters.isNotEmpty ? state.characters.first : null);
    final charName = senderChar?.name ?? 'Assistant';
    final charAvatar = senderChar?.avatarPath;
    final spriteAssetId =
        msg.role == MessageRole.assistant && senderChar != null
        ? state.spriteAssetIdsByCharacterId[senderChar.id]
        : null;
    final characterSprite = state.mediaAssets
        .firstWhereOrNull(
          (asset) =>
              asset.type == MediaAssetType.sprite && asset.id == spriteAssetId,
        )
        ?.dataUri;

    return ChatBubble(
      message: msg,
      characterName: charName,
      characterAvatar: charAvatar,
      characterSprite: characterSprite,
      branchCount: branchCount,
      currentBranchIndex: currentBranchIndex,
      availableCharacters: state.allAvailableCharacters,
      username: state.username,
      onPreviousBranch: () {
        context.read<ChatBloc>().add(
          SwitchToSiblingBranch(msg.id, next: false),
        );
      },
      onNextBranch: () {
        context.read<ChatBloc>().add(SwitchToSiblingBranch(msg.id, next: true));
      },
      onToggleCanon: () {
        context.read<ChatBloc>().add(
          ToggleMessageCanon(messageId: msg.id, isCanon: !msg.isCanon),
        );
      },
      onDeleteMessage: () => _confirmDeleteMessage(context, msg),
      onContinueFromHere: () {
        context.read<ChatBloc>().add(SwitchChatBranch(msg.id));
      },
      onRegenerateReply: () {
        context.read<ChatBloc>().add(
          RegenerateAssistantReply(
            msg.id,
            temperature: _sessionSettingsTouched ? _temperature : null,
            maxTokens: _sessionSettingsTouched ? _maxTokens : null,
            systemPromptOverride: _sessionSettingsTouched
                ? _systemPromptOverride
                : null,
            groupChatControl: _currentGroupChatControl(),
          ),
        );
      },
      onCompareBranches: parentId == null || branchCount <= 1
          ? null
          : () => _showBranchCompareDialog(context, state, parentId),
      onSuggestMemory: msg.content.trim().isEmpty
          ? null
          : () => _showMemorySuggestionDialog(context, state, msg),
      onDeleteDescendants: (state.branches[msg.id] ?? const []).isEmpty
          ? null
          : () => _confirmDeleteDescendants(context, msg),
      onEditMessage: (newContent) {
        context.read<ChatBloc>().add(
          EditMessage(messageId: msg.id, newContent: newContent),
        );
      },
      onRewrite: (selectedText, instruction, senderId) {
        context.read<ChatBloc>().add(
          RewriteMessage(
            messageId: msg.id,
            selectedText: selectedText,
            instruction: instruction,
            senderId: senderId,
          ),
        );
      },
      onExtractToWorldBook: (selectedText) {
        _showExtractToWorldBookDialog(context, state, selectedText);
      },
    );
  }

  void _showBranchCompareDialog(
    BuildContext context,
    ChatLoaded state,
    String parentId,
  ) {
    final loc = AppLocalizations.of(context)!;
    final siblings = state.branches[parentId] ?? const <Message>[];
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(loc.get('compareBranches')),
          content: SizedBox(
            width: 720,
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: siblings.length,
              itemBuilder: (context, index) {
                final sibling = siblings[index];
                final isCurrent = state.messages.any(
                  (message) => message.id == sibling.id,
                );
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              loc
                                  .get('branchNumber')
                                  .replaceAll('{index}', '${index + 1}'),
                            ),
                            const SizedBox(width: 8),
                            if (isCurrent)
                              Chip(
                                label: Text(loc.get('currentBranch')),
                                visualDensity: VisualDensity.compact,
                              ),
                            if (sibling.isCanon)
                              Chip(
                                label: Text(loc.get('mainlineBranch')),
                                visualDensity: VisualDensity.compact,
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        SelectableText(sibling.content, maxLines: 8),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            TextButton.icon(
                              onPressed: () {
                                Navigator.pop(dialogContext);
                                context.read<ChatBloc>().add(
                                  SwitchChatBranch(sibling.id),
                                );
                              },
                              icon: const Icon(Icons.alt_route, size: 16),
                              label: Text(loc.get('switchToBranch')),
                            ),
                            TextButton.icon(
                              onPressed: () {
                                context.read<ChatBloc>().add(
                                  ToggleMessageCanon(
                                    messageId: sibling.id,
                                    isCanon: true,
                                  ),
                                );
                              },
                              icon: const Icon(
                                Icons.push_pin_outlined,
                                size: 16,
                              ),
                              label: Text(loc.get('pinMainline')),
                            ),
                            TextButton.icon(
                              onPressed: siblings.length <= 1
                                  ? null
                                  : () {
                                      Navigator.pop(dialogContext);
                                      context.read<ChatBloc>().add(
                                        DeleteMessage(sibling.id),
                                      );
                                    },
                              icon: const Icon(Icons.delete_outline, size: 16),
                              label: Text(loc.get('delete')),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(loc.get('close')),
            ),
          ],
        );
      },
    );
  }

  void _showMemorySuggestionDialog(
    BuildContext context,
    ChatLoaded state,
    Message message,
  ) {
    final loc = AppLocalizations.of(context)!;
    final suggestions = _memorySuggestionsFor(message.content);
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(loc.get('memorySuggestions')),
          content: SizedBox(
            width: 640,
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: suggestions.length,
              itemBuilder: (context, index) {
                final suggestion = suggestions[index];
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SelectableText(suggestion),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            FilledButton.tonalIcon(
                              onPressed: () {
                                context.read<ChatBloc>().add(
                                  AddStoryState(
                                    category: StoryStateCategory.event,
                                    content: suggestion,
                                  ),
                                );
                                Navigator.pop(dialogContext);
                              },
                              icon: const Icon(
                                Icons.timeline_outlined,
                                size: 16,
                              ),
                              label: Text(loc.get('saveAsStoryState')),
                            ),
                            FilledButton.tonalIcon(
                              onPressed: () {
                                context.read<ChatBloc>().add(
                                  ImportExtractedEntities(
                                    characters: const [],
                                    entries: [
                                      {
                                        'name': _memoryTitle(suggestion),
                                        'keywords': _memoryKeywords(suggestion),
                                        'content': suggestion,
                                        'category': 'general',
                                        'priority': 10,
                                      },
                                    ],
                                  ),
                                );
                                Navigator.pop(dialogContext);
                              },
                              icon: const Icon(
                                Icons.menu_book_outlined,
                                size: 16,
                              ),
                              label: Text(loc.get('saveToWorldBook')),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(loc.get('cancel')),
            ),
          ],
        );
      },
    );
  }

  List<String> _memorySuggestionsFor(String content) {
    final cleaned = content
        .replaceAll(RegExp(r'^\[[^\]]+\]:\s*', multiLine: true), '')
        .replaceAll(RegExp(r'[*_`>#-]+'), '')
        .replaceAll('\n', '。')
        .trim();
    final pieces = cleaned
        .split(RegExp(r'[。！？!?；;]\s*'))
        .map((piece) => piece.trim())
        .where((piece) => piece.length >= 12)
        .map(
          (piece) =>
              piece.length > 180 ? '${piece.substring(0, 177)}...' : piece,
        )
        .toList();
    if (pieces.isEmpty && cleaned.isNotEmpty) {
      return [
        cleaned.length > 180 ? '${cleaned.substring(0, 177)}...' : cleaned,
      ];
    }
    return pieces.take(5).toList();
  }

  String _memoryTitle(String text) {
    final compact = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (compact.length <= 18) return compact;
    return '${compact.substring(0, 18)}...';
  }

  List<String> _memoryKeywords(String text) {
    final matches = RegExp(r'[A-Za-z0-9_\u4e00-\u9fa5]{2,}').allMatches(text);
    final keywords = <String>[];
    for (final match in matches) {
      final keyword = match.group(0)!.trim();
      if (keyword.length > 18) continue;
      if (keywords.contains(keyword)) continue;
      keywords.add(keyword);
      if (keywords.length >= 4) break;
    }
    return keywords.isEmpty ? [_memoryTitle(text)] : keywords;
  }

  void _confirmDeleteMessage(BuildContext context, Message message) {
    final loc = AppLocalizations.of(context)!;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(loc.get('deleteMessage')),
        content: Text(loc.get('confirmDeleteMessage')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(loc.get('cancel')),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              context.read<ChatBloc>().add(DeleteMessage(message.id));
            },
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: Text(loc.get('delete')),
          ),
        ],
      ),
    );
  }

  void _confirmDeleteDescendants(BuildContext context, Message message) {
    final loc = AppLocalizations.of(context)!;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(loc.get('deleteFollowingBranches')),
        content: Text(loc.get('confirmDeleteDescendants')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(loc.get('cancel')),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              context.read<ChatBloc>().add(
                DeleteMessageDescendants(message.id),
              );
            },
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: Text(loc.get('delete')),
          ),
        ],
      ),
    );
  }
}
