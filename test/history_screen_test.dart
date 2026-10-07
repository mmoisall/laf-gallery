import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/favorites_store.dart';
import 'package:laf_gallery/data/history_store.dart';
import 'package:laf_gallery/data/reading_settings.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/book_preview_screen.dart';
import 'package:laf_gallery/screens/history_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
    await ReadingSettingsStore.init();
    await HistoryStore.init();
    await FavoritesStore.init();
  });

  /// 실제로 디코드 가능한 1x1 PNG 바이트.
  Future<Uint8List> makePng(WidgetTester tester) async {
    final Uint8List? bytes = await tester.runAsync<Uint8List?>(() async {
      final ui.PictureRecorder recorder = ui.PictureRecorder();
      final ui.Canvas canvas = ui.Canvas(recorder);
      canvas.drawRect(
        const ui.Rect.fromLTWH(0, 0, 2, 2),
        ui.Paint()..color = const ui.Color(0xFF3366FF),
      );
      final ui.Image image = await recorder.endRecording().toImage(2, 2);
      final ByteData? data =
          await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) return null;
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    });
    return bytes ?? Uint8List(0);
  }

  HistoryEntry bookEntry({
    String id = '/books/comic.cbz',
    int pageCount = 240,
    int lastPage = 12,
    String? thumb,
  }) =>
      HistoryEntry(
        id: id,
        name: 'comic.cbz',
        kind: HistoryKind.book,
        location: '/books',
        pageCount: pageCount,
        lastPage: lastPage,
        thumb: thumb,
        viewedAt: DateTime.now(),
      );

  testWidgets('항목에 페이지 분수·퍼센트·진행 막대·보던 위치가 보인다',
      (WidgetTester tester) async {
    HistoryStore.resetForTest(<HistoryEntry>[bookEntry()]);
    await tester.pumpWidget(const MaterialApp(home: HistoryScreen()));
    await tester.pump();

    expect(find.text('comic.cbz'), findsOneWidget);
    expect(find.textContaining('12 / 240 · 5%'), findsOneWidget);
    expect(find.text('12페이지에서 계속'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    final LinearProgressIndicator bar = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(bar.value, closeTo(12 / 240, 1e-6));
  });

  testWidgets('썸네일 파일이 있으면 사진, 없으면 종류 아이콘', (WidgetTester tester) async {
    final Directory dir = Directory.systemTemp.createTempSync('laf_hist');
    addTearDown(() {
      try {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    final Uint8List png = await makePng(tester);
    final String thumbPath = '${dir.path}${Platform.pathSeparator}t.png';
    File(thumbPath).writeAsBytesSync(png);

    HistoryStore.resetForTest(<HistoryEntry>[
      bookEntry(id: '/a', thumb: thumbPath), // 파일 있음 → 사진
      bookEntry(id: '/b', thumb: '${dir.path}${Platform.pathSeparator}none.png'),
      bookEntry(id: '/c'), // thumb 없음
    ]);
    await tester.pumpWidget(const MaterialApp(home: HistoryScreen()));
    await tester.pump();

    expect(find.byType(Image), findsOneWidget);
    expect(find.byIcon(Icons.menu_book_outlined), findsNWidgets(2));
  });

  testWidgets('기록 비우기 버튼이 목록을 비운다', (WidgetTester tester) async {
    HistoryStore.resetForTest(<HistoryEntry>[bookEntry()]);
    await tester.pumpWidget(const MaterialApp(home: HistoryScreen()));
    await tester.pump();
    expect(find.text('comic.cbz'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.delete_sweep_outlined));
    await tester.pump();

    expect(HistoryStore.instance.entries, isEmpty);
    expect(find.text('아직 열람 기록이 없습니다'), findsOneWidget);
  });

  testWidgets('책 기록을 누르면 미리보기 화면이 뜬다(처음부터/이어보기/갤모드)',
      (WidgetTester tester) async {
    HistoryStore.resetForTest(<HistoryEntry>[bookEntry()]);
    await tester.pumpWidget(const MaterialApp(home: HistoryScreen()));
    await tester.pump();

    await tester.tap(find.text('comic.cbz'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(BookPreviewScreen), findsOneWidget);
    expect(find.text('처음부터'), findsOneWidget);
    expect(find.text('이어보기'), findsOneWidget);
    expect(find.text('갤러리모드로 열기'), findsOneWidget);
  });

  testWidgets('기록이 없으면 안내 문구', (WidgetTester tester) async {
    HistoryStore.resetForTest();
    await tester.pumpWidget(const MaterialApp(home: HistoryScreen()));
    await tester.pump();
    expect(find.text('아직 열람 기록이 없습니다'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });
}
