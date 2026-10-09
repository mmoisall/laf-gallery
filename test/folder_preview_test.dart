import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/favorites_store.dart';
import 'package:laf_gallery/data/gallery_request.dart';
import 'package:laf_gallery/data/history_store.dart';
import 'package:laf_gallery/data/thumb_cache.dart';
import 'package:laf_gallery/data/reading_settings.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/folder_preview_screen.dart';
import 'package:laf_gallery/screens/gallery_mode_screen.dart';
import 'package:laf_gallery/widgets/shell_insets.dart';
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
    // 동작 버튼(읽기 2 + 갤모드/탐색기 + 즐겨찾기/바로가기).
    expect(find.text('처음부터'), findsOneWidget);
    expect(find.text('이어보기'), findsOneWidget);
    expect(find.text('갤러리모드'), findsOneWidget);
    expect(find.text('탐색기'), findsOneWidget);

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

  /// 갤모드가 목록(실제 IO)을 다 읽을 때까지 프레임을 돌린다.
  ///
  /// 목록이 뜨면 파일 그룹 머리글('파일')이 함께 그려진다.
  Future<void> settleGallery(WidgetTester tester) async {
    for (int i = 0; i < 40; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump();
      if (find.text('파일').evaluate().isNotEmpty) return;
    }
  }

  /// 갤모드 안에서만 찾는다(뒤에 남아 있는 미리보기 화면의 글자와 섞이지 않게).
  Finder inGallery(Finder matching) => find.descendant(
    of: find.byType(GalleryModeScreen),
    matching: matching,
  );

  testWidgets('갤러리모드로 열기 -> 그 폴더가 미디어만 보이는 갤모드로 열린다',
      (WidgetTester tester) async {
    final String folder = await writeFolder(tester);
    // 미디어가 아닌 파일은 미리보기와 갤모드 어디에도 나오면 안 된다.
    File('${dir.path}${Platform.pathSeparator}note.txt').writeAsStringSync('x');
    await pump(tester, folder, null);

    await tester.tap(find.text('갤러리모드'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await settleGallery(tester);

    final GalleryModeScreen screen =
        tester.widget<GalleryModeScreen>(find.byType(GalleryModeScreen));
    expect(screen.startPath, folder);
    // 탐색기 기본 갤모드와 같은 규칙(미디어 파일만).
    expect(inGallery(find.text('p1.png')), findsOneWidget);
    expect(inGallery(find.text('note.txt')), findsNothing);
  });

  testWidgets('설정을 끄면 스트립이 가까운 항목에 붙는다', (WidgetTester tester) async {
    SettingsStore.instance.setPreviewStripFlow(false);
    final String folder = await writeFolder(tester);
    await pump(tester, folder, null);
    await tester.pumpAndSettle();

    final Finder stack = find.byKey(const Key('folder_preview_stack'));
    final Finder third = find.byKey(const ValueKey<String>('folder_preview_2'));
    final double rest = tester.getTopLeft(third).dx;

    // 반 칸쯤만 밀고 놓는다(가까운 항목 = 원래 자리).
    final TestGesture g = await tester.startGesture(tester.getCenter(stack));
    await g.moveBy(const Offset(-40, 0));
    await tester.pump();
    await g.moveBy(const Offset(-50, 0));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();

    // 항목 경계로 붙어 제자리로 돌아온다.
    expect(tester.getTopLeft(third).dx, closeTo(rest, 1));
    expect(find.text('1 / 8'), findsOneWidget);
  });

  testWidgets('스트립은 끄는 동안 손가락을 따라 미끄러지고, 놓으면 그 자리에 선다', (
    WidgetTester tester,
  ) async {
    final String folder = await writeFolder(tester);
    await pump(tester, folder, null);
    await tester.pumpAndSettle();

    final Finder stack = find.byKey(const Key('folder_preview_stack'));
    // 3번째 항목은 끄는 동안에도 멈춘 뒤에도 이웃으로 남는다.
    final Finder third = find.byKey(const ValueKey<String>('folder_preview_2'));
    final double rest = tester.getTopLeft(third).dx;

    final TestGesture g = await tester.startGesture(tester.getCenter(stack));
    // 첫 이동은 드래그 시작(손가락 여유)에 쓰인다.
    await g.moveBy(const Offset(-40, 0));
    await tester.pump();
    final double d1 = tester.getTopLeft(third).dx;
    await g.moveBy(const Offset(-50, 0));
    await tester.pump();
    final double d2 = tester.getTopLeft(third).dx;
    await g.moveBy(const Offset(-50, 0));
    await tester.pump();
    final double d3 = tester.getTopLeft(third).dx;
    // 예전에는 손을 떼야 바뀌었다. 이제는 끈 만큼 바로 미끄러진다.
    expect(d2, closeTo(d1 - 50, 1));
    expect(d3, closeTo(d2 - 50, 1));
    expect(d3, lessThan(rest));

    await g.moveBy(const Offset(-160, 0));
    await tester.pump();
    final double beforeUp = tester.getTopLeft(third).dx;
    await g.up();
    await tester.pump();
    final double afterUp = tester.getTopLeft(third).dx;
    await tester.pumpAndSettle();
    final double settled = tester.getTopLeft(third).dx;

    // 손을 떼면 그 자리에 그대로 선다(항목 경계로 튕기지 않는다).
    expect(afterUp, closeTo(beforeUp, 1));
    expect(settled, closeTo(beforeUp, 1));
    // 지금 항목은 가장 가까운 항목이 된다.
    expect(find.text('2 / 8'), findsOneWidget);
  });

  testWidgets('세게 튕기면 관성으로 더 멀리 간다', (WidgetTester tester) async {
    final String folder = await writeFolder(tester);
    await pump(tester, folder, null);
    await tester.pumpAndSettle();

    final Finder stack = find.byKey(const Key('folder_preview_stack'));
    // 같은 거리를 천천히 끌면 제자리에 붙는다.
    final TestGesture g = await tester.startGesture(tester.getCenter(stack));
    await g.moveBy(const Offset(-40, 0));
    await tester.pump();
    await g.moveBy(const Offset(-20, 0));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    final int slow = _previewPage(tester);
    expect(slow, 1);

    // 같은 거리를 세게 튕기면 관성으로 두 칸 이상 굴러간다.
    await tester.fling(stack, const Offset(-60, 0), 1400);
    await tester.pumpAndSettle();
    expect(_previewPage(tester), greaterThan(slow + 1));
  });

  testWidgets('탐색기로 열기 -> 그 폴더가 폴더·모든 파일까지 보이는 갤모드로 열린다',
      (WidgetTester tester) async {
    final String folder = await writeFolder(tester);
    File('${dir.path}${Platform.pathSeparator}note.txt').writeAsStringSync('x');
    Directory('${dir.path}${Platform.pathSeparator}sub2').createSync();
    await pump(tester, folder, null);

    await tester.tap(find.text('탐색기'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await settleGallery(tester);

    final GalleryModeScreen screen =
        tester.widget<GalleryModeScreen>(find.byType(GalleryModeScreen));
    expect(screen.startPath, folder);
    // 탐색기는 미디어만 걸러내지 않는다 — 일반 파일과 폴더도 함께 보인다.
    expect(inGallery(find.text('p1.png')), findsOneWidget);
    expect(inGallery(find.text('note.txt')), findsOneWidget);
    expect(inGallery(find.text('sub2')), findsOneWidget);
  });

  testWidgets('미리보기 배경은 뒤 화면을 흐릴 수 있게 투명 라우트로 뜬다', (
    WidgetTester tester,
  ) async {
    final String folder = await writeFolder(tester);
    await pump(tester, folder, null);

    // BackdropFilter가 뒤 화면을 문지르려면 라우트가 불투명하면 안 된다.
    final ModalRoute<Object?>? route = ModalRoute.of(
      tester.element(find.byType(FolderPreviewScreen)),
    );
    expect(route, isNotNull);
    expect(route!.opaque, isFalse);
    expect(find.byType(BackdropFilter), findsWidgets);
  });

  testWidgets('탐색기 버튼은 셸의 탐색기 탭으로 그 폴더를 넘긴다',
      (WidgetTester tester) async {
    final String folder = await writeFolder(tester);
    GalleryRequest? asked;
    await tester.pumpWidget(
      MaterialApp(
        home: ShellNavigator(
          openInExplorer: (GalleryRequest request) => asked = request,
          child: Builder(
            builder: (BuildContext context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showFolderPreview(
                    context,
                    path: folder,
                    name: '내 폴더',
                  ),
                  child: const Text('열기'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    // 폴더 목록(실제 IO)은 runAsync 안에서 시작해야 끝난다.
    await tester.runAsync(() async {
      await tester.tap(find.text('열기'));
      await tester.pump();
      for (int i = 0; i < 12; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        await tester.pump();
      }
    });
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(FolderPreviewScreen), findsOneWidget);

    await tester.tap(find.text('탐색기'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // 셸에 그 폴더를 넘기고, 미리보기는 닫힌다(탐색기 탭으로 전환되므로).
    expect(asked?.scope, GalleryScope.folder);
    expect(asked?.path, folder);
    expect(find.byType(FolderPreviewScreen), findsNothing);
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

/// 미리보기 상단의 "N / M"에서 N(1부터)을 읽는다.
int _previewPage(WidgetTester tester) {
  final Finder f = find.textContaining(RegExp(r'^\d+ / \d+$'));
  return int.parse(tester.widget<Text>(f.first).data!.split(" / ").first);
}
