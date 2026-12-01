// Device storage. Snapshots and the offline queue are JSON files in the
// app support directory. A file has no row size limit, so queued photos
// fit. The session token is in the platform keychain or keystore.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

class DeviceStorage {
  DeviceStorage._();
  static final DeviceStorage instance = DeviceStorage._();

  static const _secure = FlutterSecureStorage();
  static const _sessionKey = 'fieldwork-session';
  Directory? _directory;
  Future<void> _writes = Future.value();

  Future<File> _file(String name) async {
    _directory ??= await getApplicationSupportDirectory();
    final safe = name.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return File('${_directory!.path}/$safe.json');
  }

  Future<Object?> read(String name) async {
    try {
      final file = await _file(name);
      if (!await file.exists()) return null;
      return jsonDecode(await file.readAsString());
    } on Exception {
      return null;
    }
  }

  /// Writes in order. A write goes to a temporary file first, so a crash
  /// cannot leave half a file.
  Future<void> write(String name, Object? value) {
    final next = _writes.then((_) async {
      final file = await _file(name);
      await file.parent.create(recursive: true);
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(jsonEncode(value), flush: true);
      await temp.rename(file.path);
    });
    _writes = next.catchError((_) {});
    return next;
  }

  Future<String?> readSession() => _secure.read(key: _sessionKey);
  Future<void> writeSession(String value) =>
      _secure.write(key: _sessionKey, value: value);
  Future<void> clearSession() => _secure.delete(key: _sessionKey);
}
