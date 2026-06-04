import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'chat_session_export_service.dart';

class ChatAutoBackupService {
  final ChatSessionExportService _exportService;

  const ChatAutoBackupService(this._exportService);

  Future<String?> writeBackup(String chatId, {String? title}) async {
    final content = await _exportService.exportAutoBackup(chatId);
    final supportDirectory = await getApplicationSupportDirectory();
    final backupDirectory = Directory(
      p.join(supportDirectory.path, 'playbook_chat_backups'),
    );
    await backupDirectory.create(recursive: true);
    final fileName = ChatSessionExportService.autoBackupFileName(
      chatId: chatId,
      title: title,
    );
    final file = File(p.join(backupDirectory.path, fileName));
    await file.writeAsString(content);
    return file.path;
  }
}
