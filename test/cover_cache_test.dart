import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/cover_cache.dart';

/// 1x1 PNGs (69 bytes each) generated offline; contents never decoded by the
/// cache, only compared, so they are used as distinctive first-page payloads.
const String _pngRedB64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR42mP4z8AAAAMBAQD3A0FDAAAAAElFTkSuQmCC';
const String _pngBlueB64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR42mNgYPgPAAEDAQA2dBFAAAAAAElFTkSuQmCC';

Uint8List _pngRed() => base64Decode(_pngRedB64);
Uint8List _pngBlue() => base64Decode(_pngBlueB64);

Uint8List _buildZip(Map<String, List<int>> files) {
  final Archive archive = Archive();
  files.forEach((String name, List<int> data) {
    archive.addFile(ArchiveFile.bytes(name, data));
  });
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Directory cacheDir;

  setUp(() async {
    root = Directory.systemTemp.createTempSync('laf_cover_test');
    cacheDir = Directory('${root.path}${Platform.pathSeparator}cache');
    await CoverCache.init(cacheDir);
    await CoverCache.instance.clear();
  });

  tearDown(() {
    CoverCache.pdfPageRenderer = renderPdfFirstPagePng;
    try {
      root.deleteSync(recursive: true);
    } catch (_) {}
  });

  String p(String name) => '${root.path}${Platform.pathSeparator}$name';

  test('zip: first image by natural name sort, cached, survives source deletion', () async {
    final File book = File(p('book.cbz'));
    await book.writeAsBytes(
      _buildZip(<String, List<int>>{
        'p10.png': _pngBlue(),
        'p2.png': _pngRed(),
        'notes.txt': <int>[1, 2, 3],
      }),
      flush: true,
    );
    final int size = book.lengthSync();
    const int mtime = 1700000000000;

    final String? cached = await CoverCache.instance.coverFor(
      book.path,
      mtimeMs: mtime,
      sizeBytes: size,
    );
    expect(cached, isNotNull);
    expect(cached!.endsWith('.img'), isTrue);
    // naturalCompare puts 'p2.png' before 'p10.png'
    expect(File(cached).readAsBytesSync(), _pngRed());

    // Remove the source: a second lookup must be served from the cache.
    book.deleteSync();
    final String? again = await CoverCache.instance.coverFor(
      book.path,
      mtimeMs: mtime,
      sizeBytes: size,
    );
    expect(again, cached);
    expect(File(again!).readAsBytesSync(), _pngRed());
  });

  test('cache key changes when mtime or size changes', () async {
    final File book = File(p('key.cbz'));
    await book.writeAsBytes(_buildZip(<String, List<int>>{'a.png': _pngRed()}), flush: true);
    final int size = book.lengthSync();

    final String? a = await CoverCache.instance.coverFor(book.path, mtimeMs: 1, sizeBytes: size);
    final String? b = await CoverCache.instance.coverFor(book.path, mtimeMs: 2, sizeBytes: size);
    final String? c = await CoverCache.instance.coverFor(book.path, mtimeMs: 1, sizeBytes: size + 1);

    expect(a, isNotNull);
    expect(b, isNotNull);
    expect(c, isNotNull);
    expect(<String?>{a, b, c}.length, 3);

    expect(
      CoverCache.cacheKey(book.path, mtimeMs: 1, sizeBytes: size),
      isNot(CoverCache.cacheKey(book.path, mtimeMs: 2, sizeBytes: size)),
    );
    expect(
      CoverCache.cacheKey(book.path, mtimeMs: 1, sizeBytes: size),
      isNot(CoverCache.cacheKey(book.path, mtimeMs: 1, sizeBytes: size + 1)),
    );
  });

  test('non-book, corrupt archive and image-less zip return null without throwing', () async {
    final File txt = File(p('notes.txt'));
    await txt.writeAsString('hello');
    expect(
      await CoverCache.instance.coverFor(txt.path, mtimeMs: 1, sizeBytes: txt.lengthSync()),
      isNull,
    );

    final File bad = File(p('broken.cbz'));
    await bad.writeAsString('this is definitely not a zip archive');
    expect(
      await CoverCache.instance.coverFor(bad.path, mtimeMs: 1, sizeBytes: bad.lengthSync()),
      isNull,
    );

    final File noimg = File(p('noimg.zip'));
    await noimg.writeAsBytes(
      _buildZip(<String, List<int>>{'readme.txt': <int>[1, 2, 3]}),
      flush: true,
    );
    expect(
      await CoverCache.instance.coverFor(noimg.path, mtimeMs: 1, sizeBytes: noimg.lengthSync()),
      isNull,
    );
  });

  test('isBookName covers zip/cbz/rar/cbr/7z/cb7/pdf case-insensitively', () {
    for (final String name in <String>[
      'a.zip',
      'a.CBZ',
      'B.Rar',
      'x.cbr',
      'y.7Z',
      'z.cb7',
      'w.PDF',
    ]) {
      expect(CoverCache.isBookName(name), isTrue, reason: name);
    }
    for (final String name in <String>['a.txt', 'a.jpg', 'noext', 'a.zipp', '']) {
      expect(CoverCache.isBookName(name), isFalse, reason: name);
    }
  });

  test('pdf: injected renderer bytes are cached; null/throw renderer returns null', () async {
    final File pdf = File(p('book.pdf'));
    await pdf.writeAsString('%PDF-1.4 fake body');
    final int size = pdf.lengthSync();
    final Uint8List fake = Uint8List.fromList(<int>[9, 8, 7, 6, 5]);

    CoverCache.pdfPageRenderer = (String path) async => fake;
    final String? cached = await CoverCache.instance.coverFor(pdf.path, mtimeMs: 5, sizeBytes: size);
    expect(cached, isNotNull);
    expect(File(cached!).readAsBytesSync(), fake);

    CoverCache.pdfPageRenderer = (String path) async => null;
    expect(
      await CoverCache.instance.coverFor(pdf.path, mtimeMs: 6, sizeBytes: size),
      isNull,
    );

    CoverCache.pdfPageRenderer = (String path) async => throw StateError('boom');
    expect(
      await CoverCache.instance.coverFor(pdf.path, mtimeMs: 7, sizeBytes: size),
      isNull,
    );
  });

  test('concurrent lookups for the same key extract only once', () async {
    final File pdf = File(p('conc.pdf'));
    await pdf.writeAsString('%PDF-1.4 fake body');
    final int size = pdf.lengthSync();
    int calls = 0;
    CoverCache.pdfPageRenderer = (String path) async {
      calls++;
      await Future<void>.delayed(const Duration(milliseconds: 50));
      return _pngBlue();
    };

    final List<String?> results = await Future.wait(<Future<String?>>[
      CoverCache.instance.coverFor(pdf.path, mtimeMs: 42, sizeBytes: size),
      CoverCache.instance.coverFor(pdf.path, mtimeMs: 42, sizeBytes: size),
    ]);
    expect(calls, 1);
    expect(results[0], isNotNull);
    expect(results[0], results[1]);
  });

  test('7z/cb7: native laf/7z channel first page is cached', () async {
    const MethodChannel channel = MethodChannel('laf/7z');
    final List<String> calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'list':
          return <String>['p10.png', 'p2.png', 'notes.txt'];
        case 'read':
          final Map<Object?, Object?> args = call.arguments as Map<Object?, Object?>;
          return args['name'] == 'p2.png' ? _pngRed() : _pngBlue();
        default:
          return null;
      }
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    for (final String ext in <String>['.7z', '.cb7']) {
      final File book = File(p('book$ext'));
      await book.writeAsBytes(<int>[0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C], flush: true);
      final int size = book.lengthSync();

      final String? cached =
          await CoverCache.instance.coverFor(book.path, mtimeMs: 7, sizeBytes: size);
      expect(cached, isNotNull, reason: ext);
      expect(File(cached!).readAsBytesSync(), _pngRed(), reason: ext);

      // Cached hit: no further channel traffic.
      final String? again =
          await CoverCache.instance.coverFor(book.path, mtimeMs: 7, sizeBytes: size);
      expect(again, cached, reason: ext);
    }
    // 'list' + 'read' for each first extraction only; the second lookups are cached.
    expect(calls, <String>['list', 'read', 'list', 'read']);
  });

  test('7z without a native handler returns null without throwing', () async {
    final File book = File(p('nohandler.7z'));
    await book.writeAsBytes(<int>[0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C], flush: true);
    expect(
      await CoverCache.instance.coverFor(book.path, mtimeMs: 9, sizeBytes: book.lengthSync()),
      isNull,
    );
  });
}
