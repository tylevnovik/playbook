import '../../domain/entities/character.dart';

class QuickReplyVariableExpander {
  static String expand(
    String template, {
    required String username,
    required List<Character> characters,
    DateTime? now,
  }) {
    final currentTime = now ?? DateTime.now();
    final characterNames = characters
        .map((character) => character.name.trim())
        .where((name) => name.isNotEmpty)
        .toList();
    final primaryCharacter = characterNames.isEmpty
        ? 'Character'
        : characterNames.first;

    return template
        .replaceAll('{{user}}', username)
        .replaceAll('{{char}}', primaryCharacter)
        .replaceAll('{{characters}}', characterNames.join(', '))
        .replaceAll('{{date}}', _formatDate(currentTime))
        .replaceAll('{{time}}', _formatTime(currentTime));
  }

  static String _formatDate(DateTime value) {
    return '${value.year.toString().padLeft(4, '0')}-'
        '${value.month.toString().padLeft(2, '0')}-'
        '${value.day.toString().padLeft(2, '0')}';
  }

  static String _formatTime(DateTime value) {
    return '${value.hour.toString().padLeft(2, '0')}:'
        '${value.minute.toString().padLeft(2, '0')}';
  }
}
