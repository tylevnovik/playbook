import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'id_generator.dart';

class AvatarStorage {
  static Future<String?> persist(String? source) async {
    final value = source?.trim();
    if (value == null || value.isEmpty || kIsWeb) return value;

    if (value.startsWith('http://') ||
        value.startsWith('https://') ||
        value.startsWith('blob:')) {
      return value;
    }

    try {
      final directory = await _avatarDirectory();
      if (value.startsWith('data:image/')) {
        final comma = value.indexOf(',');
        if (comma == -1) return value;
        final header = value.substring(0, comma);
        final extension = _extensionForDataHeader(header);
        final bytes = base64Decode(value.substring(comma + 1));
        final target = File(
          p.join(directory.path, '${IdGenerator.generate()}$extension'),
        );
        await target.writeAsBytes(bytes, flush: true);
        return target.path;
      }

      final sourceFile = File(value);
      if (!await sourceFile.exists()) return value;
      final normalizedSource = p.normalize(sourceFile.absolute.path);
      final normalizedAvatarDir = p.normalize(directory.absolute.path);
      if (p.isWithin(normalizedAvatarDir, normalizedSource)) {
        return normalizedSource;
      }

      final extension = p.extension(normalizedSource).isEmpty
          ? '.png'
          : p.extension(normalizedSource);
      final target = File(
        p.join(directory.path, '${IdGenerator.generate()}$extension'),
      );
      await sourceFile.copy(target.path);
      return target.path;
    } catch (_) {
      return value;
    }
  }

  static Future<Directory> _avatarDirectory() async {
    final docs = await getApplicationDocumentsDirectory();
    final directory = Directory(p.join(docs.path, 'playbook_avatars'));
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory;
  }

  static String _extensionForDataHeader(String header) {
    final lower = header.toLowerCase();
    if (lower.contains('png')) return '.png';
    if (lower.contains('webp')) return '.webp';
    if (lower.contains('gif')) return '.gif';
    return '.jpg';
  }
}
