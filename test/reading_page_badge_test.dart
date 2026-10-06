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
        const ui.Rect.fromLTWH(0, 0, 8, 8),
        ui.Paint()..color = const ui.Color(0xFF224466),
      );
      final ui.Image img = await rec.endRecording().toImage(8, 8);
      final ByteData? data =
          await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      if (data == null) return null;
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    });
    return bytes ?? Uint8List(0);
  }

  testWidgets('바가 숨겨지면 페이지 현황이 좌상단에 옅게 뜬다',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await ReadingSettingsStore.init();
    final Directory dir = Directory.systemTemp.createTempSync('laf_badge');
    addTearDown(() {
      try {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    final Uint8List bytes = await png(tester);
    final List<String> paths = <String>[
      for (int i = 0; i < 4; i++) ...<String>[
        (() {
          final File f = File('${dir.path}${Platform.pathSeparator}p$i.png');
          f.writeAsBytesSync(bytes);
          return f.path;
        })(),
      ],
    ];

    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: ReadingModeScreen(
          items: <ReadingItem>[
            for (int i = 0; i < paths.length; i++)
              ReadingItem.image('p$i', paths[i]),
          ],
          start: 1, // 2번째 항목 -> 2 / 4 · 50%
          title: '테스트',
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    // 리딩모드는 바가 숨겨진 상태로 열린다 -> 현황이 좌상단에 옅게 뜬다.
    final Finder badge = find.text('2 / 4 · 50%');
    expect(badge, findsOneWidget);
    final Rect r = tester.getRect(badge);
    expect(r.left, lessThan(400)); // 화면 왼쪽
    expect(r.top, lessThan(400)); // 위쪽

    // 톡 누르면 바가 나오고, 현황은 바(정보 구역)로 옮겨간다.
    await tester.tapAt(const Offset(400, 800));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('2 / 4 · 50%'), findsNothing);
    expect(find.textContaining('2 / 4'), findsWidgets);

    // 다시 숨기면 좌상단 현황이 돌아온다.
    await tester.tapAt(const Offset(400, 800));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('2 / 4 · 50%'), findsOneWidget);
  });
}
