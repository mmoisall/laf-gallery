import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/reading_settings.dart';
import 'package:laf_gallery/screens/reading_mode_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const Size vp = Size(1000, 1600);

  ReadingSettings s(ReadingAxis axis, ReadingFit fit, {double margin = 1.0}) =>
      ReadingSettings(
        flow: ReadingFlow.scroll,
        axis: axis,
        pages: ReadingPages.off,
        fit: fit,
        customScale: margin,
      );

  group('맞춤 크기: 주 방향(스크롤 방향)은 자르지 않는다', () {
    test('상하 스크롤 + 세로로 긴 페이지', () {
      // 높이/너비 = 2 (예: 1000x2000 스캔본)
      expect(
        readingContentSize(
          s(ReadingAxis.vertical, ReadingFit.contain),
          vp,
          2.0,
        ),
        const Size(800, 1600), // 담기: 화면 안에 전부
      );
      expect(
        readingContentSize(
          s(ReadingAxis.vertical, ReadingFit.fitWidth),
          vp,
          2.0,
        ),
        const Size(1000, 2000), // 좌우 꽉: 세로로 이어짐
      );
      // 커스텀: 100% = 담기 그대로, 0% = 좌우 여백 없음(= 좌우 꽉)
      expect(
        readingContentSize(
          s(ReadingAxis.vertical, ReadingFit.custom, margin: 1.0),
          vp,
          2.0,
        ),
        const Size(800, 1600),
      );
      expect(
        readingContentSize(
          s(ReadingAxis.vertical, ReadingFit.custom, margin: 0.0),
          vp,
          2.0,
        ),
        const Size(1000, 2000),
      );
      expect(
        readingContentSize(
          s(ReadingAxis.vertical, ReadingFit.custom, margin: 0.5),
          vp,
          2.0,
        ),
        const Size(900, 1800), // 좌우 여백을 절반만 남김
      );
    });

    test('좌우 스크롤 + 옆으로 긴 사진은 화면 밖으로 이어진다', () {
      // 높이/너비 = 0.5 (가로:세로 = 2:1 파노라마)
      expect(
        readingContentSize(
          s(ReadingAxis.horizontal, ReadingFit.contain),
          vp,
          0.5,
        ),
        const Size(1000, 500), // 담기: 화면 안에 전부
      );
      expect(
        readingContentSize(
          s(ReadingAxis.horizontal, ReadingFit.fitHeight),
          vp,
          0.5,
        ),
        const Size(3200, 1600), // 상하 꽉: 가로로 3200px 이어짐(자르지 않음)
      );
      // 커스텀: 위아래 여백을 줄여 나간다.
      expect(
        readingContentSize(
          s(ReadingAxis.horizontal, ReadingFit.custom, margin: 1.0),
          vp,
          0.5,
        ),
        const Size(1000, 500),
      );
      expect(
        readingContentSize(
          s(ReadingAxis.horizontal, ReadingFit.custom, margin: 0.0),
          vp,
          0.5,
        ),
        const Size(3200, 1600),
      );
      expect(
        readingContentSize(
          s(ReadingAxis.horizontal, ReadingFit.custom, margin: 0.5),
          vp,
          0.5,
        ),
        const Size(2100, 1050),
      );
    });

    test('정사각 사진은 상하 스크롤에서 좌우 여백이 없다', () {
      expect(
        readingContentSize(
          s(ReadingAxis.vertical, ReadingFit.custom, margin: 0.0),
          vp,
          1.0,
        ),
        readingContentSize(
          s(ReadingAxis.vertical, ReadingFit.custom, margin: 1.0),
          vp,
          1.0,
        ),
      );
    });
  });

  // ------------------------------------------------------------ 위젯 검증

  Future<Uint8List> makePng(
    WidgetTester tester, {
    required int width,
    required int height,
  }) async {
    final Uint8List? bytes = await tester.runAsync<Uint8List?>(() async {
      final ui.PictureRecorder recorder = ui.PictureRecorder();
      final ui.Canvas canvas = ui.Canvas(recorder);
      canvas.drawRect(
        ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
        ui.Paint()..color = const ui.Color(0xFF3366FF),
      );
      final ui.Image image =
          await recorder.endRecording().toImage(width, height);
      final ByteData? data =
          await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) return null;
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    });
    return bytes ?? Uint8List(0);
  }

  late Directory dir;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await ReadingSettingsStore.init();
    dir = Directory.systemTemp.createTempSync('laf_fit');
  });

  tearDown(() {
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  testWidgets('좌우 스크롤 + 상하 늘림: 항목이 화면보다 넓게 그려진다',
      (WidgetTester tester) async {
    final Uint8List bytes = await makePng(tester, width: 800, height: 200);
    final String path = '${dir.path}${Platform.pathSeparator}wide.png';
    File(path).writeAsBytesSync(bytes);
    await ReadingSettingsStore.instance.saveGlobal(const ReadingSettings(
      flow: ReadingFlow.scroll,
      axis: ReadingAxis.horizontal,
      pages: ReadingPages.off,
      fit: ReadingFit.fitHeight,
    ));
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: ReadingModeScreen(
          items: <ReadingItem>[ReadingItem.image('w', path)],
          title: 'wide',
        ),
      ),
    );
    for (int i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }

    // 원본 비율 4:1 (높이/너비 = 0.25) -> 상하 꽉 = 6400x1600.
    final Size item = tester.getSize(find.byType(AspectProbe).first);
    expect(item.height, 1600);
    expect(item.width, 6400);
    // 화면(1000)보다 넓으니 잘리지 않고 옆으로 이어진다.
    final ListView list =
        tester.widget<ListView>(find.byKey(const Key('rd_scroller')));
    expect(list.scrollDirection, Axis.horizontal);
    expect(
      list.controller!.position.maxScrollExtent,
      greaterThan(5000),
    );
  });

  testWidgets('좌우 스크롤 + 담기: 옆으로 긴 사진은 화면 안에 담긴다',
      (WidgetTester tester) async {
    final Uint8List bytes = await makePng(tester, width: 800, height: 200);
    final String path = '${dir.path}${Platform.pathSeparator}wide2.png';
    File(path).writeAsBytesSync(bytes);
    await ReadingSettingsStore.instance.saveGlobal(const ReadingSettings(
      flow: ReadingFlow.scroll,
      axis: ReadingAxis.horizontal,
      fit: ReadingFit.contain,
    ));
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: ReadingModeScreen(
          items: <ReadingItem>[ReadingItem.image('w', path)],
          title: 'wide',
        ),
      ),
    );
    for (int i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }

    final Size item = tester.getSize(find.byType(AspectProbe).first);
    expect(item.width, 1000);
    expect(item.height, 250);
  });
}
