import 'dart:collection';

import 'package:flutter/services.dart';

import 'archive_utils.dart';
import 'comic_source.dart';

/// 7z(.cb7) 소스.
///
/// 7z 컨테이너 해석은 네이티브(Android: commons-compress)가 담당하고,
/// Dart 쪽은 페이지 목록만 받아 필요할 때 한 장씩 읽는다(작은 LRU 캐시).
class SevenZipComicSource extends ComicSource {
  static const MethodChannel channel = MethodChannel('laf/7z');
  static const int _lruCap = 6;

  final String path;
  @override
  final String title;
  final List<String> _names;
  final LinkedHashMap<int, Uint8List> _lru = LinkedHashMap<int, Uint8List>();

  SevenZipComicSource._(this.path, this.title, this._names);

  @override
  int get pageCount => _names.length;

  @override
  String pageName(int index) => _names[index];

  /// 압축 안의 이미지 항목을 자연 정렬 순서로 연다.
  static Future<SevenZipComicSource> open(String path) async {
    final List<dynamic>? raw =
        await channel.invokeMethod<List<dynamic>>('list', <String, Object?>{
      'path': path,
    });
    final List<String> names = <String>[
      for (final dynamic e in raw ?? const <dynamic>[])
        if (e is String && isImageName(e)) e,
    ]..sort(naturalCompare);
    if (names.isEmpty) {
      throw const FormatException('이미지가 들어있지 않은 압축파일입니다');
    }
    return SevenZipComicSource._(path, baseName(path), names);
  }

  @override
  Future<Uint8List> pageBytes(int index) async {
    final Uint8List? cached = _lru.remove(index);
    if (cached != null) {
      _lru[index] = cached;
      return cached;
    }
    final Uint8List? bytes =
        await channel.invokeMethod<Uint8List>('read', <String, Object?>{
      'path': path,
      'name': _names[index],
    });
    if (bytes == null) {
      throw StateError('항목을 읽지 못했습니다: ${_names[index]}');
    }
    _lru[index] = bytes;
    while (_lru.length > _lruCap) {
      _lru.remove(_lru.keys.first);
    }
    return bytes;
  }

  @override
  Future<void> dispose() async {
    _lru.clear();
  }
}
