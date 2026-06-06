import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:playbook/core/constants/app_constants.dart';
import 'package:playbook/data/datasources/local/database_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class TestDatabaseScope {
  TestDatabaseScope._(this.directory);

  final Directory directory;

  String get path => p.join(directory.path, AppConstants.dbName);

  static Future<TestDatabaseScope> create(String prefix) async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;

    final directory = await Directory.systemTemp.createTemp(
      'playbook_${prefix}_',
    );
    await databaseFactory.setDatabasesPath(directory.path);
    return TestDatabaseScope._(directory);
  }

  Future<void> reset() async {
    await DatabaseService.close();
    await deleteDatabase(path);
  }

  Future<void> dispose() async {
    await reset();
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  }
}
