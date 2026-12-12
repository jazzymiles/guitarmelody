import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Stores copies of imported files: sandbox grants need not survive a restart.
class LibraryStore {
  LibraryStore({Directory? directory}) : _overrideDirectory = directory;

  final Directory? _overrideDirectory;
  Directory? _resolvedDirectory;
  Future<void> _pendingPreferences = Future<void>.value();
  int _preferencesRevision = 0;
  int _bankCounter = 0;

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
              !e.uri.pathSegments.last.startsWith('.') &&
              !e.path.endsWith('.json') &&
              !e.path.endsWith('.tmp'),
        )
        .cast<File>()
        .toList();
    result.sort((a, b) => a.path.compareTo(b.path));
    return result;
  }

  /// Resolves a unique library filename when a *different* file collides with
  /// an existing filename, while reusing the name when re-importing identical bytes.
  Future<String> resolveImportName(String rawName, Uint8List bytes) async {
    final dir = await _directory();
    final base = sanitizeName(rawName);
    final dot = base.lastIndexOf('.');
    final stem = dot > 0 ? base.substring(0, dot) : base;
    final ext = dot > 0 ? base.substring(dot) : '';
    for (var copy = 1; ; copy++) {
      final name = copy == 1 ? base : '$stem ($copy)$ext';
      final file = File('${dir.path}/$name');
      final type = await FileSystemEntity.type(file.path, followLinks: false);
      if (type == FileSystemEntityType.notFound) return name;
      if (type != FileSystemEntityType.file) continue;
      try {
        if (await file.length() == bytes.length &&
            listEquals(await file.readAsBytes(), bytes)) {
          return name;
        }
      } on FileSystemException {
        // An unreadable file still owns its name. Try the next copy.
      }
    }
  }

  /// The sampler and preferences must see the same path for a bank's lifetime.
  /// A replacement gets a new file, even if its display name hasn't changed.
  Future<String> saveSoundFont(String name, Uint8List bytes) async {
    final dir = await _directory();
    final sfDir = await Directory(
      '${dir.path}/soundfonts',
    ).create(recursive: true);
    final extension = name.toLowerCase().endsWith('.dls') ? 'dls' : 'sf2';
    final id = '${DateTime.now().microsecondsSinceEpoch}-${++_bankCounter}';
    final file = File('${sfDir.path}/.bank-$id.$extension');
    await file.create(exclusive: true);
    try {
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } catch (_) {
      await discardManagedSoundFont(file.path);
      rethrow;
    }
  }

  Future<void> discardManagedSoundFont(String path) async {
    // A previous path can come from older or damaged preferences. Never
    // delete a user-selected source file, even if it has a matching name.
    final dir = _resolvedDirectory;
    final file = File(path);
    if (dir == null ||
        file.parent.path != '${dir.path}/soundfonts' ||
        !RegExp(
          r'^\.bank-\d+-\d+\.(sf2|dls)$',
        ).hasMatch(file.uri.pathSegments.last)) {
      return;
    }
    try {
      await file.delete();
    } on FileSystemException {
      // Best effort. Deletion must not invalidate an already selected bank.
    }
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
      final decoded = jsonDecode(
        await File('${dir.path}/preferences.json').readAsString(),
      );
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
      return {};
    } catch (_) {
      return {};
    }
  }

  Future<void> savePreferences(Map<String, dynamic> data) {
    final revision = ++_preferencesRevision;
    final payload = jsonEncode(data);
    final next = _pendingPreferences.catchError((_) {}).then((_) async {
      if (revision != _preferencesRevision) return;
      final dir = await _directory();
      if (revision != _preferencesRevision) return;
      final temp = File('${dir.path}/.preferences.json.tmp');
      await temp.writeAsString(payload, flush: true);
      if (revision != _preferencesRevision) {
        try {
          if (await temp.exists()) await temp.delete();
        } catch (_) {}
        return;
      }
      // No await between the revision check and publication. A shutdown
      // snapshot on this isolate must not race an already submitted rename.
      temp.renameSync('${dir.path}/preferences.json');
    });
    _pendingPreferences = next.catchError((_) {});
    return next;
  }

  /// Synchronous atomic write used during app shutdown / disposal.
  /// Advances [_preferencesRevision] so any older queued async write is cancelled.
  void savePreferencesSync(Map<String, dynamic> data) {
    ++_preferencesRevision;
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
