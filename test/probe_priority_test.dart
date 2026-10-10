import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/image_size_probe.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 지정한 크기의 단색 PNG.
Future<Uint8List> _pngOfSize(int w, int h) async {
  final ui.PictureRecorder rec = ui.PictureRecorder();
  final Canvas canvas = Canvas(rec);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    Paint()..color = const Color(0xFF336699),
  );
  final ui.Image img = await rec.endRecording().toImage(w, h);
  final ByteData? data = await img.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
    dir = Directory.systemTemp.createTempSync('laf_probe');
    ImageSizeProbe.instance.clear();
    ImageSizeProbe.instance.maxConcurrent = 1;
  });

  tearDown(() {
    ImageSizeProbe.instance.maxConcurrent = 4;
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('보이는 항목을 우선하면 큐 맨 앞에서 먼저 끝난다', () async {
    final Uint8List bytes = await _pngOfSize(4, 8);
    final File a = File('${dir.path}${Platform.pathSeparator}a.png')
      ..writeAsBytesSync(bytes);
    final File b = File('${dir.path}${Platform.pathSeparator}b.png')
      ..writeAsBytesSync(bytes);
    final File c = File('${dir.path}${Platform.pathSeparator}c.png')
      ..writeAsBytesSync(bytes);

    final List<String> done = <String>[];
    // a가 먼저 실행되고, b·c는 큐에서 기다린다.
    final Future<ImageSize?> fa = ImageSizeProbe.instance
        .size(a.path)
        .then((ImageSize? s) {
          done.add('a');
          return s;
        });
    final Future<ImageSize?> fb = ImageSizeProbe.instance
        .size(b.path)
        .then((ImageSize? s) {
          done.add('b');
          return s;
        });
    final Future<ImageSize?> fc = ImageSizeProbe.instance
        .size(c.path)
        .then((ImageSize? s) {
          done.add('c');
          return s;
        });

    // 화면에 c가 보이면 c를 맨 앞으로 당긴다.
    ImageSizeProbe.instance.prioritizeKeys(<String>[
      ImageSizeProbe.instance.keyOf(c.path),
    ]);

    await Future.wait(<Future<ImageSize?>>[fa, fb, fc]);
    expect(done.length, 3);
    expect(done[1], 'c', reason: '우선 지정한 항목이 두 번째로 끝나야 한다');
    expect(done[2], 'b');
  });

  test('네트워크 동시 요청 수: 기본 8, 2~12로 제한', () {
    final SettingsStore s = SettingsStore.instance;
    expect(s.networkConcurrency, 8);
    s.setNetworkConcurrency(20);
    expect(s.networkConcurrency, 12);
    s.setNetworkConcurrency(0);
    expect(s.networkConcurrency, 2);
    s.setNetworkConcurrency(6);
    expect(s.networkConcurrency, 6);
  });
}
