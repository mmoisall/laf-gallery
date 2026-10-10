import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/thumb_disk_cache.dart';
import 'package:laf_gallery/data/thumb_downscale.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 잡음이 섞인 PNG(압축이 잘 안 되게 해 원본을 크게 만든다).
Future<Uint8List> _noisyPng(int w, int h) async {
  final ui.PictureRecorder rec = ui.PictureRecorder();
  final Canvas canvas = Canvas(rec);
  final math.Random rnd = math.Random(7);
  for (int i = 0; i < 4000; i++) {
    final double x = rnd.nextDouble() * w;
    final double y = rnd.nextDouble() * h;
    canvas.drawRect(
      Rect.fromLTWH(x, y, 3, 3),
      Paint()..color = Color(0xFF000000 | rnd.nextInt(0xFFFFFF)),
    );
  }
  final ui.Image img = await rec.endRecording().toImage(w, h);
  final ByteData? data = await img.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

Future<ui.Image> _decode(List<int> bytes) async {
  final ui.Codec codec = await ui.instantiateImageCodec(
    Uint8List.fromList(bytes),
  );
  return (await codec.getNextFrame()).image;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Directory cacheRoot;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    root = Directory.systemTemp.createTempSync('laf_ds');
    cacheRoot = Directory('${root.path}${Platform.pathSeparator}cache');
    ThumbDiskCache.debugDirOverride = cacheRoot;
    await ThumbDiskCache.init();
    ThumbDiskCache.instance.maxBytes = 50 * 1024 * 1024;
  });

  tearDown(() {
    ThumbDiskCache.debugDirOverride = null;
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('큰 원본은 작은 썸네일 파일로 줄여 캐시한다', () async {
    final File big = File('${root.path}${Platform.pathSeparator}big.png')
      ..writeAsBytesSync(await _noisyPng(400, 800));

    final String? small = await ThumbDownscale.instance.smallOf(
      id: 'remote/big',
      originalPath: big.path,
      px: 128,
      sizeBytes: 1,
      mtimeMs: 2,
    );
    expect(small, isNotNull);
    expect(File(small!).existsSync(), isTrue);

    final ui.Image img = await _decode(File(small).readAsBytesSync());
    expect(img.width, lessThanOrEqualTo(128));
    expect(img.height, lessThanOrEqualTo(128));
    // 세로가 긴 원본이므로 높이가 128, 너비는 그 절반쯤.
    expect(img.height, 128);
    expect(img.width, lessThan(128));

    expect(
      File(small).lengthSync(),
      lessThan(big.lengthSync()),
      reason: '작은 파일이라 저장 용량도 줄어야 한다',
    );

    // 두 번째 호출은 다시 만들지 않고 같은 파일을 쓴다.
    final String? again = await ThumbDownscale.instance.smallOf(
      id: 'remote/big',
      originalPath: big.path,
      px: 128,
      sizeBytes: 1,
      mtimeMs: 2,
    );
    expect(again, small);
  });

  test('동시에 두 개까지만 줄인다(메모리 보호)', () async {
    final List<File> files = <File>[];
    for (int i = 0; i < 4; i++) {
      files.add(
        File('\${root.path}\${Platform.pathSeparator}p$i.png')
          ..writeAsBytesSync(await _noisyPng(300, 300)),
      );
    }
    int peak = 0;
    final List<Future<String?>> jobs = <Future<String?>>[
      for (int i = 0; i < 4; i++)
        ThumbDownscale.instance
            .smallOf(id: 'r/p$i', originalPath: files[i].path, px: 128)
            .then((String? s) {
              final int now = ThumbDownscale.instance.inFlight;
              if (now > peak) peak = now;
              return s;
            }),
    ];
    // 진행 중 값을 여러 번 관찰한다.
    for (int i = 0; i < 40; i++) {
      final int now = ThumbDownscale.instance.inFlight;
      if (now > peak) peak = now;
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    final List<String?> done = await Future.wait(jobs);
    expect(done.every((String? s) => s != null), isTrue);
    expect(
      peak,
      lessThanOrEqualTo(ThumbDownscale.maxConcurrent),
      reason: '한 번에 두 개까지만 줄인다',
    );
  });
  test('원본이 이미 작으면 줄이지 않는다(null → 호출자가 원본 사용)', () async {
    final File tiny = File('${root.path}${Platform.pathSeparator}tiny.png')
      ..writeAsBytesSync(await _noisyPng(40, 60));
    final String? small = await ThumbDownscale.instance.smallOf(
      id: 'remote/tiny',
      originalPath: tiny.path,
      px: 128,
    );
    expect(small, isNull);
  });

  test('키에 목표 크기가 들어가 크기별로 따로 캐시된다', () async {
    final File big = File('${root.path}${Platform.pathSeparator}b2.png')
      ..writeAsBytesSync(await _noisyPng(600, 600));
    final String? a = await ThumbDownscale.instance.smallOf(
      id: 'remote/c',
      originalPath: big.path,
      px: 128,
    );
    final String? b = await ThumbDownscale.instance.smallOf(
      id: 'remote/c',
      originalPath: big.path,
      px: 256,
    );
    expect(a, isNotNull);
    expect(b, isNotNull);
    expect(a, isNot(b));
    final ui.Image ia = await _decode(File(a!).readAsBytesSync());
    final ui.Image ib = await _decode(File(b!).readAsBytesSync());
    expect(ia.width, lessThanOrEqualTo(128));
    expect(ib.width, 256);
  });
}
