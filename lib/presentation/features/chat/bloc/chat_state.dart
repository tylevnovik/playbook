import 'package:equatable/equatable.dart';
import '../../../../domain/entities/character.dart';
import '../../../../domain/entities/chat.dart';
import '../../../../domain/entities/message.dart';
import '../../../../domain/entities/persona.dart';
import '../../../../domain/entities/quick_reply.dart';
import '../../../../domain/entities/world_book.dart';
import '../../../../domain/entities/story_state.dart';

abstract class ChatState extends Equatable {
  @override
  List<Object?> get props => [];
}

class ChatInitial extends ChatState {}

class ChatLoading extends ChatState {}

class ChatLoaded extends ChatState {
  final List<Character> characters;
  final List<Character> allAvailableCharacters;
  final List<WorldBook> worldBooks;
  final List<WorldBook> allAvailableWorldBooks;
  final Chat chat;
  final List<Message> messages;
  final Map<String, List<Message>> branches; // Maps parentId to children
  final String? currentLeafMessageId;
  final List<StoryState> storyStates;
  final List<UserPersona> personas;
  final List<QuickReply> quickReplies;
  final String defaultPersonaId;
  final String username;
  final bool isSending;
  final String? generationError;

  ChatLoaded({
    required this.characters,
    required this.allAvailableCharacters,
    required this.worldBooks,
    required this.allAvailableWorldBooks,
    required this.chat,
    required this.messages,
    required this.branches,
    this.currentLeafMessageId,
    this.storyStates = const [],
    this.personas = const [],
    this.quickReplies = const [],
    this.defaultPersonaId = UserPersona.defaultPersonaId,
    this.username = 'User',
    this.isSending = false,
    this.generationError,
  });

  ChatLoaded copyWith({
    List<Character>? characters,
    List<Character>? allAvailableCharacters,
    List<WorldBook>? worldBooks,
    List<WorldBook>? allAvailableWorldBooks,
    Chat? chat,
    List<Message>? messages,
    Map<String, List<Message>>? branches,
    String? currentLeafMessageId,
    List<StoryState>? storyStates,
    List<UserPersona>? personas,
    List<QuickReply>? quickReplies,
    String? defaultPersonaId,
    String? username,
    bool? isSending,
    String? generationError,
    bool clearGenerationError = false,
  }) {
    return ChatLoaded(
      characters: characters ?? this.characters,
      allAvailableCharacters:
          allAvailableCharacters ?? this.allAvailableCharacters,
      worldBooks: worldBooks ?? this.worldBooks,
      allAvailableWorldBooks:
          allAvailableWorldBooks ?? this.allAvailableWorldBooks,
      chat: chat ?? this.chat,
      messages: messages ?? this.messages,
      branches: branches ?? this.branches,
      currentLeafMessageId: currentLeafMessageId ?? this.currentLeafMessageId,
      storyStates: storyStates ?? this.storyStates,
      personas: personas ?? this.personas,
      quickReplies: quickReplies ?? this.quickReplies,
      defaultPersonaId: defaultPersonaId ?? this.defaultPersonaId,
      username: username ?? this.username,
      isSending: isSending ?? this.isSending,
      generationError: clearGenerationError
          ? null
          : generationError ?? this.generationError,
    );
  }

  @override
  List<Object?> get props => [
    characters,
    allAvailableCharacters,
    worldBooks,
    allAvailableWorldBooks,
    chat,
    messages,
    branches,
    currentLeafMessageId,
    storyStates,
    personas,
    quickReplies,
    defaultPersonaId,
    username,
    isSending,
    generationError,
  ];
}

class ChatError extends ChatState {
  final String message;
  ChatError(this.message);
  @override
  List<Object?> get props => [message];
}
