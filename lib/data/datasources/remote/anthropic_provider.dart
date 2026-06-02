import 'dart:convert';
import 'package:dio/dio.dart';
import '../../../core/constants/app_constants.dart';
import '../../../domain/entities/message.dart';
import '../../../domain/entities/llm_config.dart';
import 'llm_provider.dart';
import 'provider_payloads.dart';
import 'provider_stream_parsers.dart';

class AnthropicProvider implements LlmProvider {
  final Dio _dio;

  AnthropicProvider({Dio? dio}) : _dio = dio ?? Dio();

  @override
  Future<ChatResponse> sendMessage({
    required List<Message> messages,
    required LlmConfig config,
    List<MessageAttachment>? attachments,
  }) async {
    final payload = buildAnthropicMessagesRequest(
      messages: messages,
      config: config,
      attachments: attachments,
    );

    final response = await _dio.post(
      _joinVersionedPath(_baseUrl(config), '/v1/messages'),
      options: Options(
        headers: {
          'x-api-key': config.apiKey,
          'anthropic-version': '2023-06-01',
          'Content-Type': 'application/json',
        },
      ),
      data: jsonEncode(payload.body),
    );

    final data = response.data;
    return ChatResponse(
      content: data['content'][0]['text'] as String,
      tokensUsed:
          (data['usage']?['input_tokens'] as int? ?? 0) +
          (data['usage']?['output_tokens'] as int? ?? 0),
    );
  }

  @override
  Stream<ChatChunk> streamMessage({
    required List<Message> messages,
    required LlmConfig config,
    List<MessageAttachment>? attachments,
  }) async* {
    final payload = buildAnthropicMessagesRequest(
      messages: messages,
      config: config,
      attachments: attachments,
      stream: true,
    );

    final response = await _dio.post(
      _joinVersionedPath(_baseUrl(config), '/v1/messages'),
      options: Options(
        headers: {
          'x-api-key': config.apiKey,
          'anthropic-version': '2023-06-01',
          'Content-Type': 'application/json',
        },
        responseType: ResponseType.stream,
      ),
      data: jsonEncode(payload.body),
    );

    final stream = response.data.stream as Stream<List<int>>;
    yield* parseAnthropicMessagesStream(stream);
  }

  String _baseUrl(LlmConfig config) {
    final value = config.baseUrl?.trim();
    if (value == null || value.isEmpty) {
      return AppConstants.defaultAnthropicBaseUrl;
    }
    return value;
  }

  String _joinVersionedPath(String baseUrl, String path) {
    final normalized = baseUrl.trim().replaceFirst(RegExp(r'/+$'), '');
    if (normalized.endsWith('/v1') && path.startsWith('/v1/')) {
      return '$normalized${path.substring(3)}';
    }
    if (normalized.contains('/v1/')) {
      return '$normalized$path';
    }
    return '$normalized$path';
  }
}
