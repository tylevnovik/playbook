import 'dart:convert';

import 'llm_provider.dart';

class ProviderStreamParseException implements Exception {
  final String provider;
  final String payload;

  const ProviderStreamParseException(this.provider, this.payload);

  @override
  String toString() {
    final preview = payload.length > 160
        ? '${payload.substring(0, 157)}...'
        : payload;
    return 'Failed to parse $provider stream payload: $preview';
  }
}

Stream<ChatChunk> parseOpenAiChatStream(Stream<List<int>> stream) async* {
  await for (final data in decodeSseData(stream)) {
    if (data == '[DONE]') {
      yield const ChatChunk(content: '', isDone: true);
      return;
    }

    final decoded = _decodeJson(data, provider: 'OpenAI');
    if (decoded is! Map) continue;
    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty || choices.first is! Map) {
      continue;
    }
    final delta = (choices.first as Map)['delta'];
    if (delta is Map && delta['content'] is String) {
      yield ChatChunk(content: delta['content'] as String);
    }
  }
}

Stream<ChatChunk> parseAnthropicMessagesStream(
  Stream<List<int>> stream,
) async* {
  await for (final data in decodeSseData(stream)) {
    final decoded = _decodeJson(data, provider: 'Anthropic');
    if (decoded is! Map) continue;
    final type = decoded['type'];
    if (type == 'content_block_delta') {
      final delta = decoded['delta'];
      if (delta is Map && delta['text'] is String) {
        yield ChatChunk(content: delta['text'] as String);
      }
    } else if (type == 'message_stop') {
      yield const ChatChunk(content: '', isDone: true);
      return;
    }
  }
}

Stream<ChatChunk> parseGeminiGenerateContentStream(
  Stream<List<int>> stream,
) async* {
  await for (final chunk in parseGeminiSseStream(stream)) {
    yield chunk;
  }
  yield const ChatChunk(content: '', isDone: true);
}

Stream<ChatChunk> parseGeminiSseStream(Stream<List<int>> stream) async* {
  await for (final data in decodeSseData(stream)) {
    final decoded = _decodeJson(data, provider: 'Gemini');
    for (final text in extractGeminiTexts(decoded)) {
      yield ChatChunk(content: text);
    }
  }
}

Stream<String> decodeSseData(Stream<List<int>> stream) async* {
  var buffer = '';
  final dataLines = <String>[];

  await for (final text in utf8.decoder.bind(stream)) {
    buffer += text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = buffer.split('\n');
    buffer = lines.removeLast();

    for (final rawLine in lines) {
      final line = rawLine.trimRight();
      if (line.isEmpty) {
        if (dataLines.isNotEmpty) {
          yield dataLines.join('\n');
          dataLines.clear();
        }
        continue;
      }
      if (line.startsWith(':')) continue;
      if (line.startsWith('data:')) {
        dataLines.add(line.substring(5).trimLeft());
      }
    }
  }

  if (buffer.isNotEmpty) {
    for (final rawLine in buffer.split('\n')) {
      final line = rawLine.trimRight();
      if (line.isEmpty) {
        if (dataLines.isNotEmpty) {
          yield dataLines.join('\n');
          dataLines.clear();
        }
        continue;
      }
      if (line.startsWith('data:')) {
        dataLines.add(line.substring(5).trimLeft());
      }
    }
  }
  if (dataLines.isNotEmpty) {
    yield dataLines.join('\n');
  }
}

List<String> extractGeminiTexts(Object? decoded) {
  final chunks = <String>[];
  if (decoded is List) {
    for (final item in decoded) {
      chunks.addAll(extractGeminiTexts(item));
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

Object? _decodeJson(String payload, {required String provider}) {
  try {
    return jsonDecode(payload);
  } catch (_) {
    throw ProviderStreamParseException(provider, payload);
  }
}
