import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:rar/rar.dart';

import 'archive_utils.dart';
import 'comic_source.dart';

/// Thrown when a RAR/CBR archive needs a password (or the given one is wrong).
class PasswordRequiredException implements Exception {
  final String message;

  PasswordRequiredException([this.message = '비밀번호가 필요합니다']);

  @override
  String toString() => message;
}

/// RAR/CBR source.
///
/// The `rar` plugin can only extract to disk, so the archive is unpacked once
/// into a temporary directory and pages are read from disk on demand. Peak
/// memory therefore stays at one page regardless of archive size.
class RarComicSource extends ComicSource {
  static const int _lruCap = 6;

  final String path;
  @override
  final String title;
  final List<String> _names;
  final Directory _dir;
  final LinkedHashMap<int, Uint8List> _lru = LinkedHashMap<int, Uint8List>();

  RarComicSource._(this.path, this.title, this._names, this._dir);

  @override
  int get pageCount => _names.length;

  @override
  String pageName(int index) => _names[index];

  static bool _looksLikePassword(String message) {
    final String m = message.toLowerCase();
    return m.contains('password') ||
        m.contains('encrypt') ||
        m.contains('비밀번호') ||
        m.contains('wrong') ||
        m.contains('crc');
  }

  static Future<RarComicSource> open(String path, {String? password}) async {
    final Map<String, dynamic> listing = await Rar.listRarContents(
      rarFilePath: path,
      password: password,
    );
    if (listing['success'] != true) {
      final String msg = '${listing['message']}';
      if (_looksLikePassword(msg)) throw PasswordRequiredException(msg);
      throw FormatException('RAR 열기 실패: $msg');
    }
    final List<String> names = (listing['files'] as List<dynamic>)
        .map((dynamic e) => e.toString())
        .where(isImageName)
        .toList()
      ..sort(naturalCompare);
    if (names.isEmpty) {
      if (password == null) throw PasswordRequiredException();
      throw const FormatException('이미지가 들어있지 않은 압축파일입니다');
    }
    final Directory dir = Directory.systemTemp.createTempSync('laf_rar_');
    final Map<String, dynamic> res = await Rar.extractRarFile(
      rarFilePath: path,
      destinationPath: dir.path,
      password: password,
    );
    if (res['success'] != true) {
      _deleteQuietly(dir);
      final String msg = '${res['message']}';
      if (_looksLikePassword(msg)) throw PasswordRequiredException(msg);
      throw FormatException('RAR 압축 해제 실패: $msg');
    }
    return RarComicSource._(path, baseName(path), names, dir);
  }

  @override
  Future<Uint8List> pageBytes(int index) async {
    final Uint8List? cached = _lru.remove(index);
    if (cached != null) {
      _lru[index] = cached;
      return cached;
    }
    final String name = _names[index].replaceAll('\\', '/');
    final Uint8List bytes = await File('${_dir.path}/$name').readAsBytes();
    _lru[index] = bytes;
    while (_lru.length > _lruCap) {
      _lru.remove(_lru.keys.first);
    }
    return bytes;
  }

  @override
  Future<void> dispose() async {
    _lru.clear();
    _deleteQuietly(_dir);
  }

  static void _deleteQuietly(Directory dir) {
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } catch (_) {}
  }
}
