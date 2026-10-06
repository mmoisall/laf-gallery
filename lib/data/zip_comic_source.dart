import 'dart:collection';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'archive_utils.dart';
import 'comic_source.dart';

/// Streaming ZIP/CBZ source.
///
/// Uses [InputFileStream] + [ZipDecoder.decodeStream] so the archive itself is
/// never fully loaded into memory (entries are lazy windows into the file), and
/// only decompresses one page at a time (with a small LRU) instead of eagerly
/// decoding every page.
class ZipComicSource extends ComicSource {
  static const int _lruCap = 6;

  final String path;
  @override
  final String title;
  final InputFileStream _input;
  final List<ArchiveFile> _files;
  final LinkedHashMap<int, Uint8List> _lru = LinkedHashMap<int, Uint8List>();

  ZipComicSource._(this.path, this.title, this._input, this._files);

  @override
  int get pageCount => _files.length;

  @override
  String pageName(int index) => _files[index].name;

  static Future<ZipComicSource> open(String path) async {
    final InputFileStream input = InputFileStream(path);
    input.open();
    try {
      final Archive archive = ZipDecoder().decodeStream(input);
      final List<ArchiveFile> files = archive.files
          .where((ArchiveFile f) => f.isFile && isImageName(f.name))
          .toList()
        ..sort((ArchiveFile a, ArchiveFile b) => naturalCompare(a.name, b.name));
      if (files.isEmpty) {
        throw const FormatException('이미지가 들어있지 않은 압축파일입니다');
      }
      return ZipComicSource._(path, baseName(path), input, files);
    } catch (_) {
      await input.close();
      rethrow;
    }
  }

  @override
  Future<Uint8List> pageBytes(int index) async {
    final Uint8List? cached = _lru.remove(index);
    if (cached != null) {
      _lru[index] = cached;
      return cached;
    }
    final OutputMemoryStream out = OutputMemoryStream();
    _files[index].decompress(out);
    final Uint8List bytes = out.getBytes();
    _lru[index] = bytes;
    while (_lru.length > _lruCap) {
      _lru.remove(_lru.keys.first);
    }
    return bytes;
  }

  @override
  Future<void> dispose() async {
    _lru.clear();
    await _input.close();
  }
}
