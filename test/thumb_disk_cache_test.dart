import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/thumb_disk_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Directory cacheRoot;
  late Directory srcDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    root = Directory.systemTemp.createTempSync('laf_tdc');
    cacheRoot = Directory('${root.path}${Platform.pathSeparator}cache')
      ..createSync(recursive: true);
    srcDir = Directory('${root.path}${Platform.pathSeparator}src')
      ..createSync(recursive: true);
    ThumbDiskCache.debugDirOverride = cacheRoot;
    await ThumbDiskCache.init();
  });

  tearDown(() {
    ThumbDiskCache.debugDirOverride = null;
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } catch (_) {}
  });

  File writeSrc(String name, int bytes) {
    final File f = File('${srcDir.path}${Platform.pathSeparator}$name');
    f.writeAsBytesSync(List<int>.filled(bytes, 7));
    return f;
  }

  test('받아 둔 파일은 캐시 경로로 다시 쓰인다', () async {
    final File f = writeSrc('a.bin', 100);
    final String dest = await ThumbDiskCache.instance.put(
      'remote/a',
      f.path,
      sizeBytes: 100,
      mtimeMs: 5,
    );

    expect(dest, isNot(f.path), reason: '캐시 폴더에 복사해 보관한다');
    expect(File(dest).existsSync(), isTrue);
    expect(f.existsSync(), isTrue, reason: '원본 파일은 지우지 않는다');

    final String? again = ThumbDiskCache.instance.pathOf(
      'remote/a',
      sizeBytes: 100,
      mtimeMs: 5,
    );
    expect(again, dest);
    // 키가 다르면(크기/시각이 바뀌면) 캐시를 쓰지 않는다.
    expect(ThumbDiskCache.instance.pathOf('remote/a', sizeBytes: 999), isNull);
  });

  test('캐시 인덱스는 다시 초기화해도 남는다', () async {
    final File f = writeSrc('b.bin', 10);
    final String dest = await ThumbDiskCache.instance.put('r/b', f.path);
    await ThumbDiskCache.instance.flush();
    await ThumbDiskCache.init();

    expect(ThumbDiskCache.instance.pathOf('r/b'), dest);
  });

  test('상한을 넘으면 오래된 것부터 지운다', () async {
    ThumbDiskCache.instance.maxBytes = 250;
    ThumbDiskCache.instance.maxEntries = 10;

    final String first = await ThumbDiskCache.instance.put(
      'k1',
      writeSrc('1.bin', 100).path,
    );
    final String second = await ThumbDiskCache.instance.put(
      'k2',
      writeSrc('2.bin', 100).path,
    );
    // LRU: k1을 최근에 쓴 것으로 만든다.
    ThumbDiskCache.instance.pathOf('k1');
    final String third = await ThumbDiskCache.instance.put(
      'k3',
      writeSrc('3.bin', 100).path,
    );

    expect(File(first).existsSync(), isTrue, reason: '최근에 쓴 것은 남는다');
    expect(File(second).existsSync(), isFalse, reason: '가장 오래된 것부터 지운다');
    expect(File(third).existsSync(), isTrue);
    expect(ThumbDiskCache.instance.totalBytes, lessThanOrEqualTo(250));
  });

  test('이전 버그로 캐시에 옮겨진 원본을 init에서 복구한다', () async {
    final File f = writeSrc('moved.jpg', 10);
    final String dest = await ThumbDiskCache.instance.put(
      f.path,
      f.path,
      sizeBytes: 10,
      mtimeMs: 5,
    );
    await ThumbDiskCache.instance.flush();

    // 1.126.0~1.126.2가 하던 것처럼 원본이 사라지고 캐시 사본만 남은 상태.
    f.deleteSync();
    expect(File(dest).existsSync(), isTrue);

    await ThumbDiskCache.init();

    expect(f.existsSync(), isTrue, reason: '원본 경로로 복구된다');
    expect(File(dest).existsSync(), isFalse, reason: '복구 후 캐시 사본은 정리된다');
    expect(
      ThumbDiskCache.instance.pathOf(f.path, sizeBytes: 10, mtimeMs: 5),
      isNull,
    );
  });

  test('파일이 사라지면 캐시 항목도 버린다', () async {
    final String dest = await ThumbDiskCache.instance.put(
      'gone',
      writeSrc('g.bin', 10).path,
    );
    File(dest).deleteSync();
    expect(ThumbDiskCache.instance.pathOf('gone'), isNull);
  });
}
