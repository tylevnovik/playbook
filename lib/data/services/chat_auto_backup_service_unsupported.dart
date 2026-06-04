import 'chat_session_export_service.dart';

class ChatAutoBackupService {
  const ChatAutoBackupService(ChatSessionExportService exportService);

  Future<String?> writeBackup(String chatId, {String? title}) async => null;
}
