import 'dart:io';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:saf_util/saf_util.dart';
// ignore: implementation_imports
import 'package:saf_util/saf_util_platform_interface.dart';

import 'app_text.dart';
import 'platform_kind.dart';
import 'settings_store.dart';

const MethodChannel _kIoChannel = MethodChannel('laf/io');

class LocalEntry {
  final String name;
  final String id;
  final bool isDir;
  final int size;

  /// 수정 시각(ms). 모르면 null.
  final int? mtimeMs;

  /// 만든 시각(ms). 모르면 null.
  final int? ctimeMs;

  const LocalEntry({
    required this.name,
    required this.id,
    required this.isDir,
    this.size = 0,
    this.mtimeMs,
    this.ctimeMs,
  });
}

abstract class LocalFsSource {
  String get kind; // 'saf' | 'direct' | 'media' | 'net'
  String get rootLabel;

  /// 파일 이름 변경/삭제/폴더 만들기를 허용하는가.
  bool get canMutate => true;

  Future<List<LocalEntry>> list(String id);
  Future<String> readToCache(String id, String name);
  Future<void> rename(String id, bool isDir, String newName);
  Future<void> delete(String id, bool isDir);
  Future<void> createDir(String parentId, String name);

  /// 파일의 일부만 읽는다(앞부분 헤더 확인용). 지원하지 않으면 null.
  ///
  /// 네트워크에서 큰 사진의 비율을 알기 위해 전체를 받지 않아도 되게 한다.
  Future<Uint8List?> readRange(String id, int offset, int length) async => null;

  /// 서버가 직접 주는 작은 썸네일 바이트(지원하지 않으면 null).
  ///
  /// Google Drive처럼 썸네일 API가 있는 저장공간만 값을 준다. 값이 없으면
  /// 호출측은 전체 파일을 받아 축소하는 기존 경로를 쓴다.
  Future<Uint8List?> thumbBytes(String id, {int size = 400}) async => null;

  /// 다른 폴더로 옮긴다(지원하지 않는 저장공간은 예외).
  Future<void> move(String id, bool isDir, String destDirId) =>
      throw UnsupportedError(tr('이 저장공간은 이동을 지원하지 않습니다'));

  /// 다른 폴더로 복사한다(지원하지 않는 저장공간은 예외).
  Future<void> copy(String id, bool isDir, String destDirId) =>
      throw UnsupportedError(tr('이 저장공간은 복사를 지원하지 않습니다'));
  Future<List<LocalEntry>> search(
    String rootId,
    String query, {
    int limit = 300,
  });

  /// 소스가 쥔 자원을 정리한다(기본은 아무것도 하지 않는다).
  void dispose() {}
}

String _safeName(String name) => name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');

/// SAF 문서 uri의 부모 uri(없으면 빈 문자열).
String _parentUriOf(String uri) {
  final int i = uri.lastIndexOf('/');
  if (i <= 0) return '';
  final String parent = uri.substring(0, i);
  // document/primary%3ADir%2FFile → document/primary%3ADir
  final int enc = parent.lastIndexOf('%2F');
  return enc > 0 ? parent.substring(0, enc) : parent;
}

/// 폴더를 상위까지 통째로 복사한다(직접 접근 소스 전용).
Future<void> _copyDirRecursive(Directory src, String target) async {
  await Directory(target).create(recursive: true);
  await for (final FileSystemEntity e in src.list(followLinks: false)) {
    final String name = e.path.split(Platform.pathSeparator).last;
    final String dest = '$target${Platform.pathSeparator}$name';
    if (e is Directory) {
      await _copyDirRecursive(e, dest);
    } else if (e is File) {
      await e.copy(dest);
    }
  }
}

int _sortEntries(LocalEntry a, LocalEntry b) {
  if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
  return a.name.toLowerCase().compareTo(b.name.toLowerCase());
}

/// Full filesystem access via `dart:io` (requires MANAGE_EXTERNAL_STORAGE).
class DirectFsSource implements LocalFsSource {
  @override
  String get kind => 'direct';

  @override
  bool get canMutate => true;

  @override
  void dispose() {}

  @override
  String get rootLabel => tr('내 기기');

  /// 로컬 루트.
  ///
  /// 안드로이드는 공용 저장소, iOS는 앱 샌드박스의 Documents(파일 앱으로 넣은
  /// 책·사진이 여기 온다). iOS에는 전체 파일 접근 개념이 없다.
  static String get root {
    if (isIOS) {
      final String home = Platform.environment['HOME'] ?? '';
      return home.isEmpty
          ? Directory.systemTemp.path
          : '$home${Platform.pathSeparator}Documents';
    }
    return '/storage/emulated/0';
  }

