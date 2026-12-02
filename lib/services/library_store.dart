import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// Stores copies of imported files: sandbox grants need not survive a restart.
class LibraryStore {
  LibraryStore({Directory? directory}) : _overrideDirectory = directory;

  final Directory? _overrideDirectory;
  Directory? _resolvedDirectory;
  Future<void> _pendingPreferences = Future<void>.value();

  /// Preserves macOS NFD combining marks (e.g. й, ё) and common title symbols
  /// while stripping path separators and hidden/reserved filenames.
  static String sanitizeName(String name) {
    final base = name.replaceAll(RegExp(r'^.*[/\\]'), '');
    var safe = base.replaceAll(
      RegExp(
        r'[^\p{L}\p{M}\p{N} ._()\-—–\[\],+#!&'
        "'"
        r']',
        unicode: true,
      ),
      '_',
    );
    safe = safe.trim();
    if (safe.isEmpty || safe == '.' || safe == '..') {
      safe = 'tab';
    } else if (safe.startsWith('.')) {
      safe = '_${safe.substring(1)}';
    }
    if (safe.toLowerCase().endsWith('.json') ||
        safe.toLowerCase().endsWith('.tmp')) {
      safe = '${safe}_tab';
    }
    return safe;
  }

  Future<Directory> _directory() async {
    final override = _overrideDirectory;
    if (override != null) {
      final created = await override.create(recursive: true);
      _resolvedDirectory = created;
      return created;
    }
    if (_resolvedDirectory != null) return _resolvedDirectory!;
    final support = await getApplicationSupportDirectory();
    final dir = Directory('${support.path}/library');
    final created = await dir.create(recursive: true);
    _resolvedDirectory = created;
    return created;
  }

  Future<List<File>> files() async {
    final dir = await _directory();
    final result = await dir
        .list()
        .where(
          (e) =>
              e is File &&
              !e.path.endsWith('.json') &&
              !e.path.endsWith('.tmp'),
        )
        .cast<File>()
        .toList();
    result.sort((a, b) => a.path.compareTo(b.path));
    return result;
  }

  Future<String> saveSoundFont(String name, Uint8List bytes) async {
    final dir = await _directory();
    final sfDir = await Directory(
      '${dir.path}/soundfonts',
    ).create(recursive: true);
    final safeName = sanitizeName(name);
    final targetPath = '${sfDir.path}/$safeName';
    final temp = File('${sfDir.path}/.$safeName.tmp');
    await temp.writeAsBytes(bytes, flush: true);
    await temp.rename(targetPath);
    return targetPath;
  }

  Future<String> save(String name, Uint8List bytes) async {
    final dir = await _directory();
    final safeName = sanitizeName(name);
    final temp = File('${dir.path}/.$safeName.tmp');
    await temp.writeAsBytes(bytes, flush: true);
    await temp.rename('${dir.path}/$safeName');
    return safeName;
  }

  Future<Map<String, dynamic>> preferences() async {
    try {
      final dir = await _directory();
      return jsonDecode(
            await File('${dir.path}/preferences.json').readAsString(),
          )
          as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  Future<void> savePreferences(Map<String, dynamic> data) {
    final payload = jsonEncode(data);
    final next = _pendingPreferences.catchError((_) {}).then((_) async {
      final dir = await _directory();
      final temp = File('${dir.path}/.preferences.json.tmp');
      await temp.writeAsString(payload, flush: true);
      await temp.rename('${dir.path}/preferences.json');
    });
    _pendingPreferences = next.catchError((_) {});
    return next;
  }

  /// Synchronous atomic write used during app shutdown / disposal so pending
  /// preference changes are guaranteed to hit disk before process exit.
  void savePreferencesSync(Map<String, dynamic> data) {
    final dir = _resolvedDirectory ?? _overrideDirectory;
    if (dir == null) return;
    try {
      dir.createSync(recursive: true);
      final temp = File('${dir.path}/.preferences.json.sync.tmp');
      temp.writeAsStringSync(jsonEncode(data), flush: true);
      temp.renameSync('${dir.path}/preferences.json');
    } catch (_) {
      // Best-effort synchronous flush on shutdown.
    }
  }
}
