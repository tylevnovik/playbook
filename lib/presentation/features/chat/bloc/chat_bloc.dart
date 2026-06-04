import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:collection/collection.dart';
import '../../../../domain/entities/character.dart';
import '../../../../domain/entities/chat.dart';
import '../../../../domain/entities/chat_visual_settings.dart';
import '../../../../domain/entities/media_asset.dart';
import '../../../../domain/entities/message.dart';
import '../../../../domain/entities/persona.dart';
import '../../../../domain/entities/quick_reply.dart';
import '../../../../domain/entities/world_book.dart';
import '../../../../domain/entities/story_state.dart';
import '../../../../data/services/chat_auto_backup_service.dart';
import '../../../../domain/repositories/world_book_repository.dart';
import '../../../../domain/repositories/story_state_repository.dart';
import '../../../../domain/repositories/settings_repository.dart';
import '../../../../core/utils/id_generator.dart';
import '../../../../domain/usecases/load_character.dart';
import '../../../../domain/usecases/manage_chat.dart';
import '../../../../domain/usecases/rewrite_chat_message.dart';
import '../../../../domain/usecases/stream_chat_message.dart';
import 'chat_event.dart';
import 'chat_state.dart';

class ChatBloc extends Bloc<ChatEvent, ChatState> {
  final LoadCharacter loadCharacter;
  final ManageChat manageChat;
  final StoryStateRepository storyStateRepository;
  final SettingsRepository settingsRepository;
  final WorldBookRepository worldBookRepository;
  final RewriteChatMessage rewriteChatMessage;
  final StreamChatMessage streamChatMessage;
  final ChatAutoBackupService chatAutoBackupService;

  ChatBloc({
    required this.loadCharacter,
    required this.manageChat,
    required this.storyStateRepository,
    required this.settingsRepository,
    required this.worldBookRepository,
    required this.rewriteChatMessage,
    required this.streamChatMessage,
    required this.chatAutoBackupService,
  }) : super(ChatInitial()) {
    on<LoadChat>(_onLoadChat);
    on<SendChatMessage>(_onSendChatMessage);
    on<SwitchChatBranch>(_onSwitchBranch);
    on<SwitchToSiblingBranch>(_onSwitchToSiblingBranch);
    on<UpdateChatCharacters>(_onUpdateChatCharacters);
    on<UpdateChatTitle>(_onUpdateChatTitle);
    on<UpdateChatWorldBooks>(_onUpdateChatWorldBooks);
    on<UpdateChatBackgroundAsset>(_onUpdateChatBackgroundAsset);
    on<UpdateChatSpriteAsset>(_onUpdateChatSpriteAsset);
    on<UpdateChatGroupControl>(_onUpdateChatGroupControl);
    on<AddStoryState>(_onAddStoryState);
    on<UpdateStoryStateEvent>(_onUpdateStoryState);
    on<DeleteStoryStateEvent>(_onDeleteStoryState);
    on<ToggleMessageCanon>(_onToggleMessageCanon);
    on<EditMessage>(_onEditMessage);
    on<DeleteMessage>(_onDeleteMessage);
    on<DeleteMessageDescendants>(_onDeleteMessageDescendants);
    on<RegenerateAssistantReply>(_onRegenerateAssistantReply);
    on<RewriteMessage>(_onRewriteMessage);
    on<ImportExtractedEntities>(_onImportExtractedEntities);
  }

  Future<void> _onLoadChat(LoadChat event, Emitter<ChatState> emit) async {
    emit(ChatLoading());
    final result = await loadCharacter(event.chatId);
    await result.fold((failure) async => emit(ChatError(failure.message)), (
      data,
    ) async {
      final chat = data.$1;
      final characters = data.$2;

      await _loadMessagesAndBranches(characters, chat, null, emit);
    });
  }