  /// Requests MANAGE_EXTERNAL_STORAGE and returns whether it was granted.
  ///
  /// iOS는 앱 샌드박스만 보므로 항상 허용으로 본다.
  static Future<bool> requestAccess() async {
    if (isIOS) return true;
    PermissionStatus status = await Permission.manageExternalStorage.status;
    if (!status.isGranted) {
      status = await Permission.manageExternalStorage.request();
    }
    return status.isGranted;
  }

  @override
  Future<List<LocalEntry>> list(String id) async {
    final List<LocalEntry> entries = <LocalEntry>[];
    final Directory dir = Directory(id);
    await for (final FileSystemEntity e in dir.list(followLinks: false)) {
      final String name = e.path.split(Platform.pathSeparator).last;
      if (name.startsWith('.')) continue;
      final bool isDir = e is Directory;
      int size = 0;
      int? mtimeMs;
      if (e is File) {
        try {
          size = await e.length();
        } catch (_) {}
      }
      try {
        final FileStat stat = await e.stat();
        mtimeMs = stat.modified.millisecondsSinceEpoch;
      } catch (_) {}
      entries.add(
        LocalEntry(
          name: name,
          id: e.path,
          isDir: isDir,
          size: size,
          mtimeMs: mtimeMs,
        ),
      );
    }
    entries.sort(_sortEntries);
    return entries;
  }

  @override
  Future<String> readToCache(String id, String name) async {
    final Directory dir = Directory.systemTemp.createTempSync('laf_fs_');
    final File dest = File(
      '${dir.path}${Platform.pathSeparator}${_safeName(name)}',
    );
    await File(id).copy(dest.path);
    return dest.path;
  }

  @override
  Future<void> rename(String id, bool isDir, String newName) async {
    final String parent = File(id).parent.path;
    final String target = '$parent${Platform.pathSeparator}$newName';
    if (isDir) {
      await Directory(id).rename(target);
    } else {
      await File(id).rename(target);
    }
  }

  @override
  Future<void> delete(String id, bool isDir) async {
    if (isDir) {
      await Directory(id).delete(recursive: true);
    } else {
      await File(id).delete();
    }
  }

  @override
  Future<void> createDir(String parentId, String name) async {
    await Directory('$parentId${Platform.pathSeparator}$name').create();
  }

  @override
  Future<Uint8List?> readRange(String id, int offset, int length) async {
    final File f = File(id);
    if (!f.existsSync()) return null;
    RandomAccessFile? raf;
    try {
      raf = await f.open();
      final int size = await raf.length();
      final int start = offset < 0 ? 0 : offset;
      if (start >= size) return Uint8List(0);
      final int want = length.clamp(0, size - start);
      await raf.setPosition(start);
      return await raf.read(want);
    } catch (_) {
      return null;
    } finally {
      try {
        await raf?.close();
      } catch (_) {}
    }
  }

  /// 직접 접근 파일에는 서버 썸네일이 없다(파일을 그대로 읽는다).
  @override
  Future<Uint8List?> thumbBytes(String id, {int size = 400}) async => null;

  @override
  Future<void> move(String id, bool isDir, String destDirId) async {
    final String name = id.split(Platform.pathSeparator).last;
    final String target = '$destDirId${Platform.pathSeparator}$name';
    if (File(target).existsSync() || Directory(target).existsSync()) {
      throw Exception(tr('같은 이름이 이미 있습니다'));
    }
    try {
      if (isDir) {
        await Directory(id).rename(target);
      } else {
        await File(id).rename(target);
      }
    } on FileSystemException {
      // 다른 볼륨이면 복사한 뒤 원본을 지운다.
      await copy(id, isDir, destDirId);
      await delete(id, isDir);
    }
  }

  @override
  Future<void> copy(String id, bool isDir, String destDirId) async {
    final String name = id.split(Platform.pathSeparator).last;
    final String target = '$destDirId${Platform.pathSeparator}$name';
    if (File(target).existsSync() || Directory(target).existsSync()) {
      throw Exception(tr('같은 이름이 이미 있습니다'));
    }
    if (isDir) {
      await _copyDirRecursive(Directory(id), target);
    } else {
      await File(id).copy(target);
    }
  }

  @override
  Future<List<LocalEntry>> search(
    String rootId,
    String query, {
    int limit = 300,
  }) async {
    final String q = query.toLowerCase();
    final List<LocalEntry> out = <LocalEntry>[];
    final List<String> stack = <String>[rootId];
    int scanned = 0;
    while (stack.isNotEmpty && out.length < limit && scanned < 30000) {
      final String cur = stack.removeLast();
      List<FileSystemEntity> items;
      try {
        items = await Directory(cur).list(followLinks: false).toList();
      } catch (_) {
        continue;
      }
      for (final FileSystemEntity e in items) {
        scanned++;
        final String name = e.path.split(Platform.pathSeparator).last;
        if (e is Directory) stack.add(e.path);
        if (name.toLowerCase().contains(q)) {
          out.add(LocalEntry(name: name, id: e.path, isDir: e is Directory));
          if (out.length >= limit) break;
        }
      }
    }
    out.sort(_sortEntries);
    return out;
  }
}

