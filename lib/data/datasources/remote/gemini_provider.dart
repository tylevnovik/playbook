import 'dart:convert';
import 'package:dio/dio.dart';
import '../../../core/constants/app_constants.dart';
import '../../../domain/entities/message.dart';
import '../../../domain/entities/llm_config.dart';
import 'llm_provider.dart';
import 'provider_payloads.dart';
import 'provider_stream_parsers.dart';

class GeminiProvider implements LlmProvider {
  final Dio _dio;

  GeminiProvider({Dio? dio}) : _dio = dio ?? Dio();

  @override
  Future<ChatResponse> sendMessage({
    required List<Message> messages,
    required LlmConfig config,
    List<MessageAttachment>? attachments,
  }) async {
    final response = await _dio.post(
      _joinPath(
        _baseUrl(config),
        '/${_modelPath(config.model)}:generateContent?key=${Uri.encodeComponent(config.apiKey)}',
      ),
      options: Options(headers: {'Content-Type': 'application/json'}),
      data: jsonEncode(
        buildGeminiGenerateContentRequest(
          messages: messages,
          config: config,
          attachments: attachments,
        ),
      ),
    );

    final data = response.data;
    return ChatResponse(
      content: data['candidates'][0]['content']['parts'][0]['text'] as String,
      tokensUsed: data['usageMetadata']?['totalTokenCount'] as int?,
    );
  }

  @override
  Stream<ChatChunk> streamMessage({
    required List<Message> messages,
    required LlmConfig config,
    List<MessageAttachment>? attachments,
  }) async* {
    final response = await _dio.post(
      _joinPath(
        _baseUrl(config),
        '/${_modelPath(config.model)}:streamGenerateContent?alt=sse&key=${Uri.encodeComponent(config.apiKey)}',
      ),
      options: Options(
        headers: {'Content-Type': 'application/json'},
        responseType: ResponseType.stream,
      ),
      data: jsonEncode(
        buildGeminiGenerateContentRequest(
          messages: messages,
          config: config,
          attachments: attachments,
        ),
      ),
    );

    final stream = response.data.stream as Stream<List<int>>;
    yield* parseGeminiGenerateContentStream(stream);
  }

  String _baseUrl(LlmConfig config) {
    final value = config.baseUrl?.trim();
    if (value == null || value.isEmpty) {
      return AppConstants.defaultGeminiBaseUrl;
    }
    return value;
  }

  String _modelPath(String model) {
    final trimmed = model.trim();
    return trimmed.startsWith('models/') ? trimmed : 'models/$trimmed';
  }

  String _joinPath(String baseUrl, String path) {
    final normalized = baseUrl.trim().replaceFirst(RegExp(r'/+$'), '');
    return '$normalized$path';
  }
}
