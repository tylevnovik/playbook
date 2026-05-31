import 'dart:convert';
import 'package:dio/dio.dart';
import '../../../core/constants/app_constants.dart';
import '../../../domain/entities/message.dart';
import '../../../domain/entities/llm_config.dart';
import 'llm_provider.dart';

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
      data: jsonEncode(_buildRequest(messages, config, attachments)),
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
        '/${_modelPath(config.model)}:streamGenerateContent?key=${Uri.encodeComponent(config.apiKey)}',
      ),
      options: Options(
        headers: {'Content-Type': 'application/json'},
        responseType: ResponseType.stream,
      ),
      data: jsonEncode(_buildRequest(messages, config, attachments)),
    );

    final stream = response.data.stream as Stream<List<int>>;
    String buffer = '';

    await for (final text in utf8.decoder.bind(stream)) {
      buffer += text;

      final looksLikeSse = buffer
          .split('\n')
          .any((line) => line.trimLeft().startsWith('data:'));
      if (looksLikeSse) {
        final lines = buffer.split('\n');
        buffer = lines.removeLast();
        for (final line in lines) {
          final trimmed = line.trim();
          if (!trimmed.startsWith('data:')) continue;
          final data = trimmed.substring(5).trim();
          final decoded = _tryDecode(data);
          if (decoded == null) continue;
          for (final chunkText in _extractTexts(decoded)) {
            yield ChatChunk(content: chunkText);
          }
        }
      } else {
        final decoded = _tryDecode(buffer);
        if (decoded != null) {
          buffer = '';
          for (final chunkText in _extractTexts(decoded)) {
            yield ChatChunk(content: chunkText);
          }
        }
      }
    }

    final remaining = buffer.trim();
    if (remaining.isNotEmpty) {
      final decoded = _tryDecode(remaining);
      if (decoded != null) {
        for (final chunkText in _extractTexts(decoded)) {
          yield ChatChunk(content: chunkText);
        }
      }
    }
    yield const ChatChunk(content: '', isDone: true);
  }

  Map<String, dynamic> _buildRequest(
    List<Message> messages,
    LlmConfig config,
    List<MessageAttachment>? attachments,
  ) {
    final contents = <Map<String, dynamic>>[];
    String? systemInstruction;
    final lastUserIndex = messages.lastIndexWhere(
      (message) => message.role == MessageRole.user,
    );

    for (var i = 0; i < messages.length; i++) {
      final msg = messages[i];
      if (msg.role == MessageRole.system) {
        systemInstruction = msg.content;
      } else {
        final parts = <Map<String, dynamic>>[
          {'text': msg.content},
        ];

        final currentAttachments = i == lastUserIndex ? attachments : null;
        if (currentAttachments != null &&
            currentAttachments.isNotEmpty &&
            msg.role == MessageRole.user) {
          for (final a in currentAttachments) {
            parts.add({
              'inline_data': {'mime_type': a.mimeType, 'data': a.path},
            });
          }
        }

        contents.add({
          'role': msg.role == MessageRole.user ? 'user' : 'model',
          'parts': parts,
        });
      }
    }

    final request = <String, dynamic>{
      'contents': contents,
      'generationConfig': {
        'temperature': config.temperature,
        'maxOutputTokens': config.maxTokens,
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

  Object? _tryDecode(String text) {
    try {
      return jsonDecode(text);
    } catch (_) {
      return null;
    }
  }

  List<String> _extractTexts(Object? decoded) {
    final chunks = <String>[];
    if (decoded is List) {
      for (final item in decoded) {
        chunks.addAll(_extractTexts(item));
      }
      return chunks;
    }
    if (decoded is! Map) return chunks;
    final candidates = decoded['candidates'];
    if (candidates is! List) return chunks;
    for (final candidate in candidates) {
      if (candidate is! Map) continue;
      final content = candidate['content'];
      if (content is! Map) continue;
      final parts = content['parts'];
      if (parts is! List) continue;
      for (final part in parts) {
        if (part is Map && part['text'] is String) {
          chunks.add(part['text'] as String);
        }
      }
    }
    return chunks;
  }
}
