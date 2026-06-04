import 'dart:convert';

import '../../../domain/entities/llm_config.dart';
import '../../../domain/entities/message.dart';

Map<String, dynamic> buildOpenAiChatRequest({
  required List<Message> messages,
  required LlmConfig config,
  List<MessageAttachment>? attachments,
  bool stream = false,
}) {
  final tools = _parseOpenAiTools(config.toolsJson);
  final toolChoice = _openAiToolChoice(
    config.toolChoice,
    hasTools: tools != null,
  );
  final request = <String, dynamic>{
    'model': config.model,
    'messages': formatOpenAiMessages(messages, attachments),
    'temperature': config.temperature,
    'max_tokens': config.maxTokens,
    if (config.topP != null) 'top_p': config.topP,
    if (config.topK != null) 'top_k': config.topK,
    if (config.minP != null) 'min_p': config.minP,
    if (config.frequencyPenalty != null)
      'frequency_penalty': config.frequencyPenalty,
    if (config.presencePenalty != null)
      'presence_penalty': config.presencePenalty,
    if (config.repetitionPenalty != null)
      'repetition_penalty': config.repetitionPenalty,
    if (config.seed != null) 'seed': config.seed,
    if (config.logitBias.isNotEmpty) 'logit_bias': config.logitBias,
    if (config.logprobs == true) 'logprobs': true,
    if (config.logprobs == true && config.topLogprobs != null)
      'top_logprobs': config.topLogprobs,
    if (config.reasoningEffort != null)
      'reasoning_effort': config.reasoningEffort,
    if (config.stopStrings.isNotEmpty) 'stop': config.stopStrings,
    if (stream) 'stream': true,
  };
  if (tools != null) {
    request['tools'] = tools;
  }
  if (toolChoice != null) {
    request['tool_choice'] = toolChoice;
  }
  if (tools != null && config.parallelToolCalls != null) {
    request['parallel_tool_calls'] = config.parallelToolCalls;
  }
  return request;
}

List<Map<String, dynamic>>? _parseOpenAiTools(String? toolsJson) {
  final trimmed = toolsJson?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;

  try {
    final decoded = jsonDecode(trimmed);
    if (decoded is! List || decoded.isEmpty) return null;
    final tools = [
      for (final item in decoded)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
    return tools.isEmpty ? null : tools;
  } on FormatException {
    return null;
  }
}

String? _openAiToolChoice(String? toolChoice, {required bool hasTools}) {
  final normalized = toolChoice?.toLowerCase().trim();
  if (normalized == null || normalized.isEmpty) return null;
  if (normalized == 'none') return 'none';
  if (hasTools && (normalized == 'auto' || normalized == 'required')) {
    return normalized;
  }
  return null;
}

List<Map<String, dynamic>> formatOpenAiMessages(
  List<Message> messages,
  List<MessageAttachment>? attachments,
) {
  final lastUserIndex = messages.lastIndexWhere(
    (message) => message.role == MessageRole.user,
  );
  return [
    for (var i = 0; i < messages.length; i++)
      _formatOpenAiMessage(
        messages[i],
        i == lastUserIndex ? attachments : null,
      ),
  ];
}

Map<String, dynamic> _formatOpenAiMessage(
  Message message,
  List<MessageAttachment>? attachments,
) {
  return {
    'role': message.role.name,
    'content':
        message.role == MessageRole.user &&
            attachments != null &&
            attachments.isNotEmpty
        ? [
            {'type': 'text', 'text': message.content},
            ...attachments.map(
              (attachment) => {
                'type': 'image_url',
                'image_url': {
                  'url':
                      'data:${attachment.mimeType};base64,${attachment.path}',
                },
              },
            ),
          ]
        : message.content,
  };
}

AnthropicPayload buildAnthropicMessagesRequest({
  required List<Message> messages,
  required LlmConfig config,
  List<MessageAttachment>? attachments,
  bool stream = false,
}) {
  final formatted = formatAnthropicMessages(messages, attachments);
  return AnthropicPayload(
    systemPrompt: formatted.systemPrompt,
    body: {
      'model': config.model,
      'max_tokens': config.maxTokens,
      'temperature': config.temperature,
      if (config.topP != null) 'top_p': config.topP,
      if (config.topK != null) 'top_k': config.topK,
      'system': formatted.systemPrompt,
      'messages': formatted.messages,
      if (config.stopStrings.isNotEmpty) 'stop_sequences': config.stopStrings,
      if (stream) 'stream': true,
    },
  );
}

AnthropicPayload formatAnthropicMessages(
  List<Message> messages,
  List<MessageAttachment>? attachments,
) {
  String? systemPrompt;
  final formattedMessages = <Map<String, dynamic>>[];
  final lastUserIndex = messages.lastIndexWhere(
    (message) => message.role == MessageRole.user,
  );

  for (var i = 0; i < messages.length; i++) {
    final message = messages[i];
    if (message.role == MessageRole.system) {
      systemPrompt = message.content;
      continue;
    }

    final currentAttachments = i == lastUserIndex ? attachments : null;
    formattedMessages.add({
      'role': message.role.name,
      'content':
          message.role == MessageRole.user &&
              currentAttachments != null &&
              currentAttachments.isNotEmpty
          ? [
              {'type': 'text', 'text': message.content},
              ...currentAttachments.map(
                (attachment) => {
                  'type': 'image',
                  'source': {
                    'type': 'base64',
                    'media_type': attachment.mimeType,
                    'data': attachment.path,
                  },
                },
              ),
            ]
          : message.content,
    });
  }

  return AnthropicPayload(
    systemPrompt: systemPrompt ?? '',
    messages: formattedMessages,
  );
}

Map<String, dynamic> buildGeminiGenerateContentRequest({
  required List<Message> messages,
  required LlmConfig config,
  List<MessageAttachment>? attachments,
}) {
  final contents = <Map<String, dynamic>>[];
  String? systemInstruction;
  final lastUserIndex = messages.lastIndexWhere(
    (message) => message.role == MessageRole.user,
  );

  for (var i = 0; i < messages.length; i++) {
    final message = messages[i];
    if (message.role == MessageRole.system) {
      systemInstruction = message.content;
      continue;
    }

    final parts = <Map<String, dynamic>>[
      {'text': message.content},
    ];

    final currentAttachments = i == lastUserIndex ? attachments : null;
    if (message.role == MessageRole.user &&
        currentAttachments != null &&
        currentAttachments.isNotEmpty) {
      for (final attachment in currentAttachments) {
        parts.add({
          'inline_data': {
            'mime_type': attachment.mimeType,
            'data': attachment.path,
          },
        });
      }
    }

    contents.add({
      'role': message.role == MessageRole.user ? 'user' : 'model',
      'parts': parts,
    });
  }

  final request = <String, dynamic>{
    'contents': contents,
    'generationConfig': {
      'temperature': config.temperature,
      'maxOutputTokens': config.maxTokens,
      if (config.topP != null) 'topP': config.topP,
      if (config.topK != null) 'topK': config.topK,
      if (config.stopStrings.isNotEmpty) 'stopSequences': config.stopStrings,
    },
  };

  if (systemInstruction != null) {
    request['systemInstruction'] = {
      'parts': [
        {'text': systemInstruction},
      ],
    };
  }

  return request;
}

class AnthropicPayload {
  final String systemPrompt;
  final List<Map<String, dynamic>> messages;
  final Map<String, dynamic>? body;

  const AnthropicPayload({
    required this.systemPrompt,
    this.messages = const [],
    this.body,
  });
}