  Future<void> _loadMessagesAndBranches(
    List<Character> characters,
    Chat chat,
    String? leafId,
    Emitter<ChatState> emit,
  ) async {
    final messagesResult = await manageChat.switchBranch(chat.id, leafId);
    await messagesResult.fold(
      (failure) async => emit(ChatError(failure.message)),
      (messages) async {
        final allCharsResult = await loadCharacter.characterRepository
            .getAllCharacters();
        final allAvailableCharacters = allCharsResult.fold(
          (_) => <Character>[],
          (list) => list,
        );

        final allWbResult = await worldBookRepository.getAllWorldBooks();
        final allAvailableWorldBooks = allWbResult.fold(
          (_) => <WorldBook>[],
          (list) => list,
        );

        final List<WorldBook> worldBooks = [];
        for (final wbId in chat.worldBookIds) {
          final wbResult = await worldBookRepository.getWorldBook(wbId);
          wbResult.fold((_) => null, (wb) => worldBooks.add(wb));
        }

        final storyStatesResult = await storyStateRepository.getStoryStates(
          chat.id,
        );
        final storyStates = storyStatesResult.fold(
          (_) => <StoryState>[],
          (list) => list,
        );

        final personasResult = await settingsRepository.getPersonas();
        final personas = personasResult.fold(
          (_) => <UserPersona>[],
          (list) => list,
        );
        final quickRepliesResult = await settingsRepository.getQuickReplies();
        final quickReplies = quickRepliesResult.fold(
          (_) => <QuickReply>[],
          (list) => list,
        );
        final mediaAssetsResult = await settingsRepository.getMediaAssets();
        final mediaAssets = mediaAssetsResult.fold(
          (_) => <MediaAsset>[],
          (list) => list,
        );
        final backgroundAssetIds = mediaAssets
            .where((asset) => asset.type == MediaAssetType.background)
            .map((asset) => asset.id)
            .toSet();
        final spriteAssetIds = mediaAssets
            .where((asset) => asset.type == MediaAssetType.sprite)
            .map((asset) => asset.id)
            .toSet();
        final visualSettingsResult = await settingsRepository
            .getChatVisualSettings();
        final visualSettings = visualSettingsResult.fold(
          (_) => <ChatVisualSettings>[],
          (list) => list,
        );
        final selectedVisualSettings = visualSettings.firstWhereOrNull(
          (setting) => setting.chatId == chat.id,
        );
        final selectedBackgroundAssetId =
            selectedVisualSettings?.backgroundAssetId;
        final backgroundAssetId =
            selectedBackgroundAssetId != null &&
                backgroundAssetIds.contains(selectedBackgroundAssetId)
            ? selectedBackgroundAssetId
            : null;
        final spriteAssetIdsByCharacterId = _validSpriteSelections(
          selectedVisualSettings?.spriteAssetIdsByCharacterId ?? const {},
          validAssetIds: spriteAssetIds,
          validCharacterIds: chat.characterIds.toSet(),
        );
        final defaultPersonaResult = await settingsRepository
            .getDefaultPersona();
        final defaultPersona = defaultPersonaResult.fold(
          (_) =>
              const UserPersona(id: UserPersona.defaultPersonaId, name: 'User'),
          (persona) => persona,
        );
        final defaultPersonaIdResult = await settingsRepository
            .getDefaultPersonaId();
        final defaultPersonaId = defaultPersonaIdResult.fold(
          (_) => defaultPersona.id,
          (id) => id,
        );

        final allMessagesResult = await manageChat.getMessages(chat.id);
        allMessagesResult.fold((failure) => emit(ChatError(failure.message)), (
          allMsgs,
        ) {
          final Map<String, List<Message>> branches = {};
          for (final msg in allMsgs) {
            if (msg.parentId != null) {
              branches.putIfAbsent(msg.parentId!, () => []).add(msg);
            }
          }
          branches.forEach((key, list) {
            list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
          });

          emit(
            ChatLoaded(
              characters: characters,
              allAvailableCharacters: allAvailableCharacters,
              worldBooks: worldBooks,
              allAvailableWorldBooks: allAvailableWorldBooks,
              chat: chat,
              messages: List.from(messages),
              branches: branches,
              currentLeafMessageId: messages.isNotEmpty
                  ? messages.last.id
                  : null,
              storyStates: storyStates,
              personas: personas,
              quickReplies: quickReplies,
              mediaAssets: mediaAssets,
              defaultPersonaId: defaultPersonaId,
              username: defaultPersona.name,
              backgroundAssetId: backgroundAssetId,
              spriteAssetIdsByCharacterId: spriteAssetIdsByCharacterId,
            ),
          );
        });
      },
    );
  }

