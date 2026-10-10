import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/image_size_probe.dart';
import 'package:laf_gallery/widgets/entry_view.dart';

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

  test('그림 헤더에서 실제 비율(높이/너비)을 읽는다', () async {
    final Directory dir = Directory.systemTemp.createTempSync('laf_asp');
    addTearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {
        // 이미지 디코더가 잡고 있으면 실패할 수 있다.
      }
    });
    final File tall = File('${dir.path}${Platform.pathSeparator}tall.png')
      ..writeAsBytesSync(await _pngOfSize(2, 6));

    final ImageSize? size = await ImageSizeProbe.instance.size(tall.path);
    expect(size, isNotNull);
    expect(size!.aspect, closeTo(3.0, 0.01));
  });

  test('엇갈림 배치는 항목 비율대로 타일 높이를 잡는다(정사각 고정 아님)', () {
    final List<PlacedTile> placed = packVertical(
      const <EntryItem>[
        EntryItem(id: 'a', title: 'a', aspect: 3),
        EntryItem(id: 'b', title: 'b', aspect: 1),
      ],
      columns: 2,
      width: 200,
    );
    expect(placed.length, 2);
    expect(placed[0].height / placed[0].width, closeTo(3.0, 0.01));
    expect(placed[1].height / placed[1].width, closeTo(1.0, 0.01));
  });
}
