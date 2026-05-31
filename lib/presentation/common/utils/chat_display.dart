import '../../../core/localization/app_localizations.dart';
import '../../../domain/entities/character.dart';
import '../../../domain/entities/chat.dart';

String chatDisplayTitle(Chat chat, AppLocalizations loc) {
  final title = chat.title?.trim();
  if (title != null && title.isNotEmpty) {
    return title;
  }
  return loc.get('unnamedChat');
}

String chatParticipantSubtitle(
  List<Character> participants,
  AppLocalizations loc,
) {
  if (participants.isEmpty) {
    return loc.get('noParticipants');
  }
  if (participants.length == 1) {
    return participants.first.name;
  }
  return loc
      .get('groupChatCount')
      .replaceAll('{count}', '${participants.length}');
}

String? chatDisplayAvatar(List<Character> participants) {
  if (participants.isEmpty) {
    return null;
  }
  return participants.first.avatarPath;
}
