import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/image_size_probe.dart';

/// [width] x [height] 단색 PNG 바이트를 실제 인코더로 만든다.
Future<Uint8List> makePng(int width, int height) async {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  final ui.Canvas canvas = ui.Canvas(recorder);
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = const ui.Color(0xFF3366FF),
  );
  final ui.Image image = await recorder.endRecording().toImage(width, height);
  try {
    final ByteData? data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data == null
        ? Uint8List(0)
        : Uint8List.fromList(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
  } finally {
    image.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final ImageSizeProbe probe = ImageSizeProbe.instance;

  late Directory root;

  setUp(() {
    probe.clear();
    probe.maxConcurrent = 4;
    root = Directory.systemTemp.createTempSync('laf_probe');
  });

  tearDown(() {
    probe.clear();
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } catch (_) {
      // Windows에서 디코더가 파일을 잡고 있으면 삭제가 실패할 수 있다.
    }
  });

  String p(String name) => '${root.path}${Platform.pathSeparator}$name';

  Future<String> writePng(String name, int width, int height) async {
    final File file = File(p(name));
    await file.writeAsBytes(await makePng(width, height), flush: true);
    return file.path;
  }

  test('1x1 / 100x50 PNG 크기와 종횡비를 정확히 읽는다', () async {
    final String one = await writePng('one.png', 1, 1);
    final String wide = await writePng('wide.png', 100, 50);

    final ImageSize? a = await probe.size(one);
    final ImageSize? b = await probe.size(wide);

    expect(a, isNotNull);
    expect(a!.width, 1);
    expect(a.height, 1);
    expect(a.aspect, 1.0);

    expect(b, isNotNull);
    expect(b!.width, 100);
    expect(b.height, 50);
    expect(b.aspect, closeTo(0.5, 1e-9));
  });

  test('두 번째 호출은 파일이 사라져도 캐시 값을 준다', () async {
    final String path = await writePng('cached.png', 100, 50);

    final ImageSize? first = await probe.size(path);
    expect(first, isNotNull);

    File(path).deleteSync();
    expect(File(path).existsSync(), isFalse);

    final ImageSize? second = await probe.size(path);
    expect(second, isNotNull);
    expect(second!.width, 100);
    expect(second.height, 50);
  });

  test('없는 파일 / 이미지 아닌 파일은 null, 예외 없음', () async {
    final ImageSize? missing = await probe.size(p('nope.png'));
    expect(missing, isNull);

    final String notImage = p('note.txt');
    await File(notImage).writeAsBytes(Uint8List.fromList(<int>[1, 2, 3, 4, 5]));
    final ImageSize? bad = await probe.size(notImage);
    expect(bad, isNull);

    // 실패도 캐시되어 이후에도 null이고 다시 IO하지 않는다.
    expect(probe.cached(p('nope.png')), isNull);
    expect(probe.cached(notImage), isNull);
  });

  test('maxConcurrent=1 이면 동시 진행 수가 1을 넘지 않는다', () async {
    probe.maxConcurrent = 1;
    final List<String> paths = <String>[
      await writePng('a.png', 10, 20),
      await writePng('b.png', 30, 40),
      await writePng('c.png', 50, 60),
    ];

    final List<Future<ImageSize?>> futures =
        paths.map((String path) => probe.size(path)).toList(growable: false);

    // 첫 요청이 동기적으로 슬롯을 잡고, 나머지는 큐에서 기다린다.
    expect(probe.inFlight, 1);

    int maxSeen = probe.inFlight;
    bool done = false;
    unawaited(Future.wait(futures).then((_) => done = true));
    while (!done) {
      maxSeen = math.max(maxSeen, probe.inFlight);
      await Future<void>.delayed(Duration.zero);
    }

    final List<ImageSize?> results = await Future.wait(futures);
    expect(maxSeen, lessThanOrEqualTo(1));
    expect(probe.inFlight, 0);
    expect(results[0]!.height, 20);
    expect(results[1]!.height, 40);
    expect(results[2]!.height, 60);
  });

  test('cached()는 캐시 전 null, 캐시 후 값을 준다', () async {
    final String path = await writePng('c.png', 64, 32);

    expect(probe.cached(path), isNull);
    await probe.size(path);
    final ImageSize? hit = probe.cached(path);
    expect(hit, isNotNull);
    expect(hit!.width, 64);
    expect(hit.height, 32);

    probe.clear();
    expect(probe.cached(path), isNull);
  });
}
