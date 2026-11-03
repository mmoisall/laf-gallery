import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:pdfrx/pdfrx.dart';

import 'archive_utils.dart';
import 'rar_comic_source.dart';
import 'seven_zip_comic_source.dart';
import 'zip_comic_source.dart';

/// Renders the first page of a PDF into PNG bytes.
///
/// Returns `null` when the file has no renderable first page (or the render
/// fails). Implementations MUST NOT throw for a merely non-renderable file;
/// [CoverCache] also guards against throws.
typedef PdfPageRenderer = Future<Uint8List?> Function(String path);

/// The production [PdfPageRenderer], backed by `pdfrx`.
///
/// Kept as a top-level, widget-free function so it can be swapped out in tests
/// (see [CoverCache.pdfPageRenderer]) without ever touching the PDF engine.
Future<Uint8List?> renderPdfFirstPagePng(String path, {int targetWidth = 480}) async {
  await pdfrxFlutterInitialize();
  PdfDocument? document;
  PdfImage? rendered;
  ui.Image? decoded;
  try {
    // 점진 로딩이면 아직 로드 안 된 페이지가 빈 페이지로 렌더된다.
    document = await PdfDocument.openFile(path, useProgressiveLoading: false);
    final List<PdfPage> pages = document.pages;
    if (pages.isEmpty) return null;
    final PdfPage page = await pages.first.ensureLoaded();
    final double width = page.width > 0 ? page.width : targetWidth.toDouble();
    final double height = page.height > 0 ? page.height : targetWidth.toDouble();
    final double scale = targetWidth / width;
    rendered = await page.render(
      fullWidth: targetWidth.toDouble(),
      fullHeight: height * scale,
    );
    if (rendered == null) return null;
    decoded = await rendered.createImage(pixelSizeThreshold: targetWidth);
    final ByteData? data = await decoded.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) return null;
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  } finally {
    decoded?.dispose();
    rendered?.dispose();
    if (document != null) await document.dispose();
  }
}

/// Disk cache of book cover thumbnails (first page of a book file).
///
/// Lifecycle: call [init] once with the app support directory, then use
/// [CoverCache.instance] (`coverFor` / `clear`). Before [init] every lookup
/// returns `null` instead of throwing.
///
/// A cache entry is stored as raw image bytes under
/// `<cacheDir>/<key>.img`, where `key` is an FNV-1a 64-bit hash (hex) of
/// `filePath + NUL + mtimeMs + NUL + sizeBytes`. Because mtime/size are part of
/// the key, editing a file yields a fresh entry (the old one is left for
/// [clear]).
class CoverCache {
  CoverCache._();

  static final CoverCache instance = CoverCache._();

  /// Injectable PDF seam. Tests replace this so `pdfrx` is never invoked.
  static PdfPageRenderer pdfPageRenderer = renderPdfFirstPagePng;

  static Directory? _dir;

  /// 이 경로가 표지 캐시 파일인가(확장자가 `.img`라 이미지 이름 규칙에 걸리지 않는다).
  ///
  /// 썸네일 위젯이 캐시 파일도 이미지로 그릴 수 있게 판별해 준다.
  static bool isCoverCachePath(String path) {
    final Directory? dir = _dir;
    if (dir == null || path.isEmpty) return false;
    if (!path.toLowerCase().endsWith('.img')) return false;
    final String prefix = dir.path.endsWith(Platform.pathSeparator)
        ? dir.path
        : '${dir.path}${Platform.pathSeparator}';
    return path.startsWith(prefix);
  }

  /// In-flight extractions keyed by cache key, so concurrent lookups for the
  /// same book share one extraction instead of racing.
  final Map<String, Future<String?>> _inflight = <String, Future<String?>>{};

  /// Creates [cacheDir] if needed and makes it this cache's storage.
  static Future<void> init(Directory cacheDir) async {
    await cacheDir.create(recursive: true);
    _dir = cacheDir;
  }

  /// Book extensions handled by the cover cache (case-insensitive).
  static const Set<String> _bookExtensions = <String>{
    '.zip',
    '.cbz',
    '.rar',
    '.cbr',
    '.7z',
    '.cb7',
    '.pdf',
  };

  /// Whether [name] looks like a book file supported by the gallery.
  static bool isBookName(String name) => _bookExtensions.contains(lowerExtension(name));

  /// First page of [filePath] as a local image file path, or `null` when
  /// unavailable (unsupported format, unreadable/corrupt file, render failure,
  /// or [init] never called).
  ///
  /// Returns the cached file when present; otherwise extracts the first page,
  /// writes it to the cache and returns the cache path. Never throws.
  Future<String?> coverFor(
    String filePath, {
    required int mtimeMs,
    required int sizeBytes,
  }) async {
    final Directory? dir = _dir;
    if (dir == null || !isBookName(filePath)) return null;
    final String key = cacheKey(filePath, mtimeMs: mtimeMs, sizeBytes: sizeBytes);
    final File out = File('${dir.path}${Platform.pathSeparator}$key.img');
    try {
      if (out.existsSync()) {
        if (await out.length() > 0) return out.path;
        // Stale/truncated entry from an interrupted write: drop and retry.
        await out.delete();
      }
    } catch (e, st) {
      _log('표지 캐시 확인 실패: $filePath', e, st);
      return null;
    }
    return _extract(key, filePath, out);
  }