  Future<void> _onSendChatMessage(
    SendChatMessage event,
    Emitter<ChatState> emit,
  ) async {
    final currentState = state;
    if (currentState is ChatLoaded) {
      if (currentState.isSending) return;
      await for (final progress in streamChatMessage(
        chat: currentState.chat,
        characters: currentState.characters,
        allAvailableCharacters: currentState.allAvailableCharacters,
        currentMessages: currentState.messages,
        currentLeafMessageId: currentState.currentLeafMessageId,
        content: event.content,
        attachments: event.attachments,
        senderId: event.senderId,
        temperature: event.temperature,
        maxTokens: event.maxTokens,
        systemPromptOverride: event.systemPromptOverride,
        groupChatControl: event.groupChatControl,
      )) {
        if (progress.isComplete) {
          await _writeAutoBackup(progress.chat);
          await _loadMessagesAndBranches(
            currentState.characters,
            progress.chat,
            progress.currentLeafMessageId,
            emit,
          );
          continue;
        }

        emit(
          currentState.copyWith(
            chat: progress.chat,
            messages: progress.messages,
            currentLeafMessageId: progress.currentLeafMessageId,
            isSending: progress.isSending,
            generationError: progress.errorMessage,
            clearGenerationError: progress.errorMessage == null,
          ),
        );
      }
    }
  }

  Future<void> _onSwitchBranch(
    SwitchChatBranch event,
    Emitter<ChatState> emit,
  ) async {
    final currentState = state;
    if (currentState is ChatLoaded) {
      await _loadMessagesAndBranches(
        currentState.characters,
        currentState.chat,
        event.leafMessageId,
        emit,
      );
    }
  }

  Future<void> _onSwitchToSiblingBranch(
    SwitchToSiblingBranch event,
    Emitter<ChatState> emit,
  ) async {
    final currentState = state;
    if (currentState is ChatLoaded) {
      final messageId = event.messageId;
      final msg = currentState.messages.firstWhere((m) => m.id == messageId);
      final parentId = msg.parentId;
      if (parentId != null) {
        final siblings = currentState.branches[parentId] ?? [];
        if (siblings.length > 1) {
          final index = siblings.indexWhere((m) => m.id == messageId);
          if (index != -1) {
            int targetIndex = event.next ? index + 1 : index - 1;
            if (targetIndex >= 0 && targetIndex < siblings.length) {
              final targetSibling = siblings[targetIndex];
              String leafId = targetSibling.id;
              while (currentState.branches[leafId] != null &&
                  currentState.branches[leafId]!.isNotEmpty) {
                leafId = currentState.branches[leafId]!.first.id;
              }
              await _loadMessagesAndBranches(
                currentState.characters,
                currentState.chat,
                leafId,
                emit,
              );
            }
          }
        }
      }
    }
  }

  Future<void> _onUpdateChatTitle(
    UpdateChatTitle event,
    Emitter<ChatState> emit,
  ) async {
    final currentState = state;
    if (currentState is ChatLoaded) {
      final title = _shortenTitle(_compactTitleText(event.title), 64);
      if (title.isEmpty) {
        return;
      }

      final updatedChat = currentState.chat.copyWith(
        title: title,
        updatedAt: DateTime.now(),
      );
      final updateResult = await manageChat.repository.updateChat(updatedChat);
      await updateResult.fold(
        (failure) async =>
            emit(currentState.copyWith(generationError: failure.message)),
        (_) async => emit(currentState.copyWith(chat: updatedChat)),
      );
    }
  }

