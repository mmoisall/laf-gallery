import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/archive_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';

Uint8List _bytes(int seed, [int length = 257]) =>
    Uint8List.fromList(List<int>.generate(length, (int i) => (i * 31 + seed) & 0xff));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final String sep = Platform.pathSeparator;
  late Directory root;
  late Directory cacheDir;
  late String book;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    ArchiveCache.resetForTest();
    root = await Directory.systemTemp.createTemp('archive_cache_test');
    cacheDir = Directory('${root.path}${sep}cache');
    book = '${root.path}${sep}sample.cbz';
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  File entryFile(String path, int page, {required int mtimeMs, required int sizeBytes}) {
    final String key = ArchiveCache.cacheKey(path, page, mtimeMs: mtimeMs, sizeBytes: sizeBytes);
    return File('${cacheDir.path}$sep$key.pg');
  }

  List<String> cacheFileNames() {
    if (!cacheDir.existsSync()) return <String>[];
    return cacheDir
        .listSync()
        .whereType<File>()
        .map((File f) => f.uri.pathSegments.last)
        .toList(growable: false);
  }

  test('init 후 write→read 라운드트립(바이트 동일)', () async {
    await ArchiveCache.init(cacheDir);
    expect(ArchiveCache.instance.ttlDays, kArchiveCacheDefaultTtlDays);

    final Uint8List payload = _bytes(7);
    await ArchiveCache.instance.writePage(book, 3, payload, mtimeMs: 111, sizeBytes: 222);

    final Uint8List? got =
        await ArchiveCache.instance.readPage(book, 3, mtimeMs: 111, sizeBytes: 222);
    expect(got, isNotNull);
    expect(got, equals(payload));

    // 파일은 `<FNV-1a 64>.pg` 이름으로 남는다.
    final File file = entryFile(book, 3, mtimeMs: 111, sizeBytes: 222);
    expect(file.existsSync(), isTrue);
    expect(await file.length(), payload.length);
    expect(cacheFileNames(), <String>[file.uri.pathSegments.last]);
    expect(await ArchiveCache.instance.sizeBytes(), payload.length);
  });

  test('mtimeMs/sizeBytes가 다르면 다른 키 → read null', () async {
    await ArchiveCache.init(cacheDir);
    await ArchiveCache.instance.writePage(book, 0, _bytes(1), mtimeMs: 1000, sizeBytes: 2000);

    expect(await ArchiveCache.instance.readPage(book, 0, mtimeMs: 1000, sizeBytes: 2000),
        isNotNull);
    expect(await ArchiveCache.instance.readPage(book, 0, mtimeMs: 1001, sizeBytes: 2000), isNull);
    expect(await ArchiveCache.instance.readPage(book, 0, mtimeMs: 1000, sizeBytes: 2001), isNull);
    expect(await ArchiveCache.instance.readPage(book, 1, mtimeMs: 1000, sizeBytes: 2000), isNull);
    expect(await ArchiveCache.instance.readPage('$book.other', 0, mtimeMs: 1000, sizeBytes: 2000),
        isNull);
    expect(cacheFileNames().length, 1);
  });

  test('ttlDays=0이면 write해도 저장/read null', () async {
    await ArchiveCache.init(cacheDir);
    await ArchiveCache.instance.setTtlDays(0);
    expect(ArchiveCache.instance.ttlDays, 0);

    await ArchiveCache.instance.writePage(book, 0, _bytes(2), mtimeMs: 1, sizeBytes: 2);
    expect(await ArchiveCache.instance.readPage(book, 0, mtimeMs: 1, sizeBytes: 2), isNull);
    expect(cacheFileNames(), isEmpty);
    expect(await ArchiveCache.instance.sizeBytes(), 0);
  });

  test('ttlDays는 0/1/7/30/365 중 가장 가까운 값으로 clamp되고 저장된다', () async {
    await ArchiveCache.init(cacheDir);
    expect(ArchiveCache.clampTtlDays(-5), 0);
    expect(ArchiveCache.clampTtlDays(0), 0);
    expect(ArchiveCache.clampTtlDays(2), 1);
    expect(ArchiveCache.clampTtlDays(5), 7);
    expect(ArchiveCache.clampTtlDays(100), 30);
    expect(ArchiveCache.clampTtlDays(400), 365);
    expect(ArchiveCache.clampTtlDays(1), 1);
    expect(ArchiveCache.clampTtlDays(7), 7);
    expect(ArchiveCache.clampTtlDays(30), 30);
    expect(ArchiveCache.clampTtlDays(365), 365);

    await ArchiveCache.instance.setTtlDays(100);
    expect(ArchiveCache.instance.ttlDays, 30);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt(ArchiveCache.kTtlKey), 30);

    // 다시 init하면 저장된 값이 복원된다.
    await ArchiveCache.init(cacheDir);
    expect(ArchiveCache.instance.ttlDays, 30);
  });

  test('ttlDays=1 + 3일 지난 mtime → purgeExpired가 지우고 read null', () async {
    await ArchiveCache.init(cacheDir);
    await ArchiveCache.instance.setTtlDays(1);
    await ArchiveCache.instance.writePage(book, 4, _bytes(3), mtimeMs: 9, sizeBytes: 8);

    final File file = entryFile(book, 4, mtimeMs: 9, sizeBytes: 8);
    expect(file.existsSync(), isTrue);
    await file.setLastModified(DateTime.now().subtract(const Duration(days: 3)));

    await ArchiveCache.instance.purgeExpired();

    expect(file.existsSync(), isFalse);
    expect(await ArchiveCache.instance.readPage(book, 4, mtimeMs: 9, sizeBytes: 8), isNull);
    expect(await ArchiveCache.instance.sizeBytes(), 0);
  });

  test('read는 mtime을 갱신해 purge에서 살아남는다', () async {
    await ArchiveCache.init(cacheDir);
    await ArchiveCache.instance.setTtlDays(1);
    final Uint8List payload = _bytes(5);
    await ArchiveCache.instance.writePage(book, 5, payload, mtimeMs: 3, sizeBytes: 4);

    final File file = entryFile(book, 5, mtimeMs: 3, sizeBytes: 4);
    await file.setLastModified(DateTime.now().subtract(const Duration(days: 3)));

    // 아직 purge 전이라 읽히고, 이 읽기가 mtime을 지금으로 올린다.
    expect(await ArchiveCache.instance.readPage(book, 5, mtimeMs: 3, sizeBytes: 4),
        equals(payload));
    final DateTime touched = (await file.stat()).modified;
    expect(touched.isAfter(DateTime.now().subtract(const Duration(minutes: 5))), isTrue);

    await ArchiveCache.instance.purgeExpired();
    expect(file.existsSync(), isTrue);
    expect(await ArchiveCache.instance.readPage(book, 5, mtimeMs: 3, sizeBytes: 4),
        equals(payload));
  });

  test('init이 TTL 지난 항목과 오래된 tmp만 정리한다', () async {
    await cacheDir.create(recursive: true);
    final File stale = File('${cacheDir.path}${sep}aaaaaaaaaaaaaaaa.pg');
    await stale.writeAsBytes(_bytes(1, 10));
    await stale.setLastModified(DateTime.now().subtract(const Duration(days: 30)));

    final File fresh = File('${cacheDir.path}${sep}bbbbbbbbbbbbbbbb.pg');
    await fresh.writeAsBytes(_bytes(2, 10));

    final File oldTmp = File('${cacheDir.path}${sep}cccccccccccccccc.pg.tmp');
    await oldTmp.writeAsBytes(_bytes(3, 10));
    await oldTmp.setLastModified(DateTime.now().subtract(const Duration(hours: 3)));

    final File freshTmp = File('${cacheDir.path}${sep}dddddddddddddddd.pg.tmp');
    await freshTmp.writeAsBytes(_bytes(4, 10));

    await ArchiveCache.init(cacheDir);

    expect(await stale.exists(), isFalse);
    expect(await oldTmp.exists(), isFalse);
    expect(await fresh.exists(), isTrue);
    expect(await freshTmp.exists(), isTrue);
  });

  test('clear 후 sizeBytes 0', () async {
    await ArchiveCache.init(cacheDir);
    await ArchiveCache.instance.setTtlDays(7);
    await ArchiveCache.instance.writePage(book, 0, _bytes(1, 128), mtimeMs: 1, sizeBytes: 2);
    await ArchiveCache.instance.writePage(book, 1, _bytes(2, 256), mtimeMs: 1, sizeBytes: 2);
    expect(await ArchiveCache.instance.sizeBytes(), 128 + 256);

    await ArchiveCache.instance.clear();

    expect(await ArchiveCache.instance.sizeBytes(), 0);
    expect(cacheFileNames(), isEmpty);
    expect(await ArchiveCache.instance.readPage(book, 0, mtimeMs: 1, sizeBytes: 2), isNull);
  });

  test('init 전 호출은 null/무예외', () async {
    expect(await ArchiveCache.instance.readPage(book, 0, mtimeMs: 1, sizeBytes: 2), isNull);
    await ArchiveCache.instance.writePage(book, 0, _bytes(1), mtimeMs: 1, sizeBytes: 2);
    await ArchiveCache.instance.purgeExpired();
    await ArchiveCache.instance.clear();
    expect(await ArchiveCache.instance.sizeBytes(), 0);
    await ArchiveCache.instance.setTtlDays(30);
    expect(ArchiveCache.instance.ttlDays, 30);
    expect(cacheDir.existsSync(), isFalse);
  });

  test('같은 키 동시 쓰기는 중복 없이 하나로 합쳐지고 결과가 유효하다', () async {
    await ArchiveCache.init(cacheDir);
    final Uint8List payload = _bytes(11, 512);

    await Future.wait(List<Future<void>>.generate(
      24,
      (_) => ArchiveCache.instance.writePage(book, 2, payload, mtimeMs: 1, sizeBytes: 2),
    ));

    expect(await ArchiveCache.instance.readPage(book, 2, mtimeMs: 1, sizeBytes: 2),
        equals(payload));
    // tmp가 남지 않고 항목 하나만 있다.
    expect(cacheFileNames().length, 1);
    expect(cacheFileNames().single.endsWith('.pg'), isTrue);
  });

  test('서로 다른 키 동시 쓰기/읽기도 모두 유효하다', () async {
    await ArchiveCache.init(cacheDir);
    const int count = 16;
    final List<Uint8List> payloads =
        List<Uint8List>.generate(count, (int i) => _bytes(i, 64 + i));

    await Future.wait(List<Future<void>>.generate(
      count,
      (int i) => ArchiveCache.instance.writePage(book, i, payloads[i], mtimeMs: 5, sizeBytes: 6),
    ));

    for (int i = 0; i < count; i++) {
      expect(await ArchiveCache.instance.readPage(book, i, mtimeMs: 5, sizeBytes: 6),
          equals(payloads[i]));
    }
    expect(cacheFileNames().length, count);
    expect(await ArchiveCache.instance.sizeBytes(),
        payloads.fold<int>(0, (int sum, Uint8List b) => sum + b.length));
  });
}