  /// Deletes every cached thumbnail (and any interrupted temp files).
  Future<void> clear() async {
    final Directory? dir = _dir;
    if (dir == null) return;
    try {
      if (!await dir.exists()) return;
      await for (final FileSystemEntity entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final String name = entity.path;
        if (name.endsWith('.img') || name.endsWith('.img.tmp')) {
          try {
            await entity.delete();
          } catch (e, st) {
            _log('표지 캐시 삭제 실패: $name', e, st);
          }
        }
      }
    } catch (e, st) {
      _log('표지 캐시 비우기 실패', e, st);
    }
  }

  /// Stable, crypto-free cache key: FNV-1a 64-bit over the UTF-8 of
  /// `<filePath>\0<mtimeMs>\0<sizeBytes>`, rendered as 16 hex digits.
  @visibleForTesting
  static String cacheKey(String filePath, {required int mtimeMs, required int sizeBytes}) {
    final List<int> bytes = utf8.encode('$filePath\u0000$mtimeMs\u0000$sizeBytes');
    final BigInt mask = (BigInt.one << 64) - BigInt.one;
    final BigInt prime = BigInt.parse('100000001b3', radix: 16);
    BigInt hash = BigInt.parse('cbf29ce484222325', radix: 16);
    for (final int byte in bytes) {
      hash = (hash ^ BigInt.from(byte)) & mask;
      hash = (hash * prime) & mask;
    }
    return hash.toRadixString(16).padLeft(16, '0');
  }

  Future<String?> _extract(String key, String filePath, File out) {
    final Future<String?>? running = _inflight[key];
    if (running != null) return running;
    // NOTE: the callback must not *return* a value — returning the in-flight
    // future (from `Map.remove`) would make `whenComplete` await itself and
    // deadlock. A block body returns void.
    final Future<String?> future = _extractAndStore(filePath, out).whenComplete(() {
      _inflight.remove(key);
    });
    _inflight[key] = future;
    return future;
  }

  Future<String?> _extractAndStore(String filePath, File out) async {
    try {
      final Uint8List? bytes = await _firstPageBytes(filePath);
      if (bytes == null || bytes.isEmpty) return null;
      if (!out.parent.existsSync()) {
        await out.parent.create(recursive: true);
      }
      final File tmp = File('${out.path}.tmp');
      await tmp.writeAsBytes(bytes, flush: true);
      try {
        await tmp.rename(out.path);
      } catch (_) {
        // Rename can fail if a concurrent writer won the race; a valid cache
        // entry is all that matters, so tolerate it and clean our temp file.
        if (await out.exists() && await out.length() > 0) {
          await tmp.delete();
        } else {
          rethrow;
        }
      }
      return out.path;
    } catch (e, st) {
      _log('표지 추출 실패: $filePath', e, st);
      return null;
    }
  }

  /// Extracts the first page image bytes for [filePath], per format:
  /// - zip/cbz: first entry by [naturalCompare] name sort (numeric-aware), via
  ///   [ZipComicSource] (which already filters image entries).
  /// - rar/cbr: [RarComicSource.open] + first page (it lists/sorts the same way).
  /// - 7z/cb7: [SevenZipComicSource.open] (native decode via `laf/7z`) + first page.
  /// - pdf: [pdfPageRenderer] seam, first page rendered to PNG.
  Future<Uint8List?> _firstPageBytes(String filePath) async {
    switch (lowerExtension(filePath)) {
      case '.zip':
      case '.cbz':
        final ZipComicSource source = await ZipComicSource.open(filePath);
        try {
          return source.pageCount == 0 ? null : await source.pageBytes(0);
        } finally {
          await source.dispose();
        }
      case '.rar':
      case '.cbr':
        final RarComicSource source = await RarComicSource.open(filePath);
        try {
          return source.pageCount == 0 ? null : await source.pageBytes(0);
        } finally {
          await source.dispose();
        }
      case '.7z':
      case '.cb7':
        // 7z containers are decoded natively (MethodChannel `laf/7z`); on a
        // host without that plugin the MissingPluginException is caught by
        // [_extractAndStore] and surfaces as a `null` cover.
        final SevenZipComicSource source = await SevenZipComicSource.open(filePath);
        try {
          return source.pageCount == 0 ? null : await source.pageBytes(0);
        } finally {
          await source.dispose();
        }
      case '.pdf':
        return pdfPageRenderer(filePath);
      default:
        return null;
    }
  }

  static void _log(String message, [Object? error, StackTrace? stack]) {
    if (kDebugMode) {
      debugPrint(error == null ? '[CoverCache] $message' : '[CoverCache] $message ($error)');
    }
  }
}
