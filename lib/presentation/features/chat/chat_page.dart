import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:collection/collection.dart';
import 'package:go_router/go_router.dart';
import '../../../core/di/injection.dart';
import '../../../core/localization/app_localizations.dart';
import '../../../domain/entities/character.dart';
import '../../../domain/entities/message.dart';
import '../../../domain/usecases/load_character.dart';
import '../../../domain/usecases/manage_chat.dart';
import '../../../domain/usecases/build_prompt.dart';
import '../../../domain/repositories/story_state_repository.dart';
import '../../../domain/repositories/settings_repository.dart';
import '../../../domain/repositories/llm_repository.dart';
import '../../../domain/repositories/world_book_repository.dart';
import '../../common/widgets/desktop_chat_sidebar.dart';
import '../../common/widgets/responsive_layout.dart';
import '../../common/widgets/error_dialog.dart';
import '../../common/widgets/adaptive_image.dart';
import '../../common/utils/chat_display.dart';
import '../home/bloc/home_bloc.dart';
import 'bloc/chat_bloc.dart';
import 'bloc/chat_event.dart';
import 'bloc/chat_state.dart';
import 'widgets/chat_bubble.dart';
import 'widgets/chat_input.dart';
import 'widgets/chat_drawer.dart';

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
  String? _lastObservedChatId;
  String? _lastObservedChatTitle;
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

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    return BlocProvider(
      create: (context) => ChatBloc(
        loadCharacter: getIt<LoadCharacter>(),
        manageChat: getIt<ManageChat>(),
        storyStateRepository: getIt<StoryStateRepository>(),
        settingsRepository: getIt<SettingsRepository>(),
        llmRepository: getIt<LlmRepository>(),
        worldBookRepository: getIt<WorldBookRepository>(),
        buildPrompt: getIt<BuildPrompt>(),
      )..add(LoadChat(chatId: widget.chatId)),
      child: BlocConsumer<ChatBloc, ChatState>(
        listener: (context, state) {
          if (state is ChatLoaded) {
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
      final activeCharId = state.activeCharacterId;
      final activeChar =
          state.characters.firstWhereOrNull((c) => c.id == activeCharId) ??
          (state.characters.isNotEmpty ? state.characters.first : null);
      final messages = state.messages;

      return Scaffold(
        appBar: AppBar(
          title: _buildAppBarTitle(context, state, activeChar),
          actions: [
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: loc.get('renameChat'),
              onPressed: () => _showRenameChatDialog(context, state),
            ),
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
          selectedCharacterIds: state.chat.characterIds,
          allAvailableCharacters: state.allAvailableCharacters,
          onCharactersChanged: (newIds) {
            context.read<ChatBloc>().add(UpdateChatCharacters(newIds));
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
        body: Column(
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
            if (state.characters.length > 1)
              _buildCharacterSwitcher(context, state),
            ChatInput(
              isSending: state.isSending,
              allAvailableCharacters: state.allAvailableCharacters,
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
                  ),
                );
              },
            ),
          ],
        ),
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
      final activeCharId = state.activeCharacterId;
      final activeChar =
          state.characters.firstWhereOrNull((c) => c.id == activeCharId) ??
          (state.characters.isNotEmpty ? state.characters.first : null);
      final messages = state.messages;

      return Row(
        children: [
          DesktopChatSidebar(selectedChatId: widget.chatId),
          Expanded(
            child: Scaffold(
              appBar: AppBar(
                title: _buildAppBarTitle(context, state, activeChar),
                actions: [
                  IconButton(
                    icon: const Icon(Icons.edit_outlined),
                    tooltip: loc.get('renameChat'),
                    onPressed: () => _showRenameChatDialog(context, state),
                  ),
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
                selectedCharacterIds: state.chat.characterIds,
                allAvailableCharacters: state.allAvailableCharacters,
                onCharactersChanged: (newIds) {
                  context.read<ChatBloc>().add(UpdateChatCharacters(newIds));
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
              body: Column(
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
                  if (state.characters.length > 1)
                    _buildCharacterSwitcher(context, state),
                  ChatInput(
                    isSending: state.isSending,
                    allAvailableCharacters: state.allAvailableCharacters,
                    username: state.username,
                    onSend: (text, attachments, senderId) {
                      context.read<ChatBloc>().add(
                        SendChatMessage(
                          text,
                          attachments: attachments.isEmpty ? null : attachments,
                          senderId: senderId,
                          temperature: _sessionSettingsTouched
                              ? _temperature
                              : null,
                          maxTokens: _sessionSettingsTouched
                              ? _maxTokens
                              : null,
                          systemPromptOverride: _sessionSettingsTouched
                              ? _systemPromptOverride
                              : null,
                        ),
                      );
                    },
                  ),
                ],
              ),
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

  Widget _buildAppBarTitle(
    BuildContext context,
    ChatLoaded state,
    Character? activeChar,
  ) {
    final loc = AppLocalizations.of(context)!;
    final title = chatDisplayTitle(state.chat, loc);

    return Row(
      children: [
        if (activeChar != null &&
            activeChar.avatarPath != null &&
            activeChar.avatarPath!.isNotEmpty) ...[
          CircleAvatar(
            backgroundImage: adaptiveImageProvider(activeChar.avatarPath),
            radius: 18,
          ),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ],
    );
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

  Widget _buildCharacterSwitcher(BuildContext context, ChatLoaded state) {
    final theme = Theme.of(context);
    final activeCharId = state.activeCharacterId;

    return Container(
      height: 60,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        border: Border(
          top: BorderSide(color: theme.colorScheme.outlineVariant),
          bottom: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        children: state.characters.map((char) {
          final isSelected = char.id == activeCharId;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: ChoiceChip(
              avatar: CircleAvatar(
                backgroundImage: adaptiveImageProvider(char.avatarPath),
                child: char.avatarPath == null || char.avatarPath!.isEmpty
                    ? Text(
                        char.name.isNotEmpty ? char.name[0].toUpperCase() : '?',
                      )
                    : null,
              ),
              label: Text(char.name),
              selected: isSelected,
              onSelected: (selected) {
                if (selected) {
                  context.read<ChatBloc>().add(SetActiveCharacter(char.id));
                }
              },
            ),
          );
        }).toList(),
      ),
    );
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

    return ChatBubble(
      message: msg,
      characterName: charName,
      characterAvatar: charAvatar,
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
}
