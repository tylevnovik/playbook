import 'package:dartz/dartz.dart';

import '../../core/error/failures.dart';
import '../entities/message.dart';
import '../repositories/chat_repository.dart';
import '../repositories/llm_repository.dart';
import '../repositories/settings_repository.dart';

class RewriteChatMessage {
  final ChatRepository chatRepository;
  final SettingsRepository settingsRepository;
  final LlmRepository llmRepository;

  RewriteChatMessage({
    required this.chatRepository,
    required this.settingsRepository,
    required this.llmRepository,
  });

  Future<Either<Failure, Message>> call({
    required String messageId,
    required String selectedText,
    required String instruction,
    String? senderId,
  }) async {
    final oldMsgResult = await chatRepository.getMessage(messageId);
    return await oldMsgResult.fold((failure) async => Left(failure), (
      oldMsg,
    ) async {
      final configResult = await settingsRepository.getDefaultLlmConfig();
      return await configResult.fold((failure) async => Left(failure), (
        config,
      ) async {
        final systemPrompt =
            '''You are a helper that rewrites or continues a selected portion of text in a story.
Return ONLY the rewritten or continued text. Do not add any conversational filler, explanations, or quotes around the output.
Instruction: $instruction
Selected Text to replace or continue: "$selectedText"''';

        final responseResult = await llmRepository.sendMessage(
          messages: [
            Message(
              id: 'system',
              chatId: '',
              role: MessageRole.system,
              content: systemPrompt,
              createdAt: DateTime.now(),
            ),
            Message(
              id: 'context',
              chatId: '',
              role: MessageRole.user,
              content: 'Here is the message context:\n${oldMsg.content}',
              createdAt: DateTime.now(),
            ),
          ],
          config: config,
        );

        return await responseResult.fold((failure) async => Left(failure), (
          rewrittenText,
        ) async {
          final newContent = _buildNewContent(
            oldContent: oldMsg.content,
            selectedText: selectedText,
            instruction: instruction,
            rewrittenText: rewrittenText,
          );

          final newMsg = Message(
            id: DateTime.now().millisecondsSinceEpoch.toString(),
            chatId: oldMsg.chatId,
            parentId: oldMsg.parentId,
            role: oldMsg.role,
            content: newContent,
            attachments: oldMsg.attachments,
            createdAt: DateTime.now(),
            senderId: senderId ?? oldMsg.senderId,
          );
          return chatRepository.saveMessage(newMsg);
        });
      });
    });
  }

  String _buildNewContent({
    required String oldContent,
    required String selectedText,
    required String instruction,
    required String rewrittenText,
  }) {
    if (instruction == '续写') {
      final index = oldContent.indexOf(selectedText);
      if (index != -1) {
        return '${oldContent.substring(0, index + selectedText.length)}\n$rewrittenText${oldContent.substring(index + selectedText.length)}';
      }
      return '$oldContent\n$rewrittenText';
    }

    return oldContent.replaceAll(selectedText, rewrittenText);
  }
}
