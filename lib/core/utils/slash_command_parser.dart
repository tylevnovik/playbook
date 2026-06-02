import '../../domain/entities/character.dart';
import '../../domain/entities/persona.dart';

class SlashCommandResult {
  final String content;
  final String? senderId;

  const SlashCommandResult({required this.content, required this.senderId});
}

class SlashCommandParser {
  static SlashCommandResult? parse(
    String input, {
    required List<Character> characters,
    required List<UserPersona> personas,
    required String defaultPersonaId,
  }) {
    final trimmed = input.trim();
    if (!trimmed.startsWith('/')) return null;

    final commandEnd = trimmed.indexOf(RegExp(r'\s'));
    final command =
        (commandEnd == -1
                ? trimmed.substring(1)
                : trimmed.substring(1, commandEnd))
            .toLowerCase();
    final rest = commandEnd == -1 ? '' : trimmed.substring(commandEnd).trim();

    return switch (command) {
      'dm' || 'narrator' => SlashCommandResult(content: rest, senderId: 'dm'),
      'user' || 'you' => SlashCommandResult(content: rest, senderId: null),
      'as' => _parseAs(rest, characters, personas, defaultPersonaId),
      _ => null,
    };
  }

  static SlashCommandResult? _parseAs(
    String rest,
    List<Character> characters,
    List<UserPersona> personas,
    String defaultPersonaId,
  ) {
    final targetAndContent = _splitTargetAndContent(rest);
    if (targetAndContent == null) return null;

    final senderId = _resolveSenderId(
      targetAndContent.target,
      characters,
      personas,
      defaultPersonaId,
    );
    if (senderId == _unknownSender) return null;

    return SlashCommandResult(
      content: targetAndContent.content,
      senderId: senderId as String?,
    );
  }

  static _TargetAndContent? _splitTargetAndContent(String rest) {
    final trimmed = rest.trim();
    if (trimmed.isEmpty) return null;

    if (trimmed.startsWith('"')) {
      final closeQuote = trimmed.indexOf('"', 1);
      if (closeQuote <= 1) return null;
      final target = trimmed.substring(1, closeQuote).trim();
      final content = trimmed.substring(closeQuote + 1).trim();
      if (target.isEmpty || content.isEmpty) return null;
      return _TargetAndContent(target: target, content: content);
    }

    final colon = trimmed.indexOf(':');
    if (colon > 0) {
      final target = trimmed.substring(0, colon).trim();
      final content = trimmed.substring(colon + 1).trim();
      if (target.isEmpty || content.isEmpty) return null;
      return _TargetAndContent(target: target, content: content);
    }

    final firstSpace = trimmed.indexOf(RegExp(r'\s'));
    if (firstSpace <= 0) return null;
    final target = trimmed.substring(0, firstSpace).trim();
    final content = trimmed.substring(firstSpace).trim();
    if (target.isEmpty || content.isEmpty) return null;
    return _TargetAndContent(target: target, content: content);
  }

  static Object? _resolveSenderId(
    String target,
    List<Character> characters,
    List<UserPersona> personas,
    String defaultPersonaId,
  ) {
    final normalized = target.toLowerCase().trim();
    if (normalized == 'dm' || normalized == 'narrator' || normalized == '旁白') {
      return 'dm';
    }
    if (normalized == 'user' ||
        normalized == 'you' ||
        normalized == defaultPersonaId.toLowerCase()) {
      return null;
    }

    for (final persona in personas) {
      if (persona.id == defaultPersonaId) continue;
      if (persona.id.toLowerCase() == normalized ||
          persona.name.toLowerCase() == normalized) {
        return 'persona:${persona.id}';
      }
    }

    for (final character in characters) {
      if (character.id.toLowerCase() == normalized ||
          character.name.toLowerCase() == normalized) {
        return character.id;
      }
    }

    return _unknownSender;
  }
}

class _TargetAndContent {
  final String target;
  final String content;

  const _TargetAndContent({required this.target, required this.content});
}

const Object _unknownSender = Object();
