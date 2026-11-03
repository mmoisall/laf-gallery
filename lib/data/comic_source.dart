import 'dart:typed_data';

/// A read-only, page-addressable comic/image source.
///
/// Implementations:
/// - [ZipComicSource] for `.zip` / `.cbz` (lazy streaming decode)
/// - [RarComicSource] for `.rar` / `.cbr` (extracted to cache, read from disk)
abstract class ComicSource {
  String get title;

  int get pageCount;

  /// The archive entry name of a page (used for chapter detection).
  String pageName(int index);

  /// Returns the decompressed bytes for [index]. Implementations are expected
  /// to smart-cache/recycle so that peak memory stays bounded regardless of
  /// the total archive size.
  Future<Uint8List> pageBytes(int index);

  Future<void> dispose();
}
