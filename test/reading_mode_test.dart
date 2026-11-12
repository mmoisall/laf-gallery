import 'dart:math' as math;
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/favorites_store.dart';
import 'package:laf_gallery/data/history_store.dart';
import 'package:laf_gallery/data/reading_settings.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/reading_mode_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 4x4 단색 PNG 바이트를 만든다(실제로 디코드 가능한 이미지).
Future<Uint8List> makePng(WidgetTester tester) async {
  final Uint8List? bytes = await tester.runAsync(() async {
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final ui.Canvas canvas = ui.Canvas(recorder);
    canvas.drawRect(
      const ui.Rect.fromLTWH(0, 0, 4, 4),
      ui.Paint()..color = const ui.Color(0xFF3366FF),
    );
    final ui.Image image = await recorder.endRecording().toImage(4, 4);
    final ByteData? data =
        await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (data == null) return Uint8List(0);
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  });
  return bytes ?? Uint8List(0);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late String img1;
  late String img2;
  late String txt;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    ReadingSettingsStore.tabletProbeOverride = () => false;
    await ReadingSettingsStore.init();
    await SettingsStore.init();
    await HistoryStore.init();
    await FavoritesStore.init();
    // 테스트마다 스토어 상태를 비운다(기록·북마크가 다음 테스트로 새지 않게).
    HistoryStore.instance.clear();
    for (final FavoriteEntry e in FavoritesStore.instance.entries) {
      FavoritesStore.instance.remove(e.id);
    }
    dir = Directory.systemTemp.createTempSync('laf_rm');
    img1 = '${dir.path}${Platform.pathSeparator}a.png';
    img2 = '${dir.path}${Platform.pathSeparator}b.png';
    txt = '${dir.path}${Platform.pathSeparator}note.txt';
  });

  tearDown(() {
    ReadingSettingsStore.tabletProbeOverride = null;
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } catch (_) {
      // Windows에서 이미지 디코더가 파일을 잡고 있으면 삭제가 실패할 수 있다.
    }
  });

  /// 실시간 I/O(dart:io) 완료를 기다린다.
  Future<void> settleAsync(WidgetTester tester) async {
    for (int i = 0; i < 25; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
  }

  void sizeUp(WidgetTester tester) {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  Future<ReadingModeScreenState> pumpScreen(
    WidgetTester tester,
    List<ReadingItem> items, {
    String title = '읽기',
  }) async {
    sizeUp(tester);
    await tester.pumpWidget(
      MaterialApp(home: ReadingModeScreen(items: items, title: title)),
    );
    await tester.pump();
    await tester.pump();
    return tester.state<ReadingModeScreenState>(
      find.byType(ReadingModeScreen),
    );
  }

  Future<void> openToolbar(WidgetTester tester) async {
    await tester.tapAt(const Offset(800, 500));
    await tester.pump();
  }

  Future<void> writeImages(WidgetTester tester) async {
    final Uint8List bytes = await makePng(tester);
    File(img1).writeAsBytesSync(bytes);
    File(img2).writeAsBytesSync(bytes);
  }

  // ------------------------------------------------------ 순수 계산 로직

  testWidgets('Custom 리더 기본값은 저장값 없는 새 콘텐츠에만 적용된다',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'readerTwoPage': true,
      'readerCrop': true,
    });
    await ReadingSettingsStore.init();
    await SettingsStore.init();
    await writeImages(tester);

    final ReadingModeScreenState state =
        await pumpScreen(tester, <ReadingItem>[
      ReadingItem.image('a', img1),
      ReadingItem.image('b', img2),
    ]);
    expect(state.settings.pages, ReadingPages.two);
    expect(state.settings.fit, ReadingFit.fitWidth);

    await ReadingSettingsStore.instance.saveForContent(
      img1,
      const ReadingSettings(pages: ReadingPages.one, fit: ReadingFit.contain),
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    final ReadingModeScreenState saved =
        await pumpScreen(tester, <ReadingItem>[
      ReadingItem.image('a', img1),
    ]);
    expect(saved.settings.pages, ReadingPages.one);
    expect(saved.settings.fit, ReadingFit.contain);
  });

  testWidgets('북마크처럼 지연 경로로 연 폴더도 같은 히스토리 id로 남는다',
      (WidgetTester tester) async {
    await writeImages(tester);
    // 즐겨찾기에서 폴더 북마크로 여는 것과 같은 형태(경로를 나중에 푸는 항목).
    await pumpScreen(tester, <ReadingItem>[
      ReadingItem.lazy('a.png', ReadingItemKind.image, () async => img1),
      ReadingItem.lazy('b.png', ReadingItemKind.image, () async => img2),
    ]);
    await settleAsync(tester);

    final List<HistoryEntry> folders = HistoryStore.instance.entries
        .where((HistoryEntry e) => e.kind == HistoryKind.folder)
        .toList();
    expect(folders.length, 1, reason: '폴더 하나로만 기록되어야 한다');
    String norm(String v) => v.replaceAll(r'\', '/');
    expect(
      norm(folders.first.id),
      'folder:${norm(dir.path)}',
      reason: '갤러리에서 연 것과 같은 id(공통 부모 폴더)여야 한다',
    );
  });
  test('bookSpreads: 표지/마지막 보정', () {
    expect(bookSpreads(0), isEmpty);

    List<List<int?>> flat(List<BookSpread> s) =>
        s.map((BookSpread e) => <int?>[e.left, e.right]).toList();

    expect(flat(bookSpreads(1)), <List<int?>>[
      <int?>[0, null],
    ]);
    expect(flat(bookSpreads(2)), <List<int?>>[
      <int?>[0, null],
      <int?>[1, null],
    ]);
    expect(flat(bookSpreads(3)), <List<int?>>[
      <int?>[0, null],
      <int?>[1, 2],
    ]);
    expect(flat(bookSpreads(4)), <List<int?>>[
      <int?>[0, null],
      <int?>[1, 2],
      <int?>[3, null],
    ]);
    expect(flat(bookSpreads(5)), <List<int?>>[
      <int?>[0, null],
      <int?>[1, 2],
      <int?>[3, 4],
    ]);
    expect(bookSpreads(5).map((BookSpread s) => s.count).toList(), <int>[1, 2, 2]);
  });

  test('effectivePageCount: 페이지 모드/자동', () {
    expect(
      effectivePageCount(
        ReadingPages.one,
        viewportWidth: 1000,
        viewportHeight: 500,
      ),
      1,
    );
    expect(
      effectivePageCount(
        ReadingPages.two,
        viewportWidth: 500,
        viewportHeight: 1000,
      ),
      2,
    );
    expect(
      effectivePageCount(
        ReadingPages.off,
        viewportWidth: 1000,
        viewportHeight: 500,
      ),
      1,
    );
    expect(
      effectivePageCount(
        ReadingPages.auto,
        viewportWidth: 1000,
        viewportHeight: 500,
      ),
      2,
    );
    expect(
      effectivePageCount(
        ReadingPages.auto,
        viewportWidth: 500,
        viewportHeight: 1000,
      ),
      1,
    );
  });

  // ---------------------------------------------------------- 위젯 동작

  testWidgets('탭 -> 툴바 보임, 재탭 -> 숨김', (WidgetTester tester) async {
    await writeImages(tester);
    await pumpScreen(tester, <ReadingItem>[
      ReadingItem.image('a', img1),
      ReadingItem.image('b', img2),
    ]);

    expect(find.byKey(const Key('reading_toolbar')), findsNothing);
    expect(find.byType(PageView), findsOneWidget);

    await openToolbar(tester);
    expect(find.byKey(const Key('reading_toolbar')), findsOneWidget);

    await tester.tapAt(const Offset(800, 500));
    await tester.pump();
    expect(find.byKey(const Key('reading_toolbar')), findsNothing);
  });

  testWidgets('여백제거/방식/방향/간격 변경이 상태에 반영', (WidgetTester tester) async {
    await writeImages(tester);
    final ReadingModeScreenState state = await pumpScreen(tester, <ReadingItem>[
      ReadingItem.image('a', img1),
      ReadingItem.image('b', img2),
    ]);
    await openToolbar(tester);

    expect(state.settings.fit, ReadingFit.contain);
    await tester.tap(find.byKey(const Key('rd_fit')));
    await tester.pump();
    expect(state.settings.fit, ReadingFit.fitWidth);
    await tester.tap(find.byKey(const Key('rd_fit')));
    await tester.pump();
    expect(state.settings.fit, ReadingFit.fitHeight);

    expect(state.settings.flow, ReadingFlow.paged);
    await tester.tap(find.byKey(const Key('rd_flow')));
    await tester.pump();
    expect(state.settings.flow, ReadingFlow.scroll);
    // 넘김 -> 스크롤이면 PageView가 아니라 ListView.
    expect(find.byKey(const Key('rd_scroller')), findsOneWidget);

    expect(state.settings.axis, ReadingAxis.horizontal);
    await tester.tap(find.byKey(const Key('rd_axis')));
    await tester.pump();
    expect(state.settings.axis, ReadingAxis.vertical);

    expect(state.settings.gap, 0);
    await tester.tap(find.byKey(const Key('rd_gap')));
    await tester.pumpAndSettle();
    expect(find.text('페이지 간격'), findsOneWidget);
    await tester.drag(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(Slider),
      ),
      const Offset(200, 0),
    );
    await tester.pump();
    await tester.tap(find.text('적용'));
    await tester.pumpAndSettle();
    expect(state.settings.gap, greaterThan(0));
  });

  testWidgets('저장 다이얼로그 -> 전역 설정에 반영', (WidgetTester tester) async {
    await writeImages(tester);
    await pumpScreen(tester, <ReadingItem>[ReadingItem.image('a', img1)]);
    await openToolbar(tester);

    await tester.tap(find.byKey(const Key('rd_fit')));
    await tester.pump();
    expect(ReadingSettingsStore.instance.global.fit, ReadingFit.contain);

    await tester.tap(find.byKey(const Key('rd_save')));
    await tester.pumpAndSettle();
    expect(find.text('전역 설정으로'), findsOneWidget);
    expect(find.text('이 콘텐츠에만'), findsOneWidget);
    await tester.tap(find.text('전역 설정으로'));
    await tester.pumpAndSettle();

    expect(ReadingSettingsStore.instance.global.fit, ReadingFit.fitWidth);
  });

  testWidgets('프리셋 적용', (WidgetTester tester) async {
    await writeImages(tester);
    final ReadingModeScreenState state =
        await pumpScreen(tester, <ReadingItem>[ReadingItem.image('a', img1)]);
    await openToolbar(tester);

    await tester.tap(find.byKey(const Key('rd_preset')));
    await tester.pumpAndSettle();
    expect(find.text('웹툰'), findsOneWidget);
    await tester.tap(find.text('웹툰'));
    await tester.pumpAndSettle();

    expect(state.settings.flow, ReadingFlow.scroll);
    expect(state.settings.axis, ReadingAxis.vertical);
    expect(state.settings.pages, ReadingPages.off);
  });

  testWidgets('텍스트 뷰어 렌더 + 글자 크기', (WidgetTester tester) async {
    File(txt).writeAsStringSync('안녕하세요\n두 번째 줄');

    final ReadingModeScreenState state =
        await pumpScreen(tester, <ReadingItem>[ReadingItem.text('note', txt)]);

    await settleAsync(tester);

    expect(find.textContaining('안녕하세요'), findsOneWidget);
    expect(find.byKey(const Key('rd_text')), findsOneWidget);

    await openToolbar(tester);
    expect(find.byKey(const Key('rd_text_minus')), findsOneWidget);
    expect(state.settings.textScale, 1.0);
    await tester.tap(find.byKey(const Key('rd_text_plus')));
    await tester.pump();
    expect(state.settings.textScale, greaterThan(1.0));
  });

  testWidgets('없는 파일 -> 한국어 오류 + 다시 시도', (WidgetTester tester) async {
    final String missing = '${dir.path}${Platform.pathSeparator}none.png';
    sizeUp(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: ReadingModeScreen(
          items: <ReadingItem>[ReadingItem.image('x', missing)],
          title: '읽기',
        ),
      ),
    );
    await tester.pump();

    expect(find.textContaining('파일을 찾을 수 없습니다'), findsOneWidget);
    expect(find.text('다시 시도'), findsOneWidget);
  });

  testWidgets('lazy 이미지 2개가 리졸버를 통해 렌더', (WidgetTester tester) async {
    final Uint8List bytes = await makePng(tester);
    File(img1).writeAsBytesSync(bytes);
    File(img2).writeAsBytesSync(bytes);

    await pumpScreen(tester, <ReadingItem>[
      ReadingItem.lazy('a', ReadingItemKind.image, () async => img1),
      ReadingItem.lazy('b', ReadingItemKind.image, () async => img2),
    ]);
    await tester.pump();

    expect(find.byType(PageView), findsOneWidget);
    expect(find.byType(Image), findsWidgets);
  });

  testWidgets('lazy 이미지 리졸버가 null이면 오류 문구', (WidgetTester tester) async {
    await pumpScreen(tester, <ReadingItem>[
      ReadingItem.lazy('a', ReadingItemKind.image, () async => null),
      ReadingItem.lazy('b', ReadingItemKind.image, () async => img2),
    ]);
    await tester.pump();

    expect(find.textContaining('경로를 확인할 수 없습니다'), findsOneWidget);
    expect(find.text('다시 시도'), findsOneWidget);
  });

  testWidgets('video 항목 2개가 좌우 넘김으로 이동', (WidgetTester tester) async {
    final String v1 = '${dir.path}${Platform.pathSeparator}v1.mp4';
    final String v2 = '${dir.path}${Platform.pathSeparator}v2.mp4';

    final ReadingModeScreenState state = await pumpScreen(tester, <ReadingItem>[
      ReadingItem.video('v1', v1),
      ReadingItem.video('v2', v2),
    ]);
    await tester.pump();

    expect(find.byKey(const Key('rd_video_pager')), findsOneWidget);
    expect(state.videoIndex, 0);

    await tester.drag(
      find.byKey(const Key('rd_video_pager')),
      const Offset(-1200, 0),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();

    expect(state.videoIndex, 1);
  });

  testWidgets('저장된 동영상 기본값이 플레이어 세션에 적용된다', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'videoDefaultSpeed': 1.5,
      'videoLoop': true,
      'videoMuted': true,
      'videoFill': true,
    });
    await ReadingSettingsStore.init();
    await SettingsStore.init();
    final String path = '${dir.path}${Platform.pathSeparator}v.mp4';
    final ReadingModeScreenState state = await pumpScreen(tester, <ReadingItem>[
      ReadingItem.video('v', path),
    ]);

    expect(state.videoSpeed, 1.5);
    expect(state.videoLoop, isTrue);
    expect(state.videoMuted, isTrue);
    expect(state.videoFill, isTrue);
  });

  testWidgets('상단 정보 구역: 파일 풀네임(2줄, 잘림 없음) + 반투명', (WidgetTester tester) async {
    final Uint8List bytes = await makePng(tester);
    File(img1).writeAsBytesSync(bytes);
    const String longName =
        '아주 긴 이름의 이미지 파일 테스트 케이스 2026년 10월 스크린샷 모음집 최종본.png';

    await pumpScreen(tester, <ReadingItem>[
      ReadingItem.image(longName, img1),
    ]);
    await openToolbar(tester);

    expect(find.byKey(const Key('rd_info')), findsOneWidget);
    expect(find.text(longName), findsOneWidget);
    final Text nameWidget =
        tester.widget<Text>(find.byKey(const Key('rd_info_name')));
    expect(nameWidget.maxLines, 2);
    expect(nameWidget.softWrap, isTrue);

    // 정보 구역이 툴바 바로 위에 온다.
    final double infoBottom =
        tester.getBottomLeft(find.byKey(const Key('rd_info'))).dy;
    final double toolbarTop =
        tester.getTopLeft(find.byKey(const Key('reading_toolbar'))).dy;
    expect(infoBottom, lessThanOrEqualTo(toolbarTop + 0.5));

    // 상단/하단 모두 반투명(BackdropFilter) 처리.
    expect(find.byType(BackdropFilter), findsNWidgets(2));
  });

  testWidgets('하단 진행도바로는 이동하지 않고, 미리보기를 눌러야 이동한다',
      (WidgetTester tester) async {
    final Uint8List bytes = await makePng(tester);
    File(img1).writeAsBytesSync(bytes);

    final ReadingModeScreenState state = await pumpScreen(tester, <ReadingItem>[
      ReadingItem.image('a', img1),
      ReadingItem.image('b', img1),
      ReadingItem.image('c', img1),
    ]);
    await openToolbar(tester);

    expect(find.byKey(const Key('rd_scrubber')), findsOneWidget);
    expect(state.imageIndex, 0);

    // 슬라이더를 끝까지 밀고 손을 떼도 이동하지 않는다.
    await tester.drag(
      find.byKey(const Key('rd_scrubber')),
      const Offset(600, 0),
    );
    await tester.pumpAndSettle();
    expect(state.imageIndex, 0);
    // 미리보기는 남아 있다.
    expect(find.byKey(const Key('rd_scrub_preview')), findsOneWidget);

    // 미리보기에서 3번째 장을 누르면 그 페이지로 이동하고 미리보기가 닫힌다.
    await tester.tap(find.byKey(const ValueKey<String>('rd_scrub_card_2')));
    await tester.pumpAndSettle();
    expect(state.imageIndex, 2);
    expect(find.byKey(const Key('rd_scrub_preview')), findsNothing);
  });

  testWidgets('미리보기를 좌우로 밀면 하단바(슬라이더)도 함께 움직인다',
      (WidgetTester tester) async {
    final Uint8List bytes = await makePng(tester);
    File(img1).writeAsBytesSync(bytes);
    final ReadingModeScreenState state = await pumpScreen(tester, <ReadingItem>[
      for (int i = 0; i < 8; i++) ReadingItem.image('p$i', img1),
    ]);
    await openToolbar(tester);

    // 슬라이더를 살짝 밀어 미리보기를 연다.
    await tester.drag(
      find.byKey(const Key('rd_scrubber')),
      const Offset(60, 0),
    );
    await tester.pumpAndSettle();
    final Slider before = tester.widget<Slider>(
      find.byKey(const Key('rd_scrubber')),
    );

    // 미리보기를 왼쪽으로 밀면(다음 항목) 슬라이더 값이 따라 커진다.
    double offset() => tester
        .widget<ListView>(
          find.descendant(
            of: find.byKey(const Key('rd_scrub_preview')),
            matching: find.byType(ListView),
          ),
        )
        .controller!
        .offset;
    final double o0 = offset();
    await tester.drag(
      find.byKey(const Key('rd_scrub_preview')),
      const Offset(-60, 0),
    );
    await tester.pumpAndSettle();
    final double o1 = offset();
    await tester.drag(
      find.byKey(const Key('rd_scrub_preview')),
      const Offset(-60, 0),
    );
    await tester.pumpAndSettle();
    final double o2 = offset();
    final Slider after = tester.widget<Slider>(
      find.byKey(const Key('rd_scrubber')),
    );

    expect(after.value, greaterThan(before.value));
    // 미는 것만으로는 페이지가 바뀌지 않는다.
    expect(state.imageIndex, 0);
    // 민 만큼만 움직인다(항목 경계로 튕기지 않는다) — 손가락 따라 흐르듯.
    expect(o1 - o0, closeTo(40, 6));
    expect(o2 - o1, closeTo(o1 - o0, 6));
  });

  testWidgets('확대 후에는 이미지 밖으로 넘어가지 않고, 1배에서는 넘김이 살아 있다(삼성식)',
      (WidgetTester tester) async {
    final Uint8List bytes = await makePng(tester);
    File(img1).writeAsBytesSync(bytes);
    await pumpScreen(tester, <ReadingItem>[ReadingItem.image('a', img1)]);
    await openToolbar(tester);

    final InteractiveViewer viewer = tester.widget<InteractiveViewer>(
      find.byType(InteractiveViewer).first,
    );
    final TransformationController tc = viewer.transformationController!;
    expect(tc.value.getMaxScaleOnAxis(), closeTo(1, 0.001));
    // 1배에서는 끌어도 이동하지 않는다(넘김/스크롤이 그대로 쓰인다).
    expect(viewer.panEnabled, isFalse);
    expect(viewer.boundaryMargin, EdgeInsets.zero);

    // 더블탭으로 2.5배 확대(탭한 지점 기준).
    final Offset center = tester.getCenter(find.byType(InteractiveViewer).first);
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(center);
    await tester.pump();
    expect(tc.value.getMaxScaleOnAxis(), closeTo(2.5, 0.01));
    expect(
      tester.widget<InteractiveViewer>(find.byType(InteractiveViewer).first).panEnabled,
      isTrue,
    );

    // 크게 끌어도 이미지 경계 밖으로는 나가지 않는다(삼성 갤러리식).
    await tester.drag(find.byType(InteractiveViewer).first, const Offset(2000, 0));
    await tester.pumpAndSettle();
    expect(tc.value.getTranslation().x, lessThanOrEqualTo(0.5));

  });

  testWidgets('스크러버 미리보기는 화면 안에 뜨고, 손을 떼도 남는다',
      (WidgetTester tester) async {
    final Uint8List bytes = await makePng(tester);
    File(img1).writeAsBytesSync(bytes);

    await pumpScreen(tester, <ReadingItem>[
      ReadingItem.image('a', img1),
      ReadingItem.image('b', img1),
    ]);
    await openToolbar(tester);

    expect(find.byKey(const Key('rd_scrub_preview')), findsNothing);

    final TestGesture gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('rd_scrubber'))),
    );
    await gesture.moveBy(const Offset(300, 0));
    await tester.pump();

    expect(find.byKey(const Key('rd_scrub_preview')), findsOneWidget);
    // 각 장 아래에 페이지 번호가 붙는다.
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);

    // 미리보기가 화면 밖으로 잘리지 않는다.
    final Size screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    final Rect preview = tester.getRect(
      find.byKey(const Key('rd_scrub_preview')),
    );
    expect(preview.left, greaterThanOrEqualTo(0));
    expect(preview.right, lessThanOrEqualTo(screen.width));
    expect(preview.top, greaterThanOrEqualTo(0));
    expect(preview.bottom, lessThanOrEqualTo(screen.height));

    // 뒤에 가운데 페이지가 크게(썸네일) 떠 있다.
    final Finder big = find.byKey(const Key('rd_scrub_big'));
    expect(big, findsOneWidget);
    final Rect bigRect = tester.getRect(big);
    expect(bigRect.width, greaterThan(preview.height * 0.8));
    expect(bigRect.left, greaterThanOrEqualTo(0));
    expect(bigRect.right, lessThanOrEqualTo(screen.width));
    expect(bigRect.top, greaterThanOrEqualTo(0));
    expect(bigRect.bottom, lessThanOrEqualTo(screen.height));

    // 손을 떼도 미리보기는 남아 있고, 바깥(뒷배경)을 누르면 닫힌다.
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('rd_scrub_preview')), findsOneWidget);

    await tester.tap(find.byKey(const Key('rd_scrub_backdrop')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('rd_scrub_preview')), findsNothing);
  });

  testWidgets('상단 툴바를 만지면 아이콘 아래 이름이 잠깐 뜬다',
      (WidgetTester tester) async {
    await writeImages(tester);
    await pumpScreen(tester, <ReadingItem>[
      ReadingItem.image('a', img1),
      ReadingItem.image('b', img2),
    ]);
    await openToolbar(tester);

    // 툴바가 보이지만 아직 이름은 없다.
    expect(find.byKey(const Key('reading_toolbar')), findsOneWidget);
    expect(find.text('간격'), findsNothing);

    // 툴바를 만지면 이름이 뜬다.
    await tester.tapAt(tester.getCenter(find.byKey(const Key('rd_gap'))));
    await tester.pump();
    expect(find.text('간격'), findsOneWidget);
    expect(find.text('담기'), findsOneWidget);
    expect(find.text('뒤로'), findsOneWidget);
    // 이름이 없던 팝업 버튼들과 새 북마크 버튼도 이름이 붙는다.
    expect(find.text('페이지'), findsOneWidget);
    expect(find.text('프리셋'), findsOneWidget);
    expect(find.text('설정 저장'), findsOneWidget);
    expect(find.text('북마크'), findsOneWidget);

    // 잠시 뒤에는 다시 사라진다.
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('간격'), findsNothing);
  });

  testWidgets('스크롤 방식은 웹툰처럼 이어지는 목록으로 그린다',
      (WidgetTester tester) async {
    await writeImages(tester);
    // 세로 + 스크롤(웹툰) 설정으로 시작한다.
    await ReadingSettingsStore.instance.saveGlobal(const ReadingSettings(
      axis: ReadingAxis.vertical,
      flow: ReadingFlow.scroll,
    ));
    final ReadingModeScreenState state = await pumpScreen(tester, <ReadingItem>[
      ReadingItem.image('a', img1),
      ReadingItem.image('b', img2),
    ]);
    expect(state.settings.axis, ReadingAxis.vertical);
    expect(state.settings.flow, ReadingFlow.scroll);

    // 페이지 넘김이 아니라 이어지는 목록이고, 다음 화면을 미리 만든다.
    expect(find.byKey(const Key('rd_pager')), findsNothing);
    final ListView list = tester.widget<ListView>(
      find.byKey(const Key('rd_scroller')),
    );
    expect(list.scrollDirection, Axis.vertical);
    expect(list.scrollCacheExtent, isNotNull);
    expect(list.scrollCacheExtent!.value, greaterThan(0));
    // 원본 비율로 높이를 예약해 스크롤이 흔들리지 않는다.
    final Size vp = tester.view.physicalSize / tester.view.devicePixelRatio;
    final Size item = readingContentSize(
      state.settings,
      vp,
      1.0, // writeImages가 만드는 정사각 이미지
    );
    expect(item.width, item.height); // 정사각 이미지는 정사각으로
    expect(item.width, math.min(vp.width, vp.height)); // 담기 = 화면 안에 전부
  });

  /// 스크롤할 거리가 있도록 같은 사진 5장을 준비한다.
  Future<ReadingModeScreenState> pumpMany(
    WidgetTester tester, {
    required ReadingAxis axis,
    required ReadingFlow flow,
  }) async {
    await writeImages(tester);
    await ReadingSettingsStore.instance.saveGlobal(ReadingSettings(
      axis: axis,
      flow: flow,
    ));
    return pumpScreen(tester, <ReadingItem>[
      for (int i = 0; i < 5; i++) ReadingItem.image('a$i', img1),
    ]);
  }

  testWidgets('좌우 스크롤에서 바는 화면 탭으로만 여닫힌다',
      (WidgetTester tester) async {
    final ReadingModeScreenState state = await pumpMany(
      tester,
      axis: ReadingAxis.horizontal,
      flow: ReadingFlow.scroll,
    );
    expect(state.showChrome, isFalse);
    await openToolbar(tester);
    expect(state.showChrome, isTrue);

    // 좌우로 밀거나 되돌려도 바는 그대로 열려 있다.
    for (final Offset delta in <Offset>[
      const Offset(-300, 0),
      const Offset(300, 0),
      const Offset(0, -300),
      const Offset(0, 300),
    ]) {
      await tester.drag(find.byKey(const Key('rd_scroller')), delta);
      await tester.pump();
      expect(state.showChrome, isTrue, reason: '스크롤로는 바가 닫히지 않는다');
    }

    await openToolbar(tester);
    expect(state.showChrome, isFalse);
  });

  testWidgets('좌우 넘김(페이지)에서도 바는 화면 탭으로만 여닫힌다',
      (WidgetTester tester) async {
    final ReadingModeScreenState state = await pumpMany(
      tester,
      axis: ReadingAxis.horizontal,
      flow: ReadingFlow.paged,
    );
    await openToolbar(tester);
    expect(state.showChrome, isTrue);

    await tester.drag(find.byKey(const Key('rd_pager')), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(state.showChrome, isTrue, reason: '페이지를 넘겨도 바는 그대로');

    await tester.drag(find.byKey(const Key('rd_pager')), const Offset(0, 80));
    await tester.pump();
    expect(state.showChrome, isTrue, reason: '쓸어내려도 바는 그대로');

    await openToolbar(tester);
    expect(state.showChrome, isFalse);
  });

  testWidgets('상하 스크롤에서도 바는 화면 탭으로만 여닫힌다',
      (WidgetTester tester) async {
    final ReadingModeScreenState state = await pumpMany(
      tester,
      axis: ReadingAxis.vertical,
      flow: ReadingFlow.scroll,
    );
    await openToolbar(tester);
    expect(state.showChrome, isTrue);

    await tester.drag(
      find.byKey(const Key('rd_scroller')),
      const Offset(0, -300),
    );
    await tester.pump();
    expect(state.showChrome, isTrue, reason: '내려가도 바는 그대로');

    await tester.drag(
      find.byKey(const Key('rd_scroller')),
      const Offset(0, 300),
    );
    await tester.pump();
    expect(state.showChrome, isTrue, reason: '되돌려도 바는 그대로');

    await openToolbar(tester);
    expect(state.showChrome, isFalse);
  });

  // -------------------------------------------------------- 히스토리 기록

  /// 4장짜리 cbz를 만들어 경로를 돌려준다.
  Future<String> writeBook(WidgetTester tester, {int pages = 4}) async {
    final Archive archive = Archive();
    for (int i = 1; i <= pages; i++) {
      archive.addFile(
        ArchiveFile.bytes('p$i.png', Uint8List.fromList(<int>[1, 2, 3, 4])),
      );
    }
    final String path = '${dir.path}${Platform.pathSeparator}test.cbz';
    File(path).writeAsBytesSync(ZipEncoder().encode(archive));
    return path;
  }

  testWidgets('폴더 세션(여러 이미지)을 열면 기록이 남는다',
      (WidgetTester tester) async {
    await writeImages(tester);
    await pumpScreen(
      tester,
      <ReadingItem>[
        ReadingItem.image('a', img1),
        ReadingItem.image('b', img2),
      ],
      title: '내 폴더',
    );
    await tester.pump();

    final HistoryEntry e = HistoryStore.instance.entries.single;
    expect(e.kind, HistoryKind.folder);
    expect(e.name, '내 폴더');
    expect(e.pageCount, 2);
    expect(e.lastPage, 1);
    expect(e.id, startsWith('folder:'));
  });

  testWidgets('그 외 파일 기록이 꺼져 있으면 단일 파일은 기록하지 않는다',
      (WidgetTester tester) async {
    await writeImages(tester);
    await pumpScreen(tester, <ReadingItem>[ReadingItem.image('a', img1)]);
    await tester.pump();
    expect(HistoryStore.instance.entries, isEmpty);
  });

  testWidgets('그 외 파일 기록을 켜면 단일 파일도 기록한다',
      (WidgetTester tester) async {
    SettingsStore.instance.setRecordOtherFiles(true);
    await writeImages(tester);
    await pumpScreen(tester, <ReadingItem>[ReadingItem.image('a', img1)]);
    await tester.pump();

    final HistoryEntry e = HistoryStore.instance.entries.single;
    expect(e.kind, HistoryKind.image);
    expect(e.id, img1);
    expect(e.name, 'a');
  });

  testWidgets('북마크 버튼으로 지금 페이지를 즐겨찾기에 담고 뺀다',
      (WidgetTester tester) async {
    final String cbz = await writeBook(tester);
    await pumpScreen(tester, <ReadingItem>[ReadingItem.book('test.cbz', cbz)]);
    await settleAsync(tester);
    await openToolbar(tester);

    Finder markIcon(IconData icon) => find.descendant(
      of: find.byKey(const Key('rd_bookmark')),
      matching: find.byIcon(icon),
    );
    // 북마크가 없으면 빈 아이콘.
    expect(markIcon(Icons.bookmark_border), findsOneWidget);

    await tester.tap(find.byKey(const Key('rd_bookmark')));
    await tester.pump();
    expect(FavoritesStore.instance.hasBookmark(cbz, 0), isTrue);
    expect(markIcon(Icons.bookmark), findsOneWidget);

    // 한 번 더 누르면 해제된다.
    await tester.tap(find.byKey(const Key('rd_bookmark')));
    await tester.pump();
    expect(FavoritesStore.instance.hasBookmark(cbz, 0), isFalse);
    expect(markIcon(Icons.bookmark_border), findsOneWidget);
    // 안내 메시지가 사라질 때까지(대기 타이머 정리).
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('사진을 넘기면 북마크 버튼이 그 사진 상태로 갱신되고, 사진마다 따로 담긴다',
      (WidgetTester tester) async {
    await writeImages(tester);
    final ReadingModeScreenState state = await pumpScreen(tester, <ReadingItem>[
      ReadingItem.image('a', img1),
      ReadingItem.image('b', img2),
    ]);
    await openToolbar(tester);

    Finder markIcon(IconData icon) => find.descendant(
      of: find.byKey(const Key('rd_bookmark')),
      matching: find.byIcon(icon),
    );
    expect(markIcon(Icons.bookmark_border), findsOneWidget);

    await tester.tap(find.byKey(const Key('rd_bookmark')));
    await tester.pump();
    expect(markIcon(Icons.bookmark), findsOneWidget);

    // 다음 사진으로 넘기면 버튼이 '아직 안 담김'으로 갱신된다.
    await tester.drag(find.byKey(const Key('rd_pager')), const Offset(-1200, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(state.imageIndex, 1, reason: '다음 사진으로 넘어가야 한다');
    expect(markIcon(Icons.bookmark_border), findsOneWidget);

    // 넘긴 사진도 담을 수 있다(앞 사진 북마크는 그대로 남는다).
    await tester.tap(find.byKey(const Key('rd_bookmark')));
    await tester.pump();
    expect(
      FavoritesStore.instance.entries
          .where((FavoriteEntry e) => e.path == dir.path)
          .length,
      2,
      reason: '사진마다 따로 담긴다',
    );
    await tester.pump(const Duration(seconds: 7));
  });

  testWidgets('두 손가락이 닿으면 넘김이 잠겨 확대가 먼저 잡힌다', (WidgetTester tester) async {
    await writeImages(tester);
    await pumpScreen(tester, <ReadingItem>[
      ReadingItem.image('a', img1),
      ReadingItem.image('b', img2),
    ]);
    PageView pager() =>
        tester.widget<PageView>(find.byKey(const Key('rd_pager')));
    expect(pager().physics, isNull);

    // 두 손가락이 닿는 순간 넘김/스크롤이 잠긴다(핀치가 먼저 인식된다).
    final TestGesture g1 = await tester.startGesture(const Offset(400, 600));
    final TestGesture g2 = await tester.startGesture(const Offset(500, 700));
    await tester.pump();
    expect(pager().physics, isA<NeverScrollableScrollPhysics>());

    await g1.up();
    await g2.up();
    await tester.pump();
    expect(pager().physics, isNull, reason: '손을 떼면 다시 넘길 수 있다');
  });

  testWidgets('확대 중에는 경계에 닿기 전까지 페이지가 넘어가지 않는다', (WidgetTester tester) async {
    await writeImages(tester);
    final ReadingModeScreenState state = await pumpScreen(tester, <ReadingItem>[
      ReadingItem.image('a', img1),
      ReadingItem.image('b', img2),
    ]);
    await settleAsync(tester);

    // 두 번 탭으로 확대한다.
    await tester.tapAt(const Offset(400, 600));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(const Offset(400, 600));
    await tester.pump();

    // 조금 끌면 이동만 하고 페이지는 그대로다.
    await tester.dragFrom(const Offset(400, 600), const Offset(-60, 0));
    await tester.pumpAndSettle();
    expect(state.imageIndex, 0, reason: '경계에 닿기 전에는 넘기지 않는다');

    // 경계까지 밀고 계속 밀면 다음 페이지로 넘어간다(실제 손가락처럼 여러 번).
    final TestGesture g = await tester.startGesture(const Offset(400, 600));
    for (int i = 0; i < 14; i++) {
      await g.moveBy(const Offset(-150, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pumpAndSettle();
    expect(state.imageIndex, 1, reason: '경계에 닿은 뒤 더 밀면 넘어간다');
  });

  testWidgets('북마크를 담으면 잠깐 그룹으로 옮기기 버튼이 뜨고, 그룹을 고르면 옮겨진다',
      (WidgetTester tester) async {
    final String cbz = await writeBook(tester);
    await pumpScreen(tester, <ReadingItem>[ReadingItem.book('test.cbz', cbz)]);
    await settleAsync(tester);
    await openToolbar(tester);

    // 담기 전에는 그룹 버튼이 없다.
    expect(find.byKey(const Key('rd_bookmark_group')), findsNothing);
    await tester.tap(find.byKey(const Key('rd_bookmark')));
    await tester.pump();
    expect(find.byKey(const Key('rd_bookmark_group')), findsOneWidget);

    FavoritesStore.instance.addGroup('여행');
    final FavoriteGroup g = FavoritesStore.instance.groups.last;
    await tester.tap(find.byKey(const Key('rd_bookmark_group')));
    await settleAsync(tester);
    await tester.tap(find.text('여행'));
    await settleAsync(tester);

    final FavoriteEntry e = FavoritesStore.instance.entries.firstWhere(
      (FavoriteEntry x) => x.path == cbz,
    );
    expect(e.groupId, g.id);
    // 옮기고 나면 임시 버튼은 사라진다.
    expect(find.byKey(const Key('rd_bookmark_group')), findsNothing);
    await tester.pump(const Duration(seconds: 7));
  });

  testWidgets('사진을 읽다 북마크하면 담긴 폴더와 순번으로 담긴다',
      (WidgetTester tester) async {
    await writeImages(tester);
    await pumpScreen(tester, <ReadingItem>[
      ReadingItem.image('a', img1),
      ReadingItem.image('b', img2),
    ]);
    await openToolbar(tester);

    await tester.tap(find.byKey(const Key('rd_bookmark')));
    await tester.pump();

    // 사진 한 장이 아니라 '그 폴더의 0번째'로 담긴다(즐겨찾기에서 폴더 미리보기로 열림).
    expect(FavoritesStore.instance.hasBookmark(dir.path, 0), isTrue);
    final FavoriteEntry e = FavoritesStore.instance
        .bookmarksOf(dir.path)
        .single;
    expect(e.kind, FavoriteKind.bookmark);
    expect(e.name, 'a');
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('책을 열면 pageCount/lastPage가 기록된다', (WidgetTester tester) async {
    final String cbz = await writeBook(tester);
    await pumpScreen(tester, <ReadingItem>[ReadingItem.book('test.cbz', cbz)]);
    await settleAsync(tester);

    final HistoryEntry e = HistoryStore.instance.entries.single;
    expect(e.kind, HistoryKind.book);
    expect(e.id, cbz);
    expect(e.pageCount, 4);
    expect(e.lastPage, 1);
  });

  testWidgets('startPage로 책을 열면 그 페이지부터 시작한다',
      (WidgetTester tester) async {
    await ReadingSettingsStore.instance.saveGlobal(
      const ReadingSettings(pages: ReadingPages.one),
    );
    final String cbz = await writeBook(tester);
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: ReadingModeScreen(
          items: <ReadingItem>[ReadingItem.book('test.cbz', cbz)],
          title: 'test.cbz',
          startPage: 2,
        ),
      ),
    );
    await settleAsync(tester);

    final ReadingModeScreenState state =
        tester.state<ReadingModeScreenState>(find.byType(ReadingModeScreen));
    expect(state.bookPage, 2);
  });

  // ------------------------------------------------- 모드 전환 위치 유지

  testWidgets('스크롤 모드에서 페이지 넘김으로 바꿔도 보던 페이지에 남는다',
      (WidgetTester tester) async {
    await ReadingSettingsStore.instance.saveGlobal(
      const ReadingSettings(pages: ReadingPages.off),
    );
    final String cbz = await writeBook(tester, pages: 12);
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: ReadingModeScreen(
          items: <ReadingItem>[ReadingItem.book('test.cbz', cbz)],
          title: 'test.cbz',
          startPage: 5,
        ),
      ),
    );
    await settleAsync(tester);
    final ReadingModeScreenState state =
        tester.state<ReadingModeScreenState>(find.byType(ReadingModeScreen));
    expect(state.bookPage, 5);

    // 상단 바를 띄우고 페이지 메뉴에서 1페이지(넘김)로 바꾼다.
    await tester.tapAt(const Offset(500, 800));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('rd_pages')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1페이지'));
    await tester.pumpAndSettle();

    expect(state.bookPage, 5); // 보던 페이지가 유지된다
    final PageView pager =
        tester.widget<PageView>(find.byKey(const Key('rd_book_pager')));
    expect(pager.controller!.page!.round(), 5);
  });

  testWidgets('넘김 모드에서 더블탭하면 확대되고 다시 더블탭하면 원래대로',
      (WidgetTester tester) async {
    await ReadingSettingsStore.instance.saveGlobal(
      const ReadingSettings(
        pages: ReadingPages.one,
        flow: ReadingFlow.paged,
      ),
    );
    await writeImages(tester);
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpScreen(
      tester,
      <ReadingItem>[
        ReadingItem.image('a', img1),
        ReadingItem.image('b', img2),
      ],
      title: '내 폴더',
    );
    await settleAsync(tester);

    final ReadingModeScreenState state =
        tester.state<ReadingModeScreenState>(find.byType(ReadingModeScreen));
    final bool chromeBefore = state.showChrome;

    double scale() => tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer).first)
        .transformationController!
        .value
        .getMaxScaleOnAxis();

    expect(scale(), closeTo(1, 0.01));
    const Offset center = Offset(500, 800);
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(center);
    await tester.pumpAndSettle();
    expect(scale(), greaterThan(1.5));
    // 더블탭은 확대만 하고 상단 바 상태는 건드리지 않는다.
    expect(state.showChrome, chromeBefore);

    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(center);
    await tester.pumpAndSettle();
    expect(scale(), closeTo(1, 0.01));
  });

  testWidgets('스크롤이 움직이는 중에는 더블탭 확대가 안 된다',
      (WidgetTester tester) async {
    await ReadingSettingsStore.instance.saveGlobal(
      const ReadingSettings(
        pages: ReadingPages.off,
        flow: ReadingFlow.scroll,
        axis: ReadingAxis.vertical,
      ),
    );
    await writeImages(tester);
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpScreen(
      tester,
      <ReadingItem>[
        for (int i = 0; i < 6; i++)
          ReadingItem.image('p$i', i.isEven ? img1 : img2),
      ],
      title: '내 폴더',
    );
    await settleAsync(tester);

    double scale() => tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer).first)
        .transformationController!
        .value
        .getMaxScaleOnAxis();

    // 위로 튕겨 스크롤을 만든 뒤(관성 진행 중) 두 번 탭한다.
    await tester.fling(
      find.byKey(const Key('rd_scroller')),
      const Offset(0, -300),
      1200,
    );
    await tester.pump(const Duration(milliseconds: 60));
    const Offset center = Offset(500, 800);
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 80));
    expect(scale(), closeTo(1, 0.01));

    // 스크롤이 멈추고 잠깐(쿨다운) 지나면 다시 확대된다.
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(center);
    await tester.pumpAndSettle();
    expect(scale(), greaterThan(1.5));
  });

  testWidgets('두 손가락으로 벌리면 화면 전체가 확대된다', (WidgetTester tester) async {
    await ReadingSettingsStore.instance.saveGlobal(
      const ReadingSettings(
        pages: ReadingPages.one,
        flow: ReadingFlow.paged,
      ),
    );
    await writeImages(tester);
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpScreen(
      tester,
      <ReadingItem>[
        ReadingItem.image('a', img1),
        ReadingItem.image('b', img2),
      ],
      title: '내 폴더',
    );
    await settleAsync(tester);

    double scale() => tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer).first)
        .transformationController!
        .value
        .getMaxScaleOnAxis();

    expect(scale(), closeTo(1, 0.01));

    // 두 손가락을 서로 반대로 벌린다(핀치 확대).
    const Offset c = Offset(500, 800);
    final TestGesture g1 = await tester.startGesture(c + const Offset(-40, 0));
    final TestGesture g2 = await tester.startGesture(c + const Offset(40, 0));
    await tester.pump();
    for (int i = 0; i < 6; i++) {
      await g1.moveBy(const Offset(-24, 0));
      await g2.moveBy(const Offset(24, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g1.up();
    await g2.up();
    await tester.pumpAndSettle();

    expect(scale(), greaterThan(1.2));
  });
}
