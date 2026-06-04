import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:playbook/data/datasources/remote/provider_payloads.dart';
import 'package:playbook/data/datasources/remote/provider_stream_parsers.dart';
import 'package:playbook/domain/entities/llm_config.dart';
import 'package:playbook/domain/entities/message.dart';

void main() {
  const config = LlmConfig(
    providerType: LlmProviderType.openai,
    apiKey: 'key',
    baseUrl: 'https://example.test/v1',
    model: 'test-model',
    contextWindow: 8000,
    maxTokens: 512,
    temperature: 0.4,
  );

  Stream<List<int>> byteChunks(List<String> chunks) async* {
    for (final chunk in chunks) {
      yield utf8.encode(chunk);
    }
  }

  test(
    'OpenAI stream parser handles split SSE events and done marker',
    () async {
      final stream = byteChunks([
        'data: {"choices":[{"delta":{"content":"Hel',
        'lo"}}]}\n\n',
        'data: {"choices":[{"delta":{"content":"!"}}]}\n\n',
        'data: [DONE]\n\n',
      ]);

      final chunks = await parseOpenAiChatStream(stream).toList();

      expect(chunks.map((chunk) => chunk.content), ['Hello', '!', '']);
      expect(chunks.last.isDone, isTrue);
    },
  );

  test('Anthropic stream parser reads content deltas', () async {
    final stream = byteChunks([
      'event: content_block_delta\n',
      'data: {"type":"content_block_delta","delta":{"text":"A"}}\n\n',
      'data: {"type":"content_block_delta","delta":{"text":"B"}}\n\n',
      'data: {"type":"message_stop"}\n\n',
    ]);

    final chunks = await parseAnthropicMessagesStream(stream).toList();

    expect(chunks.map((chunk) => chunk.content), ['A', 'B', '']);
    expect(chunks.last.isDone, isTrue);
  });

  test('Gemini stream parser extracts candidate text from SSE data', () async {
    final stream = byteChunks([
      'data: {"candidates":[{"content":{"parts":[{"text":"你',
      '好"}]}}]}\n\n',
    ]);

    final chunks = await parseGeminiGenerateContentStream(stream).toList();

    expect(chunks.map((chunk) => chunk.content), ['你好', '']);
    expect(chunks.last.isDone, isTrue);
  });

  test(
    'stream parser reports invalid provider JSON instead of swallowing it',
    () async {
      final stream = byteChunks(['data: {not-json}\n\n']);

      expect(
        () => parseOpenAiChatStream(stream).toList(),
        throwsA(isA<ProviderStreamParseException>()),
      );
    },
  );

  test('provider payloads attach images only to the latest user message', () {
    final messages = [
      Message(
        id: 'system',
        chatId: 'chat1',
        role: MessageRole.system,
        content: 'system',
        createdAt: DateTime(2026),
      ),
      Message(
        id: 'user1',
        chatId: 'chat1',
        role: MessageRole.user,
        content: 'first',
        createdAt: DateTime(2026),
      ),
      Message(
        id: 'assistant1',
        chatId: 'chat1',
        role: MessageRole.assistant,
        content: 'reply',
        createdAt: DateTime(2026),
      ),
      Message(
        id: 'user2',
        chatId: 'chat1',
        role: MessageRole.user,
        content: 'second',
        createdAt: DateTime(2026),
      ),
    ];
    const attachments = [
      MessageAttachment(path: 'abc123', mimeType: 'image/png'),
    ];

    final openAi = buildOpenAiChatRequest(
      messages: messages,
      config: config,
      attachments: attachments,
      stream: true,
    );
    final openAiMessages = openAi['messages'] as List;

    expect(openAi['stream'], isTrue);
    expect(openAiMessages[1]['content'], 'first');
    expect(openAiMessages[3]['content'], isA<List>());
    expect(
      openAiMessages[3]['content'][1]['image_url']['url'],
      'data:image/png;base64,abc123',
    );

    final anthropic = buildAnthropicMessagesRequest(
      messages: messages,
      config: config,
      attachments: attachments,
      stream: true,
    ).body!;
    final anthropicMessages = anthropic['messages'] as List;
    expect(anthropic['system'], 'system');
    expect(anthropicMessages[0]['content'], 'first');
    expect(anthropicMessages[2]['content'][1]['source']['data'], 'abc123');

    final gemini = buildGeminiGenerateContentRequest(
      messages: messages,
      config: config,
      attachments: attachments,
    );
    final contents = gemini['contents'] as List;
    expect(gemini['systemInstruction']['parts'][0]['text'], 'system');
    expect(contents[0]['parts'], [
      {'text': 'first'},
    ]);
    expect(contents[2]['parts'][1]['inline_data']['data'], 'abc123');
  });

  test('provider payloads include preset stop strings', () {
    final configWithStops = config.copyWith(
      stopStrings: const ['<|im_end|>', '###'],
    );
    final messages = [
      Message(
        id: 'user1',
        chatId: 'chat1',
        role: MessageRole.user,
        content: 'hello',
        createdAt: DateTime(2026),
      ),
    ];

    final openAi = buildOpenAiChatRequest(
      messages: messages,
      config: configWithStops,
    );
    expect(openAi['stop'], ['<|im_end|>', '###']);

    final anthropic = buildAnthropicMessagesRequest(
      messages: messages,
      config: configWithStops,
    ).body!;
    expect(anthropic['stop_sequences'], ['<|im_end|>', '###']);

    final gemini = buildGeminiGenerateContentRequest(
      messages: messages,
      config: configWithStops,
    );
    expect(gemini['generationConfig']['stopSequences'], ['<|im_end|>', '###']);
  });

  test('provider payloads include sampler controls where supported', () {
    final samplerConfig = config.copyWith(
      topP: 0.9,
      topK: 40,
      minP: 0.05,
      frequencyPenalty: 0.2,
      presencePenalty: -0.1,
      repetitionPenalty: 1.12,
      seed: 1234,
      logitBias: const {'123': -5.0, '456': 2.0},
      logprobs: true,
      topLogprobs: 5,
      reasoningEffort: 'medium',
    );
    final messages = [
      Message(
        id: 'user1',
        chatId: 'chat1',
        role: MessageRole.user,
        content: 'hello',
        createdAt: DateTime(2026),
      ),
    ];

    final openAi = buildOpenAiChatRequest(
      messages: messages,
      config: samplerConfig,
    );
    expect(openAi['top_p'], 0.9);
    expect(openAi['min_p'], 0.05);
    expect(openAi['frequency_penalty'], 0.2);
    expect(openAi['presence_penalty'], -0.1);
    expect(openAi['repetition_penalty'], 1.12);
    expect(openAi['seed'], 1234);
    expect(openAi['logit_bias'], {'123': -5.0, '456': 2.0});
    expect(openAi['logprobs'], isTrue);
    expect(openAi['top_logprobs'], 5);
    expect(openAi['reasoning_effort'], 'medium');
    expect(openAi['top_k'], 40);

    final anthropic = buildAnthropicMessagesRequest(
      messages: messages,
      config: samplerConfig.copyWith(providerType: LlmProviderType.anthropic),
    ).body!;
    expect(anthropic['top_p'], 0.9);
    expect(anthropic['top_k'], 40);
    expect(anthropic.containsKey('min_p'), isFalse);
    expect(anthropic.containsKey('frequency_penalty'), isFalse);
    expect(anthropic.containsKey('repetition_penalty'), isFalse);
    expect(anthropic.containsKey('seed'), isFalse);
    expect(anthropic.containsKey('logit_bias'), isFalse);
    expect(anthropic.containsKey('logprobs'), isFalse);
    expect(anthropic.containsKey('reasoning_effort'), isFalse);

    final gemini = buildGeminiGenerateContentRequest(
      messages: messages,
      config: samplerConfig.copyWith(providerType: LlmProviderType.gemini),
    );
    expect(gemini['generationConfig']['topP'], 0.9);
    expect(gemini['generationConfig']['topK'], 40);
  });

  test('OpenAI payloads include valid tool-calling controls', () {
    final toolConfig = config.copyWith(
      toolChoice: 'required',
      parallelToolCalls: false,
      toolsJson:
          '[{"type":"function","function":{"name":"lookup","description":"Lookup","parameters":{"type":"object","properties":{"query":{"type":"string"}},"required":["query"]}}}]',
    );
    final messages = [
      Message(
        id: 'user1',
        chatId: 'chat1',
        role: MessageRole.user,
        content: 'lookup this',
        createdAt: DateTime(2026),
      ),
    ];

    final openAi = buildOpenAiChatRequest(
      messages: messages,
      config: toolConfig,
    );
    final tools = openAi['tools'] as List;
    final function = tools.single['function'] as Map;

    expect(openAi['tool_choice'], 'required');
    expect(openAi['parallel_tool_calls'], isFalse);
    expect(function['name'], 'lookup');
    expect(function['parameters']['properties']['query']['type'], 'string');
  });

  test('OpenAI payloads ignore invalid tools JSON safely', () {
    final messages = [
      Message(
        id: 'user1',
        chatId: 'chat1',
        role: MessageRole.user,
        content: 'hello',
        createdAt: DateTime(2026),
      ),
    ];

    final invalidTools = buildOpenAiChatRequest(
      messages: messages,
      config: config.copyWith(
        toolChoice: 'required',
        parallelToolCalls: true,
        toolsJson: '{not-json}',
      ),
    );

    expect(invalidTools.containsKey('tools'), isFalse);
    expect(invalidTools.containsKey('tool_choice'), isFalse);
    expect(invalidTools.containsKey('parallel_tool_calls'), isFalse);

    final disabledTools = buildOpenAiChatRequest(
      messages: messages,
      config: config.copyWith(toolChoice: 'none'),
    );
    expect(disabledTools['tool_choice'], 'none');
    expect(disabledTools.containsKey('tools'), isFalse);
  });
}