/// A folder tree granted through the Storage Access Framework.
class SafFsSource implements LocalFsSource {
  SafFsSource(this.rootUri, this.rootLabelValue);

  final SafUtil _saf = SafUtil();
  final String rootUri;
  final String rootLabelValue;

  /// Picks a folder (SAF) and returns it as a root [LocalEntry].
  static Future<LocalEntry?> open() async {
    final SafDocumentFile? f = await SafUtil().pickDirectory(
      writePermission: true,
      persistablePermission: true,
    );
    if (f == null) return null;
    return LocalEntry(name: f.name, id: f.uri, isDir: true);
  }

  @override
  String get kind => 'saf';

  @override
  bool get canMutate => true;

  @override
  void dispose() {}

  @override
  String get rootLabel => rootLabelValue;

  @override
  Future<List<LocalEntry>> list(String id) async {
    final List<SafDocumentFile> files = await _saf.list(id);
    final List<LocalEntry> entries = files
        .where((SafDocumentFile f) => !f.name.startsWith('.'))
        .map(
          (SafDocumentFile f) => LocalEntry(
            name: f.name,
            id: f.uri,
            isDir: f.isDir,
            size: f.length < 0 ? 0 : f.length,
            mtimeMs: f.lastModified > 0 ? f.lastModified : null,
          ),
        )
        .toList();
    entries.sort(_sortEntries);
    return entries;
  }

  @override
  Future<String> readToCache(String id, String name) async {
    final Uint8List? bytes = await _kIoChannel.invokeMethod<Uint8List>(
      'readBytes',
      <String, dynamic>{'uri': id},
    );
    if (bytes == null) {
      throw Exception(tr('파일을 읽을 수 없습니다'));
    }
    final Directory dir = Directory.systemTemp.createTempSync('laf_fs_');
    final File dest = File(
      '${dir.path}${Platform.pathSeparator}${_safeName(name)}',
    );
    await dest.writeAsBytes(bytes, flush: true);
    return dest.path;
  }

  @override
  Future<void> rename(String id, bool isDir, String newName) async {
    await _saf.rename(id, isDir, newName);
  }

  @override
  Future<void> delete(String id, bool isDir) async {
    await _saf.delete(id, isDir);
  }

  @override
  Future<void> createDir(String parentId, String name) async {
    await _saf.mkdirp(parentId, <String>[name]);
  }

  @override
  Future<Uint8List?> readRange(String id, int offset, int length) async => null;

  /// SAF 문서에는 서버 썸네일이 없다.
  @override
  Future<Uint8List?> thumbBytes(String id, {int size = 400}) async => null;
  @override
  Future<void> move(String id, bool isDir, String destDirId) async {
    await _saf.moveTo(id, isDir, _parentUriOf(id), destDirId);
  }

  @override
  Future<void> copy(String id, bool isDir, String destDirId) async {
    await _saf.copyTo(id, isDir, destDirId);
  }

  @override
  Future<List<LocalEntry>> search(
    String rootId,
    String query, {
    int limit = 300,
  }) async {
    final String q = query.toLowerCase();
    final List<LocalEntry> out = <LocalEntry>[];
    final List<String> stack = <String>[rootId];
    int scanned = 0;
    while (stack.isNotEmpty && out.length < limit && scanned < 20000) {
      final String cur = stack.removeLast();
      List<SafDocumentFile> items;
      try {
        items = await _saf.list(cur);
      } catch (_) {
        continue;
      }
      for (final SafDocumentFile f in items) {
        scanned++;
        if (f.name.startsWith('.')) continue;
        if (f.isDir) stack.add(f.uri);
        if (f.name.toLowerCase().contains(q)) {
          out.add(
            LocalEntry(
              name: f.name,
              id: f.uri,
              isDir: f.isDir,
              size: f.length < 0 ? 0 : f.length,
            ),
          );
          if (out.length >= limit) break;
        }
      }
    }
    out.sort(_sortEntries);
    return out;
  }
}

/// 설정에 맞는 로컬 소스를 고른다(아직 연결돼 있지 않으면 null).
LocalFsSource? localSourceFromSettings() {
  final SettingsStore s = SettingsStore.instance;
  if (s.fsMode == 'saf' && s.safUri.isNotEmpty) {
    return SafFsSource(s.safUri, s.safName.isEmpty ? tr('SAF 폴더') : s.safName);
  }
  if (s.fsMode == 'direct') return DirectFsSource();
  return null;
}

/// 설정에 맞는 로컬 루트 id(아직 연결돼 있지 않으면 null).
String? localRootIdFromSettings() {
  final SettingsStore s = SettingsStore.instance;
  if (s.fsMode == 'saf' && s.safUri.isNotEmpty) return s.safUri;
  if (s.fsMode == 'direct') return DirectFsSource.root;
  return null;
}
