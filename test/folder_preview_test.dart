import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/favorites_store.dart';
import 'package:laf_gallery/data/history_store.dart';
import 'package:laf_gallery/data/thumb_cache.dart';
import 'package:laf_gallery/data/reading_settings.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/folder_preview_screen.dart';
import 'package:laf_gallery/screens/gallery_mode_screen.dart';
import 'package:laf_gallery/screens/reading_mode_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;

  Future<Uint8List> png(WidgetTester tester) async {
    final Uint8List? bytes = await tester.runAsync<Uint8List?>(() async {
      final ui.PictureRecorder rec = ui.PictureRecorder();
      ui.Canvas(rec).drawRect(
        const ui.Rect.fromLTWH(0, 0, 24, 24),
        ui.Paint()..color = const ui.Color(0xFF4488CC),
      );
      final ui.Image img = await rec.endRecording().toImage(24, 24);
      final ByteData? data =
          await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      if (data == null) return null;
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    });
    return bytes ?? Uint8List(0);
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{'fsMode': 'direct'});
    await SettingsStore.init();
    SettingsStore.instance.setFsSource('direct');
    await ReadingSettingsStore.init();
    await HistoryStore.init();
    await FavoritesStore.init();
    dir = Directory.systemTemp.createTempSync('laf_fprev');
  });

  tearDown(() {
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } catch (_) {
      // 이미지 디코더가 잡고 있으면 실패할 수 있다.
    }
  });

  Future<String> writeFolder(WidgetTester tester, {int count = 8}) async {
    final Uint8List bytes = await png(tester);
    for (int i = 1; i <= count; i++) {
      File('${dir.path}${Platform.pathSeparator}p$i.png')
          .writeAsBytesSync(bytes);
    }
    return dir.path;
  }

  Future<void> pump(WidgetTester tester, String folder, String? focus) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (BuildContext context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showFolderPreview(
                    context,
                    path: folder,
                    name: '내 폴더',
                    focusPath: focus,
                  ),
                  child: const Text('열기'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('열기'));
      await tester.pump();
      // 폴더 목록(실제 IO)이 끝날 때까지 돌린다.
      for (int i = 0; i < 12; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        await tester.pump();
      }
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
  }

  testWidgets('보던 항목을 가운데에 두고 이전/다음 항목이 함께 보인다',
      (WidgetTester tester) async {
    final String folder = await writeFolder(tester);
    final String focus = '$folder${Platform.pathSeparator}p5.png';

    await pump(tester, folder, focus);

    expect(find.byType(FolderPreviewScreen), findsOneWidget);
    // 가운데 항목 = 보던 항목(5번째).
    expect(find.text('5 / 8'), findsOneWidget);
    // 이전/다음 항목 썸네일이 함께 그려진다.
    expect(find.byType(FileThumb), findsWidgets);
    // 세 가지 동작 버튼.
    expect(find.text('처음부터'), findsOneWidget);
    expect(find.text('이어보기'), findsOneWidget);
    expect(find.text('갤러리모드로 열기'), findsOneWidget);

    final Stack stack = tester.widget<Stack>(
      find.byKey(const Key('folder_preview_stack')),
    );
    expect(stack.children.last.key, const ValueKey<String>('folder_preview_center'));
    final List<Positioned> cards = stack.children.cast<Positioned>().toList();
    final Positioned center = cards.last;
    // 중앙 카드가 맨 위에 그려지고, 모든 카드의 윗선은 맞는다.
    expect(cards.every((Positioned card) => card.top == center.top), isTrue);
  });
  testWidgets('이어보기 -> 보던 항목부터 리딩모드가 열린다', (WidgetTester tester) async {
    final String folder = await writeFolder(tester);
    await pump(tester, folder, '$folder${Platform.pathSeparator}p5.png');

    await tester.tap(find.text('이어보기'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final ReadingModeScreen screen =
        tester.widget<ReadingModeScreen>(find.byType(ReadingModeScreen));
    expect(screen.start, 4);
  });

  testWidgets('갤러리모드로 열기 -> 그 폴더가 갤모드로 열린다',
      (WidgetTester tester) async {
    final String folder = await writeFolder(tester);
    await pump(tester, folder, null);

    await tester.tap(find.text('갤러리모드로 열기'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final GalleryModeScreen screen =
        tester.widget<GalleryModeScreen>(find.byType(GalleryModeScreen));
    expect(screen.startPath, folder);
  });

  testWidgets('빈 화면을 누르면 닫힌다', (WidgetTester tester) async {
    final String folder = await writeFolder(tester);
    await pump(tester, folder, null);
    // 화면 전환 애니메이션이 끝난 뒤에 누른다.
    await tester.pumpAndSettle();

    // 항목 사이 빈 자리를 누른다(스트립 위).
    await tester.tapAt(const Offset(400, 300));
    await tester.pumpAndSettle();

    expect(find.byType(FolderPreviewScreen), findsNothing);
  });
}
