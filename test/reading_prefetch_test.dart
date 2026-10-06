import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/reading_settings.dart';
import 'package:laf_gallery/screens/reading_mode_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<Uint8List> png(WidgetTester tester) async {
    final Uint8List? bytes = await tester.runAsync<Uint8List?>(() async {
      final ui.PictureRecorder rec = ui.PictureRecorder();
      ui.Canvas(rec).drawRect(
        const ui.Rect.fromLTWH(0, 0, 40, 40),
        ui.Paint()..color = const ui.Color(0xFF336699),
      );
      final ui.Image img = await rec.endRecording().toImage(40, 40);
      final ByteData? data =
          await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      if (data == null) return null;
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    });
    return bytes ?? Uint8List(0);
  }

  testWidgets('지금 보는 페이지 주변을 미리 읽어 둔다(넘길 때 렉 방지)',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await ReadingSettingsStore.init();
    // 페이지 넘김 모드(주변을 미리 읽는지 확인하기 쉽다).
    await ReadingSettingsStore.instance.saveGlobal(const ReadingSettings(
      axis: ReadingAxis.horizontal,
      flow: ReadingFlow.paged,
    ));

    final Directory dir = Directory.systemTemp.createTempSync('laf_pref');
    addTearDown(() {
      try {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    final Uint8List bytes = await png(tester);
    final List<String> paths = <String>[];
    for (int i = 0; i < 12; i++) {
      final File f = File('${dir.path}${Platform.pathSeparator}p$i.png');
      f.writeAsBytesSync(bytes);
      paths.add(f.path);
    }

    final List<int> resolved = <int>[];
    final List<ReadingItem> items = <ReadingItem>[
      for (int i = 0; i < paths.length; i++)
        ReadingItem.lazy(
          'p$i',
          ReadingItemKind.image,
          () async {
            resolved.add(i);
            return paths[i];
          },
          id: 'p$i',
        ),
    ];

    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: ReadingModeScreen(items: items, start: 5, title: '미리읽기'),
      ),
    );
    for (int i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 40));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }

    // 지금(5) 주변(3..7)은 미리 읽는다.
    expect(resolved, contains(4));
    expect(resolved, contains(6));
    expect(resolved, contains(3));
    expect(resolved, contains(7));
    // 멀리 있는 항목은 건드리지 않는다.
    expect(resolved.where((int i) => i <= 2 || i >= 8), isEmpty);
  });
}
