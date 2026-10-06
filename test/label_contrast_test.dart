import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/label_contrast.dart';

/// [width] x [height] 단색 PNG 바이트를 실제 인코더로 만든다.
Future<Uint8List> makeSolidPng(int width, int height, ui.Color color) async {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  final ui.Canvas canvas = ui.Canvas(recorder);
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = color,
  );
  final ui.Image image = await recorder.endRecording().toImage(width, height);
  try {
    final ByteData? data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data == null
        ? Uint8List(0)
        : Uint8List.fromList(
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
  } finally {
    image.dispose();
  }
}

/// 1x1 흰색 GIF89a 바이트(첫 프레임만 있는 정지 GIF).
final Uint8List kWhiteGif = Uint8List.fromList(<int>[
  0x47, 0x49, 0x46, 0x38, 0x39, 0x61, // GIF89a
  0x01, 0x00, 0x01, 0x00, // 1x1
  0x80, 0x00, 0x00, // GCT 있음, bg=0, aspect=0
  0xFF, 0xFF, 0xFF, // color 0 = 흰색
  0x00, 0x00, 0x00, // color 1 = 검정
  0x2C, 0x00, 0x00, 0x00, 0x00, // image descriptor @0,0
  0x01, 0x00, 0x01, 0x00, // 1x1
  0x00, // LCT 없음, 비인터레이스
  0x02, 0x02, 0x44, 0x01, 0x00, // LZW 데이터
  0x3B, // trailer
]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final LabelContrast contrast = LabelContrast.instance;

  late Directory root;

  setUp(() {
    contrast.clear();
    contrast.maxConcurrent = 4;
    root = Directory.systemTemp.createTempSync('laf_contrast');
  });

  tearDown(() {
    contrast.clear();
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } catch (_) {
      // Windows에서 디코더가 파일을 잡고 있으면 삭제가 실패할 수 있다.
    }
  });

  String p(String name) => '${root.path}${Platform.pathSeparator}$name';

  Future<String> writeBytes(String name, List<int> bytes) async {
    final File file = File(p(name));
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  Future<String> writeSolid(String name, int w, int h, ui.Color color) {
    return makeSolidPng(w, h, color).then((Uint8List b) => writeBytes(name, b));
  }

  test('흰 PNG는 0.9 이상, 검정 PNG는 0.1 이하', () async {
    final String white = await writeSolid('white.png', 64, 64, const ui.Color(0xFFFFFFFF));
    final String black = await writeSolid('black.png', 64, 64, const ui.Color(0xFF000000));

    final double? w = await contrast.luminance(white);
    final double? b = await contrast.luminance(black);

    expect(w, isNotNull);
    expect(b, isNotNull);
    expect(w!, greaterThanOrEqualTo(0.9));
    expect(b!, lessThanOrEqualTo(0.1));
  });

  test('GIF 첫 프레임도 디코드된다', () async {
    final String gif = await writeBytes('white.gif', kWhiteGif);
    final double? l = await contrast.luminance(gif);
    expect(l, isNotNull);
    expect(l!, greaterThanOrEqualTo(0.9));
  });

  test('완전 투명 이미지는 유효 픽셀이 없어 null', () async {
    final String clear =
        await writeSolid('clear.png', 32, 32, const ui.Color(0x00000000));
    expect(await contrast.luminance(clear), isNull);
  });

  test('두 번째 호출은 파일이 사라져도 캐시 값을 준다', () async {
    final String path = await writeSolid('cached.png', 64, 64, const ui.Color(0xFFFFFFFF));

    final double? first = await contrast.luminance(path);
    expect(first, isNotNull);

    File(path).deleteSync();
    expect(File(path).existsSync(), isFalse);

    final double? second = await contrast.luminance(path);
    expect(second, isNotNull);
    expect(second, closeTo(first!, 1e-9));
  });

  test('cached()는 캐시 전 null, 캐시 후 값을 준다', () async {
    final String path = await writeSolid('c.png', 48, 24, const ui.Color(0xFF808080));

    expect(contrast.cached(path), isNull);

    final double? value = await contrast.luminance(path);
    final double? hit = contrast.cached(path);
    expect(hit, isNotNull);
    expect(hit, closeTo(value!, 1e-9));

    // sizeBytes/mtimeMs가 다르면 다른 키이므로 캐시 미스.
    expect(contrast.cached(path, sizeBytes: 1), isNull);
    expect(contrast.cached(path, mtimeMs: 1), isNull);

    contrast.clear();
    expect(contrast.cached(path), isNull);
  });

  test('없는 파일 / 이미지 아닌 파일은 null, 예외 없음', () async {
    final double? missing = await contrast.luminance(p('nope.png'));
    expect(missing, isNull);

    final String notImage =
        await writeBytes('note.txt', <int>[1, 2, 3, 4, 5]);
    expect(await contrast.luminance(notImage), isNull);

    // 실패도 캐시되어 이후에도 null이고 다시 IO하지 않는다.
    expect(contrast.cached(p('nope.png')), isNull);
    expect(contrast.cached(notImage), isNull);
  });

  test('maxConcurrent=1 이면 동시 진행 수가 1을 넘지 않는다', () async {
    contrast.maxConcurrent = 1;
    final List<String> paths = <String>[
      await writeSolid('a.png', 10, 20, const ui.Color(0xFF202020)),
      await writeSolid('b.png', 30, 40, const ui.Color(0xFF909090)),
      await writeSolid('c.png', 50, 60, const ui.Color(0xFFE0E0E0)),
    ];

    final List<Future<double?>> futures =
        paths.map((String path) => contrast.luminance(path)).toList(growable: false);

    // 첫 요청이 동기적으로 슬롯을 잡고, 나머지는 큐에서 기다린다.
    expect(contrast.inFlight, 1);

    int maxSeen = contrast.inFlight;
    bool done = false;
    unawaited(Future.wait(futures).then((_) => done = true));
    while (!done) {
      maxSeen = math.max(maxSeen, contrast.inFlight);
      await Future<void>.delayed(Duration.zero);
    }

    final List<double?> results = await Future.wait(futures);
    expect(maxSeen, lessThanOrEqualTo(1));
    expect(contrast.inFlight, 0);
    // 어두운 것 < 중간 < 밝은 것 순서가 유지된다.
    expect(results[0]!, lessThan(results[1]!));
    expect(results[1]!, lessThan(results[2]!));
  });
}