  String _compactTitleText(String text) {
    return text
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'^[#>*\-\s]+'), '')
        .trim();
  }

  String _shortenTitle(String text, int maxLength) {
    if (text.length <= maxLength) {
      return text;
    }
    return '${text.substring(0, maxLength - 3).trimRight()}...';
  }

  Future<void> _onUpdateChatCharacters(
    UpdateChatCharacters event,
    Emitter<ChatState> emit,
  ) async {
    final currentState = state;
    if (currentState is ChatLoaded) {
      final updatedChat = currentState.chat.copyWith(
        characterIds: event.characterIds,
      );
      final updateResult = await manageChat.repository.updateChat(updatedChat);
      await updateResult.fold(
        (failure) async => emit(ChatError(failure.message)),
        (_) async {
          final List<Character> characters = [];
          for (final charId in event.characterIds) {
            final charResult = await loadCharacter.characterRepository
                .getCharacter(charId);
            charResult.fold((_) => null, (char) => characters.add(char));
          }

          await _loadMessagesAndBranches(
            characters,
            updatedChat,
            currentState.currentLeafMessageId,
            emit,
          );
        },
      );
    }
  }

  Future<void> _onUpdateChatWorldBooks(
    UpdateChatWorldBooks event,
    Emitter<ChatState> emit,
  ) async {
    final currentState = state;
    if (currentState is ChatLoaded) {
      final updatedChat = currentState.chat.copyWith(
        worldBookIds: event.worldBookIds,
      );
      final updateResult = await manageChat.repository.updateChat(updatedChat);
      await updateResult.fold(
        (failure) async => emit(ChatError(failure.message)),
        (_) async {
          await _loadMessagesAndBranches(
            currentState.characters,
            updatedChat,
            currentState.currentLeafMessageId,
            emit,
          );
        },
      );
    }
  }

  Future<void> _onUpdateChatGroupControl(
    UpdateChatGroupControl event,
    Emitter<ChatState> emit,
  ) async {
    final currentState = state;
    if (currentState is ChatLoaded) {
      final validCharacterIds = currentState.chat.characterIds.toSet();
      final sanitizedControl = event.groupChatControl.copyWith(
        disabledCharacterIds: event.groupChatControl.disabledCharacterIds
            .where(validCharacterIds.contains)
            .toSet(),
        queuedCharacterIds: event.groupChatControl.queuedCharacterIds
            .where(validCharacterIds.contains)
            .toList(),
        depthPromptsByCharacterId: Map.fromEntries(
          event.groupChatControl.depthPromptsByCharacterId.entries.where(
            (entry) =>
                validCharacterIds.contains(entry.key) &&
                entry.value.trim().isNotEmpty,
          ),
        ),
      );
      final updatedChat = currentState.chat.copyWith(
        groupChatControl: sanitizedControl,
        updatedAt: DateTime.now(),
      );
      final updateResult = await manageChat.repository.updateChat(updatedChat);
      await updateResult.fold(
        (failure) async =>
            emit(currentState.copyWith(generationError: failure.message)),
        (_) async => emit(currentState.copyWith(chat: updatedChat)),
      );
    }
  }

  Future<void> _onUpdateChatBackgroundAsset(
    UpdateChatBackgroundAsset event,
    Emitter<ChatState> emit,
  ) async {
    final currentState = state;
    if (currentState is ChatLoaded) {
      final requestedAssetId = event.assetId?.trim();
      final backgroundAssetId =
          requestedAssetId == null || requestedAssetId.isEmpty
          ? null
          : requestedAssetId;
      final backgroundAssetIds = currentState.mediaAssets
          .where((asset) => asset.type == MediaAssetType.background)
          .map((asset) => asset.id)
          .toSet();
      if (backgroundAssetId != null &&
          !backgroundAssetIds.contains(backgroundAssetId)) {
        return;
      }

      final settingsResult = await settingsRepository.getChatVisualSettings();
      await settingsResult.fold(
        (failure) async =>
            emit(currentState.copyWith(generationError: failure.message)),
        (settings) async {
          final updated = settings
              .where((setting) => setting.chatId != currentState.chat.id)
              .toList();
          final currentSetting =
              settings.firstWhereOrNull(
                (setting) => setting.chatId == currentState.chat.id,
              ) ??
              ChatVisualSettings(chatId: currentState.chat.id);
          final nextSetting = currentSetting.copyWith(
            backgroundAssetId: backgroundAssetId,
            spriteAssetIdsByCharacterId: _validSpriteSelections(
              currentSetting.spriteAssetIdsByCharacterId,
              validAssetIds: currentState.mediaAssets
                  .where((asset) => asset.type == MediaAssetType.sprite)
                  .map((asset) => asset.id)
                  .toSet(),
              validCharacterIds: currentState.chat.characterIds.toSet(),
            ),
            clearBackgroundAsset: backgroundAssetId == null,
          );
          if (nextSetting.hasVisualData) {
            updated.add(nextSetting);
          }

          final saveResult = await settingsRepository.saveChatVisualSettings(
            updated,
          );
          await saveResult.fold(
            (failure) async =>
                emit(currentState.copyWith(generationError: failure.message)),
            (_) async => emit(
              currentState.copyWith(
                backgroundAssetId: backgroundAssetId,
                spriteAssetIdsByCharacterId:
                    nextSetting.spriteAssetIdsByCharacterId,
                clearBackgroundAsset: backgroundAssetId == null,
                clearGenerationError: true,
              ),
            ),
          );
        },
      );
    }
  }

  Future<void> _onUpdateChatSpriteAsset(
    UpdateChatSpriteAsset event,
    Emitter<ChatState> emit,
  ) async {
    final currentState = state;
    if (currentState is ChatLoaded) {
      final characterId = event.characterId.trim();
      if (characterId.isEmpty ||
          !currentState.chat.characterIds.contains(characterId)) {
        return;
      }

      final requestedAssetId = event.assetId?.trim();
      final spriteAssetId = requestedAssetId == null || requestedAssetId.isEmpty
          ? null
          : requestedAssetId;
      final spriteAssetIds = currentState.mediaAssets
          .where((asset) => asset.type == MediaAssetType.sprite)
          .map((asset) => asset.id)
          .toSet();
      if (spriteAssetId != null && !spriteAssetIds.contains(spriteAssetId)) {
        return;
      }

      final settingsResult = await settingsRepository.getChatVisualSettings();
      await settingsResult.fold(
        (failure) async =>
            emit(currentState.copyWith(generationError: failure.message)),
        (settings) async {
          final updated = settings
              .where((setting) => setting.chatId != currentState.chat.id)
              .toList();
          final currentSetting =
              settings.firstWhereOrNull(
                (setting) => setting.chatId == currentState.chat.id,
              ) ??
              ChatVisualSettings(chatId: currentState.chat.id);
          final nextSprites = Map<String, String>.from(
            currentSetting.spriteAssetIdsByCharacterId,
          );
          if (spriteAssetId == null) {
            nextSprites.remove(characterId);
          } else {
            nextSprites[characterId] = spriteAssetId;
          }
          final nextSetting = currentSetting.copyWith(
            spriteAssetIdsByCharacterId: _validSpriteSelections(
              nextSprites,
              validAssetIds: spriteAssetIds,
              validCharacterIds: currentState.chat.characterIds.toSet(),
            ),
          );
          if (nextSetting.hasVisualData) {
            updated.add(nextSetting);
          }

          final saveResult = await settingsRepository.saveChatVisualSettings(
            updated,
          );
          await saveResult.fold(
            (failure) async =>
                emit(currentState.copyWith(generationError: failure.message)),
            (_) async => emit(
              currentState.copyWith(
                spriteAssetIdsByCharacterId:
                    nextSetting.spriteAssetIdsByCharacterId,
                clearGenerationError: true,
              ),
            ),
          );
        },
      );
    }
  }

  Map<String, String> _validSpriteSelections(
    Map<String, String> spriteAssetIdsByCharacterId, {
    required Set<String> validAssetIds,
    required Set<String> validCharacterIds,
  }) {
    final validSelections = <String, String>{};
    for (final entry in spriteAssetIdsByCharacterId.entries) {
      final characterId = entry.key.trim();
      final assetId = entry.value.trim();
      if (characterId.isEmpty || assetId.isEmpty) continue;
      if (!validCharacterIds.contains(characterId)) continue;
      if (!validAssetIds.contains(assetId)) continue;
      validSelections[characterId] = assetId;
    }
    return validSelections;
  }

  Future<void> _onAddStoryState(
    AddStoryState event,
    Emitter<ChatState> emit,
  ) async {
    final currentState = state;
    if (currentState is ChatLoaded) {
      final newState = StoryState(
        id: IdGenerator.generate(),
        chatId: currentState.chat.id,
        category: event.category,
        targetId: event.targetId,
        content: event.content,
        isActive: true,
        updatedAt: DateTime.now(),
      );
      final result = await storyStateRepository.addStoryState(newState);
      await result.fold((failure) async => emit(ChatError(failure.message)), (
        _,
      ) async {
        await _loadMessagesAndBranches(
          currentState.characters,
          currentState.chat,
          currentState.currentLeafMessageId,
          emit,
        );
      });
    }
  }

  Future<void> _onUpdateStoryState(
    UpdateStoryStateEvent event,
    Emitter<ChatState> emit,
  ) async {
    final currentState = state;
    if (currentState is ChatLoaded) {
      final updated = event.state.copyWith(updatedAt: DateTime.now());
      final result = await storyStateRepository.updateStoryState(updated);
      await result.fold((failure) async => emit(ChatError(failure.message)), (
        _,
      ) async {
        await _loadMessagesAndBranches(
          currentState.characters,
          currentState.chat,
          currentState.currentLeafMessageId,
          emit,
        );
      });
    }
  }

  Future<void> _onDeleteStoryState(
    DeleteStoryStateEvent event,
    Emitter<ChatState> emit,
  ) async {
    final currentState = state;
    if (currentState is ChatLoaded) {
      final result = await storyStateRepository.deleteStoryState(event.id);
      await result.fold((failure) async => emit(ChatError(failure.message)), (
        _,
      ) async {
        await _loadMessagesAndBranches(
          currentState.characters,
          currentState.chat,
          currentState.currentLeafMessageId,
          emit,
        );
      });
    }
  }

  Future<void> _onToggleMessageCanon(
    ToggleMessageCanon event,
    Emitter<ChatState> emit,
  ) async {
    final currentState = state;
    if (currentState is ChatLoaded) {
      final result = await manageChat.repository.toggleMessageCanon(
        event.messageId,
        event.isCanon,
      );
      await result.fold((failure) async => emit(ChatError(failure.message)), (
        _,
      ) async {
        await _loadMessagesAndBranches(
          currentState.characters,
          currentState.chat,
          currentState.currentLeafMessageId,
          emit,
        );
      });
    }
  }

  Future<void> _onEditMessage(
    EditMessage event,
    Emitter<ChatState> emit,
  ) async {
    final currentState = state;
    if (currentState is ChatLoaded) {
      final oldMsgResult = await manageChat.repository.getMessage(
        event.messageId,
      );
      await oldMsgResult.fold(
        (failure) async => emit(ChatError(failure.message)),
        (oldMsg) async {
          final newMsg = Message(
            id: DateTime.now().millisecondsSinceEpoch.toString(),
            chatId: oldMsg.chatId,
            parentId: oldMsg.parentId,
            role: oldMsg.role,
            content: event.newContent,
            attachments: oldMsg.attachments,
            createdAt: DateTime.now(),
            senderId: oldMsg.senderId,
          );
          final saveResult = await manageChat.repository.saveMessage(newMsg);
          await saveResult.fold(
            (failure) async => emit(ChatError(failure.message)),
            (savedMsg) async {
              await _loadMessagesAndBranches(
                currentState.characters,
                currentState.chat,
                savedMsg.id,
                emit,
              );
            },
          );
        },
      );
    }
  }

  Future<void> _onDeleteMessage(
    DeleteMessage event,
    Emitter<ChatState> emit,
  ) async {
    final currentState = state;
    if (currentState is ChatLoaded) {
      final message = currentState.messages.firstWhereOrNull(
        (msg) => msg.id == event.messageId,
      );
      final nextLeafId = message?.parentId;
      final result = await manageChat.deleteMessage(event.messageId);
      await result.fold(
        (failure) async =>
            emit(currentState.copyWith(generationError: failure.message)),
        (_) async {
          await _loadMessagesAndBranches(
            currentState.characters,
            currentState.chat,
            nextLeafId,
            emit,
          );
        },
      );
    }
  }

  Future<void> _onDeleteMessageDescendants(
    DeleteMessageDescendants event,
    Emitter<ChatState> emit,
  ) async {
    final currentState = state;
    if (currentState is ChatLoaded) {
      final children = List<Message>.from(
        currentState.branches[event.messageId] ?? const [],
      );
      for (final child in children) {
        final result = await manageChat.deleteMessage(child.id);
        final failure = result.fold((failure) => failure, (_) => null);
        if (failure != null) {
          emit(currentState.copyWith(generationError: failure.message));
          return;
        }
      }

      await _loadMessagesAndBranches(
        currentState.characters,
        currentState.chat,
        event.messageId,
        emit,
      );
    }
  }

  Future<void> _onRegenerateAssistantReply(
    RegenerateAssistantReply event,
    Emitter<ChatState> emit,
  ) async {
    final currentState = state;
    if (currentState is ChatLoaded) {
      if (currentState.isSending) return;
      final targetIndex = currentState.messages.indexWhere(
        (message) => message.id == event.messageId,
      );
      if (targetIndex == -1) return;

      final target = currentState.messages[targetIndex];
      final parentMessageId = target.role == MessageRole.assistant
          ? target.parentId
          : target.id;
      if (parentMessageId == null) return;

      final parentIndex = currentState.messages.indexWhere(
        (message) => message.id == parentMessageId,
      );
      if (parentIndex == -1) return;
      final baseMessages = currentState.messages.take(parentIndex + 1).toList();

      await for (final progress in streamChatMessage.regenerateAssistantReply(
        chat: currentState.chat,
        characters: currentState.characters,
        allAvailableCharacters: currentState.allAvailableCharacters,
        currentMessages: baseMessages,
        parentMessageId: parentMessageId,
        temperature: event.temperature,
        maxTokens: event.maxTokens,
        systemPromptOverride: event.systemPromptOverride,
        groupChatControl: event.groupChatControl,
      )) {
        if (progress.isComplete) {
          await _writeAutoBackup(progress.chat);
          await _loadMessagesAndBranches(
            currentState.characters,
            progress.chat,
            progress.currentLeafMessageId,
            emit,
          );
          continue;
        }

        emit(
          currentState.copyWith(
            chat: progress.chat,
            messages: progress.messages,
            currentLeafMessageId: progress.currentLeafMessageId,
            isSending: progress.isSending,
            generationError: progress.errorMessage,
            clearGenerationError: progress.errorMessage == null,
          ),
        );
      }
    }
  }

  Future<void> _onRewriteMessage(
    RewriteMessage event,
    Emitter<ChatState> emit,
  ) async {
    final currentState = state;
    if (currentState is ChatLoaded) {
      emit(ChatLoading());

      final result = await rewriteChatMessage(
        messageId: event.messageId,
        selectedText: event.selectedText,
        instruction: event.instruction,
        senderId: event.senderId,
      );
      await result.fold((failure) async => emit(ChatError(failure.message)), (
        savedMsg,
      ) async {
        await _loadMessagesAndBranches(
          currentState.characters,
          currentState.chat,
          savedMsg.id,
          emit,
        );
      });
    }
  }

  Future<void> _onImportExtractedEntities(
    ImportExtractedEntities event,
    Emitter<ChatState> emit,
  ) async {
    final currentState = state;
    if (currentState is ChatLoaded) {
      emit(ChatLoading());

      try {
        final List<String> newCharIds = List.from(
          currentState.chat.characterIds,
        );
        for (final charMap in event.characters) {
          final char = Character(
            id: IdGenerator.generate(),
            name: charMap['name'] ?? 'AI Character',
            avatarPath: '',
            description: charMap['description'] ?? '',
            greeting: charMap['greeting'] ?? '',
            tags: const [],
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          );
          await loadCharacter.characterRepository.createCharacter(char);
          newCharIds.add(char.id);
        }

        String worldBookId;
        final List<String> newWbIds = List.from(currentState.chat.worldBookIds);
        if (newWbIds.isNotEmpty) {
          worldBookId = newWbIds.first;
        } else {
          final firstCharName = currentState.characters.isNotEmpty
              ? currentState.characters.first.name
              : 'Chat';
          final newWb = WorldBook(
            id: IdGenerator.generate(),
            name: '$firstCharName World Book',
            description: 'Auto-extracted from background settings',
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          );
          await worldBookRepository.createWorldBook(newWb);
          newWbIds.add(newWb.id);
          worldBookId = newWb.id;
        }

        for (final entryMap in event.entries) {
          final entry = WorldBookEntry(
            id: IdGenerator.generate(),
            worldBookId: worldBookId,
            name: entryMap['name'] ?? 'Entry',
            keywords: List<String>.from(entryMap['keywords'] ?? []),
            content: entryMap['content'] ?? '',
            category: entryMap['category'] ?? 'general',
            priority: entryMap['priority'] ?? 0,
            enabled: true,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          );
          await worldBookRepository.createEntry(entry);
        }

        final updatedChat = currentState.chat.copyWith(
          characterIds: newCharIds,
          worldBookIds: newWbIds,
          updatedAt: DateTime.now(),
        );
        await manageChat.repository.updateChat(updatedChat);

        final List<Character> newCharacters = [];
        for (final charId in newCharIds) {
          final charRes = await loadCharacter.characterRepository.getCharacter(
            charId,
          );
          charRes.fold((_) => null, (c) => newCharacters.add(c));
        }

        await _loadMessagesAndBranches(
          newCharacters,
          updatedChat,
          currentState.currentLeafMessageId,
          emit,
        );
      } catch (e) {
        emit(ChatError(e.toString()));
      }
    }
  }

  Future<void> _writeAutoBackup(Chat chat) async {
    try {
      await chatAutoBackupService.writeBackup(chat.id, title: chat.title);
    } catch (_) {
      // Auto backups should never interrupt the active chat flow.
    }
  }
}
