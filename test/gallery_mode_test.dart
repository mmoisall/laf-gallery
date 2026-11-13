import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/apk_icon.dart';
import 'package:laf_gallery/data/external_open.dart';
import 'package:laf_gallery/data/favorites_store.dart';
import 'package:laf_gallery/data/folder_prefs_store.dart';
import 'package:laf_gallery/data/local_sort.dart';
import 'package:laf_gallery/data/history_store.dart';
import 'package:laf_gallery/data/native_channel.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/book_gallery_screen.dart';
import 'package:laf_gallery/screens/book_preview_screen.dart';
import 'package:laf_gallery/screens/gallery_mode_screen.dart';
import 'package:laf_gallery/widgets/gallery_scrubber.dart';
import 'package:laf_gallery/widgets.dart' show ScrollChromeController;
import 'package:laf_gallery/widgets/entry_view.dart';
import 'package:laf_gallery/widgets/shell_insets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 1x1 투명 PNG.
final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg==',
);

String get _sep => Platform.pathSeparator;

/// 위젯을 띄우고 실제 파일 IO가 끝날 때까지 실제 이벤트 루프를 돌린다.
///
/// `DirectFsSource.list`는 실제 비동기 IO라 `flutter_test`의 가짜 시계 안에서는
/// 완료되지 않으므로, 시작과 진행을 [WidgetTester.runAsync] 안에서 수행한다.
Future<void> _boot(WidgetTester tester, Widget child) async {
  await tester.runAsync(() async {
    await tester.pumpWidget(MaterialApp(home: child));
    await Future<void>.delayed(const Duration(milliseconds: 150));
  });
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 20));
}

Future<void> _act(WidgetTester tester, Future<void> Function() action) async {
  await tester.runAsync(() async {
    await action();
    await tester.pump();
    await Future<void>.delayed(const Duration(milliseconds: 150));
  });
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 20));
}

GalleryModeScreen _screen({
  required String startPath,
  void Function(BuildContext, List<GalleryEntry>, int)? onOpenItem,
  Future<void> Function(BuildContext, GalleryEntry)? onOpenOther,
  bool mediaOnly = false,
  String? highlightPath,
}) => GalleryModeScreen(
  chrome: ScrollChromeController(),
  startPath: startPath,
  onOpenItem: onOpenItem,
  onOpenOther: onOpenOther,
  mediaOnly: mediaOnly,
  highlightPath: highlightPath,
);

/// 타일을 꾹 눌러 선택모드로 들어간다(플러터 기본 꾹 누르기 = 0.5초).
///
/// 실제 파일 IO가 필요 없는 경로라 [WidgetTester.runAsync] 없이 돌린다.
Future<void> _longPressTile(WidgetTester tester, String label) async {
  final TestGesture g = await tester.startGesture(
    tester.getCenter(find.text(label)),
  );
  await tester.pump(const Duration(milliseconds: 600));
  await g.up();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 20));
}

/// 파일 이름을 바꾸는 대화상자를 채우고 확인을 누른다.
Future<void> _typeName(WidgetTester tester, String name) async {
  await _act(tester, () => tester.enterText(find.byType(TextField), name));
  await _act(tester, () => tester.tap(find.widgetWithText(FilledButton, '확인')));
}

/// 선택 앱바의 'N개 선택'에서 개수만 뽑는다(선택모드가 아니면 0).
int _selectionCount(WidgetTester tester) {
  final Finder f = find.textContaining('개 선택');
  if (f.evaluate().isEmpty) return 0;
  return int.parse(
    tester.widget<Text>(f).data!.replaceAll(RegExp(r'[^0-9]'), ''),
  );
}

void main() {
  late Directory root;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'fsMode': 'direct',
    });
    await SettingsStore.init();
    SettingsStore.instance.setFsSource('direct');
    // 선택모드의 즐겨찾기, 책 미리보기가 쓰는 저장소를 준비한다.
    await FavoritesStore.init();
    await HistoryStore.init();
    await FolderPrefsStore.init();

    root = Directory.systemTemp.createTempSync('laf_gmode');
    Directory('${root.path}${_sep}sub').createSync();
    File('${root.path}${_sep}sub${_sep}inner.txt').writeAsStringSync('hello');
    File('${root.path}${_sep}a.png').writeAsBytesSync(_png);
    File('${root.path}${_sep}book.zip')
        .writeAsBytesSync(utf8.encode('PK\u0003\u0004fake archive'));
    File('${root.path}${_sep}note.txt').writeAsStringSync('note body');
    File('${root.path}${_sep}blob.bin').writeAsBytesSync(<int>[1, 2, 3, 4]);
  });

  tearDown(() {
    // Windows에서는 이미지 디코딩이 파일 핸들을 잠시 붙들고 있을 수 있다.
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } on FileSystemException {
      // 임시 폴더는 OS가 정리한다.
    }
  });

  testWidgets('renders a tile for every file kind', (
    WidgetTester tester,
  ) async {
    await _boot(tester, _screen(startPath: root.path));

    expect(find.text('sub'), findsOneWidget);
    expect(find.text('a.png'), findsOneWidget);
    expect(find.text('book.zip'), findsOneWidget);
    expect(find.text('note.txt'), findsOneWidget);
    expect(find.text('blob.bin'), findsOneWidget);

    // book 형식 라벨, other 확장자, text 형식 라벨.
    expect(find.text('ZIP'), findsOneWidget);
    expect(find.text('BIN'), findsOneWidget);
    expect(find.text('TXT'), findsWidgets);
  });

  testWidgets('미디어 전용 탐색기에서는 미디어 없는 폴더를 감춘다', (WidgetTester tester) async {
    // 사진이 든 폴더와, 글자만 든 폴더를 하나씩 만든다.
    final Directory pics = Directory('${root.path}${_sep}pics')
      ..createSync(recursive: true);
    File('${pics.path}${_sep}pic.png').writeAsBytesSync(_png);

    await _boot(tester, _screen(startPath: root.path, mediaOnly: true));
    // 폴더 확인은 백그라운드라 잠깐 기다린다.
    await _act(tester, () async {});
    await _act(tester, () async {});

    expect(find.text('a.png'), findsOneWidget, reason: '미디어는 그대로 보인다');
    expect(find.text('sub'), findsNothing, reason: '글자만 있는 폴더는 미디어 탐색기에서 감춘다');
    // 사진이 든 폴더(pics)는 남는다(안으로 들어갈 수 있어야 한다).
    expect(find.text('book.zip'), findsNothing);
  });
  testWidgets('선택모드에 이동/복사/공유 버튼이 있고, 대상 폴더 고르기가 뜬다', (
    WidgetTester tester,
  ) async {
    await _boot(tester, _screen(startPath: root.path));
    await _longPressTile(tester, 'note.txt');
    expect(_selectionCount(tester), 1);

    // 선택 앱바에 세 버튼이 있다.
    expect(find.byTooltip('이동'), findsOneWidget);
    expect(find.byTooltip('복사'), findsOneWidget);
    expect(find.byTooltip('공유'), findsOneWidget);

    // 복사: 대상 폴더 고르기 대화상자가 열리고, 그 안에서 하위 폴더로 들어갈 수 있다.
    await _act(tester, () => tester.tap(find.byTooltip('복사')));
    expect(find.text('복사할 폴더 선택'), findsOneWidget);
    await _act(
      tester,
      () => tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('sub'),
        ),
      ),
    );
    expect(find.text('여기에 두기'), findsOneWidget);
    expect(find.byKey(const Key('picker_up')), findsOneWidget);
  });
  testWidgets('taps into a folder and back up again', (
    WidgetTester tester,
  ) async {
    await _boot(tester, _screen(startPath: root.path));

    await _act(tester, () => tester.tap(find.text('sub')));

    expect(find.text('inner.txt'), findsOneWidget);
    expect(find.text('a.png'), findsNothing);
    // 빵부스러기에 폴더명이 생긴다(앱바 제목 + 경로 바).
    expect(find.text('sub'), findsWidgets);

    await _act(tester, () => tester.tap(find.byTooltip('상위 폴더')));

    expect(find.text('a.png'), findsOneWidget);
    expect(find.text('inner.txt'), findsNothing);
  });

  testWidgets('other file delegates to onOpenOther', (
    WidgetTester tester,
  ) async {
    GalleryEntry? opened;
    await _boot(
      tester,
      _screen(
        startPath: root.path,
        onOpenOther: (BuildContext ctx, GalleryEntry e) async {
          opened = e;
        },
      ),
    );

    await _act(tester, () => tester.tap(find.text('blob.bin')));

    expect(opened, isNotNull);
    expect(opened!.name, 'blob.bin');
    expect(opened!.kind.name, 'other');
  });

  testWidgets('책 파일을 누르면 갤러리모드가 열린다', (WidgetTester tester) async {
    await _boot(tester, _screen(startPath: root.path));

    await _act(tester, () => tester.tap(find.text('book.zip')));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(BookGalleryScreen), findsOneWidget);
    expect(find.byType(BookPreviewScreen), findsNothing);
  });

  testWidgets('꾹 누르면 선택모드에 들어가고 탭이 고르기로 바뀐다', (WidgetTester tester) async {
    await _boot(tester, _screen(startPath: root.path));

    await _longPressTile(tester, 'a.png');
    expect(find.text('1개 선택'), findsOneWidget);
    expect(find.byTooltip('즐겨찾기'), findsOneWidget);
    expect(find.byTooltip('이름 변경'), findsOneWidget);
    expect(find.byTooltip('삭제'), findsOneWidget);
    // 선택 중에는 하단 툴바를 감춘다(앱바가 그 일을 맡는다).
    expect(find.byTooltip('검색'), findsNothing);

    // 선택모드에서는 탭이 '열기'가 아니라 '고르기'다.
    await _act(tester, () => tester.tap(find.text('note.txt')));
    expect(find.text('2개 선택'), findsOneWidget);

    // 같은 항목을 다시 누르면 풀린다.
    await _act(tester, () => tester.tap(find.text('note.txt')));
    expect(find.text('1개 선택'), findsOneWidget);

    // 완료(닫기)를 누르면 선택모드가 끝나고 툴바가 돌아온다.
    await _act(tester, () => tester.tap(find.byTooltip('선택 해제')));
    expect(find.textContaining('개 선택'), findsNothing);
    expect(find.byTooltip('검색'), findsOneWidget);
  });

  testWidgets('전체 선택 후 전체 해제하면 선택모드가 끝난다', (WidgetTester tester) async {
    await _boot(tester, _screen(startPath: root.path));
    await _longPressTile(tester, 'a.png');

    await _act(tester, () => tester.tap(find.byTooltip('전체 선택')));
    expect(find.text('5개 선택'), findsOneWidget);

    await _act(tester, () => tester.tap(find.byTooltip('전체 해제')));
    expect(find.textContaining('개 선택'), findsNothing);
    expect(find.byTooltip('검색'), findsOneWidget);
  });

  testWidgets('빈 곳을 탭하면 선택모드가 끝난다', (WidgetTester tester) async {
    await _boot(tester, _screen(startPath: root.path));
    await _longPressTile(tester, 'a.png');
    expect(find.text('1개 선택'), findsOneWidget);

    // 타일이 없는 아래쪽 빈 자리를 누른다.
    final Rect grid = tester.getRect(find.byType(EntryView));
    await _act(
      tester,
      () => tester.tapAt(Offset(grid.center.dx, grid.bottom - 20)),
    );

    expect(find.textContaining('개 선택'), findsNothing);
  });

  testWidgets('선택한 항목을 홈 화면 바로가기로 추가한다', (WidgetTester tester) async {
    final List<MethodCall> calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ExternalOpen.channel, (
          MethodCall call,
        ) async {
          calls.add(call);
          if (call.method == 'canPinShortcut') return true;
          if (call.method == 'pinShortcut') return true;
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(ExternalOpen.channel, null);
    });

    await _boot(tester, _screen(startPath: root.path));
    await _longPressTile(tester, 'a.png');
    await _act(tester, () => tester.tap(find.byTooltip('홈 화면에 바로가기')));
    await _act(
      tester,
      () => tester.tap(find.byKey(const Key('shortcut_mode_read'))),
    );
    await tester.pump(const Duration(milliseconds: 300));

    final MethodCall pin = calls.firstWhere(
      (MethodCall c) => c.method == 'pinShortcut',
    );
    final Map<Object?, Object?> args = pin.arguments as Map<Object?, Object?>;
    expect(args['filePath'], '${root.path}${_sep}a.png');
    expect(args['target'], 'laf');
    expect(args['mode'], 'read');
  });

  testWidgets('선택한 항목을 즐겨찾기에 넣고 다시 빼낸다', (WidgetTester tester) async {
    final String path = '${root.path}${_sep}a.png';
    await _boot(tester, _screen(startPath: root.path));

    await _longPressTile(tester, 'a.png');
    await _act(tester, () => tester.tap(find.byTooltip('즐겨찾기')));
    expect(FavoritesStore.instance.hasShortcut(path), isTrue);

    await _longPressTile(tester, 'a.png');
    await _act(tester, () => tester.tap(find.byTooltip('즐겨찾기')));
    expect(FavoritesStore.instance.hasShortcut(path), isFalse);
  });

  testWidgets('선택한 파일을 삭제한다', (WidgetTester tester) async {
    // 썸네일을 읽지 않는 파일이라야 한다(Windows는 읽는 중인 파일 삭제를 막는다).
    final File target = File('${root.path}${_sep}blob.bin');
    await _boot(tester, _screen(startPath: root.path));

    await _longPressTile(tester, 'blob.bin');
    await _act(tester, () => tester.tap(find.byTooltip('삭제')));
    // 확인 대화상자에서 삭제를 누른다.
    await _act(
      tester,
      () => tester.tap(find.widgetWithText(FilledButton, '삭제')),
    );

    expect(target.existsSync(), isFalse);
    expect(find.text('blob.bin'), findsNothing);
  });

  testWidgets('선택한 폴더 이름을 바꾼다', (WidgetTester tester) async {
    await _boot(tester, _screen(startPath: root.path));

    await _longPressTile(tester, 'sub');
    await _act(tester, () => tester.tap(find.byTooltip('이름 변경')));
    await _typeName(tester, 'sub2');
    // 대화상자가 닫히는 애니메이션까지 끝낸다.
    await tester.pumpAndSettle();

    expect(Directory('${root.path}${_sep}sub2').existsSync(), isTrue);
    expect(Directory('${root.path}${_sep}sub').existsSync(), isFalse);
    expect(find.text('sub2'), findsOneWidget);
    expect(find.text('sub'), findsNothing);
  });

  testWidgets('폴더를 연속으로 눌러도 브레드크럼에 한 번만 쌓인다', (WidgetTester tester) async {
    await _boot(tester, _screen(startPath: root.path));

    // 로딩이 끝나기 전에 같은 타일을 여러 번 누른다(느린 로딩에서 생기는 연타).
    await tester.tap(find.text('sub'));
    await tester.tap(find.text('sub'), warnIfMissed: false);
    await tester.tap(find.text('sub'), warnIfMissed: false);
    await _act(tester, () => Future<void>.value());

    expect(
      find.descendant(
        of: find.byKey(const Key('gm_breadcrumb')),
        matching: find.text('sub'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('하단바 새 폴더 버튼으로 폴더를 만든다', (WidgetTester tester) async {
    await _boot(tester, _screen(startPath: root.path));

    await _act(tester, () => tester.tap(find.byTooltip('이 폴더에 새 폴더 만들기')));
    await _typeName(tester, 'made_here');
    // 대화상자가 닫히는 애니메이션까지 끝낸다.
    await tester.pumpAndSettle();

    expect(Directory('${root.path}${_sep}made_here').existsSync(), isTrue);
    // 목록 새로고침(실제 IO)까지 기다린 뒤 화면에도 나타난다.
    for (int i = 0; i < 10 && find.text('made_here').evaluate().isEmpty; i++) {
      await _act(tester, () => Future<void>.value());
    }
    expect(find.text('made_here'), findsOneWidget);
  });

  testWidgets('1.7초 넘게 누른 채 드래그하면 지나간 항목이 차례로 선택된다', (
    WidgetTester tester,
  ) async {
    await _boot(tester, _screen(startPath: root.path));

    final TestGesture g = await tester.startGesture(
      tester.getCenter(find.text('a.png')),
    );
    // 기본 꾹 누르기(0.5초)만으로 선택모드에 들어간다.
    await tester.pump(const Duration(milliseconds: 600));
    expect(_selectionCount(tester), 1);

    // 손을 떼지 않고 1.7초를 넘기면 연속선택이 켜진다.
    await tester.pump(const Duration(milliseconds: 1200));

    final int before = _selectionCount(tester);
    await g.moveTo(tester.getCenter(find.text('note.txt')));
    await tester.pump();
    final int middle = _selectionCount(tester);
    expect(middle, greaterThan(before));

    await g.moveTo(tester.getCenter(find.text('sub')));
    await tester.pump();
    expect(_selectionCount(tester), greaterThan(middle));

    await g.up();
    await tester.pump();
    // 손을 떼도 고른 것은 그대로 남는다.
    expect(_selectionCount(tester), greaterThan(before));

    // 지나간 타일이 실제로 선택됐는지 즐겨찾기로 확인한다.
    await _act(tester, () => tester.tap(find.byTooltip('즐겨찾기')));
    expect(
      FavoritesStore.instance.hasShortcut('${root.path}${_sep}note.txt'),
      isTrue,
    );
    expect(
      FavoritesStore.instance.hasShortcut('${root.path}${_sep}sub'),
      isTrue,
    );
  });

  testWidgets('미디어만 보기에서는 사진과 폴더만 남는다', (WidgetTester tester) async {
    await _boot(tester, _screen(startPath: root.path, mediaOnly: true));

    expect(find.text('a.png'), findsOneWidget);
    // 폴더는 그 안에 미디어가 있을 때만 남긴다(sub에는 글자만 있다).
    expect(find.text('sub'), findsNothing);
    // 책·텍스트·기타 파일은 숨긴다.
    expect(find.text('book.zip'), findsNothing);
    expect(find.text('note.txt'), findsNothing);
    expect(find.text('blob.bin'), findsNothing);
  });

  testWidgets('highlightPath로 연 항목이 화면에 보인다', (WidgetTester tester) async {
    await _boot(
      tester,
      _screen(startPath: root.path, highlightPath: '${root.path}${_sep}a.png'),
    );

    expect(find.text('a.png'), findsOneWidget);
    expect(find.textContaining('개 선택'), findsNothing); // 선택 표시는 없다
  });

  testWidgets('레일 위 탭은 목록을 움직이지 않고 아래 항목으로 전달된다', (WidgetTester tester) async {
    final Directory many = Directory('${root.path}${_sep}many2')..createSync();
    for (int i = 0; i < 60; i++) {
      File('${many.path}${_sep}f${i.toString().padLeft(3, '0')}.png')
          .writeAsBytesSync(_png);
    }
    SettingsStore.instance.setScrubberHandleSeconds(2);
    bool opened = false;
    await _boot(
      tester,
      _screen(
        startPath: many.path,
        onOpenItem: (BuildContext _, List<GalleryEntry> _, int _) {
          opened = true;
        },
      ),
    );
    final ScrollPosition position = tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(EntryView),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;
    expect(position.maxScrollExtent, greaterThan(0));
    expect(find.byKey(const Key('gallery_scrubber_track')), findsNothing);
    await tester.drag(find.byType(EntryView), const Offset(0, -60));
    await tester.pump();
    expect(find.byKey(const Key('gallery_scrubber_track')), findsOneWidget);
    final GalleryScrubber scrubber = tester.widget<GalleryScrubber>(
      find.byType(GalleryScrubber),
    );
    expect(
      scrubber.minSpan,
      closeTo(
        position.viewportDimension /
            (position.viewportDimension + position.maxScrollExtent),
        0.000001,
      ),
    );

    final double before = position.pixels;
    // 레일 위를 눌러도 목록은 움직이지 않고, 막히지 않고 아래 항목이 열린다.
    await tester.tap(find.byKey(const Key('gallery_scrubber_track')));
    await tester.pump();
    expect(position.pixels, before);
    expect(opened, isTrue);
    expect(find.byKey(const Key('gallery_scrubber_handle')), findsOneWidget);
    expect(find.byKey(const Key('scrubber_step_forward')), findsOneWidget);

    await tester.tap(find.byTooltip('정렬'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('수정된 날짜').last, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(
      tester.widget<GalleryScrubber>(find.byType(GalleryScrubber)).unitLabels,
      <String>['연', '월', '일'],
    );
  });

  testWidgets('표시 시간 0초면 스크롤 중 보이고 멈춘 뒤 숨는다', (WidgetTester tester) async {
    final Directory many = Directory('${root.path}${_sep}many_idle')
      ..createSync();
    for (int i = 0; i < 60; i++) {
      File('${many.path}${_sep}f${i.toString().padLeft(3, '0')}.png')
          .writeAsBytesSync(_png);
    }
    SettingsStore.instance.setScrubberHandleSeconds(0);
    await _boot(tester, _screen(startPath: many.path));
    expect(find.byKey(const Key('gallery_scrubber_track')), findsNothing);
    await tester.drag(find.byType(EntryView), const Offset(0, -80));
    await tester.pump();
    expect(find.byKey(const Key('gallery_scrubber_track')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const Key('gallery_scrubber_track')), findsNothing);
    expect(find.byKey(const Key('gallery_scrubber_handle')), findsNothing);
  });

  testWidgets('스크러버를 잡는 동안에는 그리드 스크롤이 잠긴다', (WidgetTester tester) async {
    final Directory many = Directory('${root.path}${_sep}many_lock')
      ..createSync();
    for (int i = 0; i < 60; i++) {
      File('${many.path}${_sep}f${i.toString().padLeft(3, '0')}.png')
          .writeAsBytesSync(_png);
    }
    SettingsStore.instance.setScrubberHandleSeconds(3);
    await _boot(tester, _screen(startPath: many.path));
    await tester.drag(find.byType(EntryView), const Offset(0, -60));
    await tester.pump();
    final Finder track = find.byKey(const Key('gallery_scrubber_track'));
    expect(track, findsOneWidget);

    ScrollPhysics? physicsOf() {
      final Scrollable s = tester.widget<Scrollable>(
        find
            .descendant(
              of: find.byType(EntryView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      return s.physics;
    }

    expect(physicsOf(), isNot(isA<NeverScrollableScrollPhysics>()));

    // 레일을 잡고 있는 동안에는 잠긴다(같은 손가락으로 그리드가 함께 밀리지 않게).
    final TestGesture g = await tester.startGesture(tester.getCenter(track));
    await g.moveBy(const Offset(0, -40));
    await tester.pump();
    expect(
      physicsOf(),
      isA<NeverScrollableScrollPhysics>(),
      reason: '스크러버를 잡는 동안 그리드 스크롤을 잠근다',
    );

    await g.up();
    await tester.pump();
    expect(
      physicsOf(),
      isNot(isA<NeverScrollableScrollPhysics>()),
      reason: '손을 떼면 다시 스크롤할 수 있다',
    );
  });
  testWidgets('레일 스와이프는 목록을 스크롤하고 핸들만 빠른 위치 이동한다', (WidgetTester tester) async {
    final Directory many = Directory('${root.path}${_sep}many3')..createSync();
    for (int i = 0; i < 60; i++) {
      File('${many.path}${_sep}f${i.toString().padLeft(3, '0')}.png')
          .writeAsBytesSync(_png);
    }
    SettingsStore.instance.setScrubberHandleSeconds(2);
    await _boot(tester, _screen(startPath: many.path));
    final ScrollPosition position = tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(EntryView),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;
    expect(position.maxScrollExtent, greaterThan(0));
    await tester.drag(find.byType(EntryView), const Offset(0, -60));
    await tester.pump();
    expect(find.byKey(const Key('gallery_scrubber_track')), findsOneWidget);

    await tester.drag(
      find.byKey(const Key('gallery_scrubber_track')),
      const Offset(0, -120),
    );
    await tester.pump();
    expect(position.pixels, greaterThan(0));

    final double beforeHandleDrag = position.pixels;
    final TestGesture gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('gallery_scrubber_handle'))),
    );
    await gesture.moveBy(const Offset(0, 30));
    await tester.pump();
    await gesture.moveBy(const Offset(0, 100));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(position.pixels, greaterThan(beforeHandleDrag));
  });

  testWidgets('화살표 버튼은 한 화면씩 이동한다', (WidgetTester tester) async {
    final Directory many = Directory('${root.path}${_sep}many4')..createSync();
    for (int i = 0; i < 60; i++) {
      File('${many.path}${_sep}f${i.toString().padLeft(3, '0')}.png')
          .writeAsBytesSync(_png);
    }
    await _boot(tester, _screen(startPath: many.path));
    final ScrollPosition position = tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(EntryView),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;
    await tester.drag(find.byType(EntryView), const Offset(0, -60));
    await tester.pump();
    await tester.tap(find.byKey(const Key('scrubber_step_forward')));
    await tester.pump();
    expect(position.pixels, greaterThan(0));
  });

  testWidgets('가로 스크롤에서도 레일은 목록을 스크롤한다', (WidgetTester tester) async {
    final Directory many = Directory('${root.path}${_sep}many_horizontal')
      ..createSync();
    for (int i = 0; i < 60; i++) {
      File('${many.path}${_sep}f${i.toString().padLeft(3, '0')}.png')
          .writeAsBytesSync(_png);
    }
    SettingsStore.instance.setGalleryAxis(GalleryAxis.horizontal);
    SettingsStore.instance.setScrubberHandleSeconds(2);
    await _boot(tester, _screen(startPath: many.path));
    final ScrollPosition position = tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(EntryView),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;
    expect(position.axisDirection, AxisDirection.right);
    await tester.drag(find.byType(EntryView), const Offset(-60, 0));
    await tester.pump();
    await tester.drag(
      find.byKey(const Key('gallery_scrubber_track')),
      const Offset(-140, 0),
    );
    await tester.pump();
    expect(position.pixels, greaterThan(0));
  });

  testWidgets('highlightPath가 화면 밖 멀리 있으면 스크롤해 보여준다', (
    WidgetTester tester,
  ) async {
    // 항목이 많아 지연 생성되는 폴더(맨 위에는 대상이 없다).
    final Directory many = Directory('${root.path}${_sep}many')..createSync();
    for (int i = 0; i < 80; i++) {
      File('${many.path}${_sep}img${i.toString().padLeft(3, '0')}.png')
          .writeAsBytesSync(_png);
    }
    final String target = '${many.path}${_sep}img070.png';

    await _boot(tester, _screen(startPath: many.path, highlightPath: target));
    // 목록 로딩(실제 IO)이 끝나 첫 타일이 보일 때까지 기다린다.
    for (int i = 0; i < 40 && find.text('img000.png').evaluate().isEmpty; i++) {
      await _act(tester, () => Future<void>.value());
    }
    // 스크롤 시도는 프레임마다 이어진다.
    for (int i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }

    final Finder tile = find.text('img070.png');
    expect(tile, findsOneWidget);
    final Rect r = tester.getRect(tile);
    final double h =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    // 화면 안(위아래 밖으로 나가지 않음)에 들어와 있어야 한다.
    expect(r.top, greaterThanOrEqualTo(0));
    expect(r.bottom, lessThanOrEqualTo(h));
  });

  testWidgets('onOpenItem receives scope and index', (
    WidgetTester tester,
  ) async {
    List<GalleryEntry>? scope;
    int? index;
    await _boot(
      tester,
      _screen(
        startPath: root.path,
        onOpenItem: (BuildContext ctx, List<GalleryEntry> s, int i) {
          scope = s;
          index = i;
        },
      ),
    );

    await _act(tester, () => tester.tap(find.text('a.png')));

    expect(scope, isNotNull);
    expect(index, isNotNull);
    expect(scope![index!].name, 'a.png');
    expect(scope!.map((GalleryEntry e) => e.name), contains('blob.bin'));
    expect(scope!.length, 5); // sub, a.png, book.zip, note.txt, blob.bin
  });

  testWidgets('folder/file split toggle shows and hides group headers', (
    WidgetTester tester,
  ) async {
    await _boot(tester, _screen(startPath: root.path));

    expect(find.text('폴더'), findsOneWidget);
    expect(find.text('파일'), findsOneWidget);

    await _act(tester, () => tester.tap(find.byTooltip('폴더/파일 분리')));

    expect(find.text('폴더'), findsNothing);
    expect(find.text('파일'), findsNothing);
  });

  testWidgets('search filters the current folder', (WidgetTester tester) async {
    await _boot(tester, _screen(startPath: root.path));

    await _act(tester, () => tester.tap(find.byTooltip('검색')));

    await _act(tester, () => tester.enterText(find.byType(TextField), 'note'));

    expect(find.text('note.txt'), findsOneWidget);
    expect(find.text('a.png'), findsNothing);
    expect(find.text('blob.bin'), findsNothing);
  });

  testWidgets('shows connection setup when no source is configured', (
    WidgetTester tester,
  ) async {
    SettingsStore.instance.setFsSource('');
    await _boot(tester, _screen(startPath: root.path));

    expect(find.text('전체 파일 접근 허용'), findsOneWidget);
    expect(find.text('폴더 선택'), findsOneWidget);
  });

  testWidgets('하단바 라벨 토글이 사진 라벨을 껐다 켠다', (WidgetTester tester) async {
    await _boot(tester, _screen(startPath: root.path));
    // 처음에는 사진 타일 이름이 보인다.
    expect(find.text('a.png'), findsOneWidget);

    await _act(tester, () => tester.tap(find.byTooltip('사진·동영상 라벨 끄기')));
    expect(find.text('a.png'), findsNothing);
    // 다른 종류(책·텍스트) 라벨은 그대로 보인다.
    expect(find.text('note.txt'), findsOneWidget);

    await _act(tester, () => tester.tap(find.byTooltip('사진·동영상 라벨 켜기')));
    expect(find.text('a.png'), findsOneWidget);
  });

  testWidgets('스크롤로 상단 바가 숨으면 경로(브레드크럼)도 함께 사라진다', (WidgetTester tester) async {
    final ScrollChromeController chrome = ScrollChromeController();
    await _boot(
      tester,
      GalleryModeScreen(chrome: chrome, startPath: root.path),
    );
    await _act(tester, () => tester.tap(find.text('sub')));

    final Finder crumb = find.byKey(const Key('gm_breadcrumb'));
    expect(crumb, findsOneWidget);
    final double y0 = tester.getTopLeft(crumb).dy;
    expect(y0, greaterThanOrEqualTo(0));

    // 아래로 스크롤하면 제목 줄과 함께 경로 줄도 위로 사라진다.
    chrome.applyScroll(120, userDriven: true, atTop: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(chrome.visible, isFalse);
    expect(tester.getTopLeft(crumb).dy, lessThan(0));

    // 위로 되돌리면 다시 나온다.
    chrome.applyScroll(-120, userDriven: true, atTop: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.getTopLeft(crumb).dy, closeTo(y0, 1));
  });
  testWidgets('항목 적은 폴더 콘텐츠는 브레드크럼 아래에서 시작한다', (WidgetTester tester) async {
    await _boot(tester, _screen(startPath: root.path));
    await _act(tester, () => tester.tap(find.text('sub')));

    final Finder crumb = find.byKey(const Key('gm_breadcrumb'));
    expect(crumb, findsOneWidget);
    expect(find.text('inner.txt'), findsOneWidget);
    final double crumbBottom = tester.getBottomRight(crumb).dy;
    final double contentTop = tester.getTopLeft(find.byType(EntryView)).dy;
    expect(contentTop, greaterThanOrEqualTo(crumbBottom));
  });

  testWidgets('상태 표시줄이 있어도 내용이 경로 줄(브레드크럼) 아래에서 시작한다', (
    WidgetTester tester,
  ) async {
    // 스크롤할 거리가 있는 폴더(바 뒤로 내용이 이어지는 배치).
    final Directory many = Directory('${root.path}${_sep}many_status')
      ..createSync();
    for (int i = 0; i < 40; i++) {
      File('${many.path}${_sep}f${i.toString().padLeft(2, '0')}.png')
          .writeAsBytesSync(_png);
    }

    await _boot(
      tester,
      Builder(
        builder: (BuildContext context) => MediaQuery(
          // 실기기처럼 상태 표시줄·탭 바만큼 위 여백이 있는 상태.
          data: MediaQuery.of(context).copyWith(
            viewPadding: const EdgeInsets.only(top: 24),
            padding: const EdgeInsets.only(top: 24),
          ),
          child: ShellInsets(
            stripHeight: 64,
            child: _screen(startPath: many.path),
          ),
        ),
      ),
    );

    final Finder crumb = find.byKey(const Key('gm_breadcrumb'));
    expect(crumb, findsOneWidget);
    final double crumbBottom = tester.getBottomRight(crumb).dy;
    // 첫 내용(그룹 머리글)은 경로 줄 아래에서 시작해야 가리지 않는다.
    final Finder header = find.text('파일');
    expect(header, findsOneWidget);
    expect(tester.getTopLeft(header).dy, greaterThanOrEqualTo(crumbBottom));
  });

  testWidgets('보기 방식 메뉴 아이콘이 배치와 맞는다', (WidgetTester tester) async {
    await _boot(tester, _screen(startPath: root.path));

    // 기본은 그리드.
    final Finder button = find.byTooltip('보기 방식');
    expect(
      find.descendant(of: button, matching: find.byIcon(Icons.grid_view)),
      findsOneWidget,
    );

    await _act(tester, () => tester.tap(button));
    await tester.pumpAndSettle();

    // 엇갈림 가로(행이 다름) = 가로 막대, 세로(열이 다름) = 세로 막대,
    // 양방(모자이크) = 모자이크, 그리드 = 격자.
    expect(find.byIcon(Icons.view_day), findsOneWidget);
    expect(find.byIcon(Icons.view_week), findsOneWidget);
    expect(find.byIcon(Icons.view_quilt), findsOneWidget);

    // 설정(메뉴에서 고른 것과 같은 경로)이 바뀌면 버튼 아이콘도 즉시 따라간다.
    SettingsStore.instance.setTileView(
      staggered: true,
      kind: StaggerKind.vertical,
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: button, matching: find.byIcon(Icons.view_week)),
      findsOneWidget,
    );

    SettingsStore.instance.setTileView(
      staggered: true,
      kind: StaggerKind.horizontal,
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: button, matching: find.byIcon(Icons.view_day)),
      findsOneWidget,
    );
  });

  testWidgets('정렬을 바꾸면 하단 바가 뜨고 전역 기본값으로도 지정할 수 있다', (
    WidgetTester tester,
  ) async {
    await _boot(tester, _screen(startPath: root.path));
    expect(find.byKey(const Key('folder_pref_bar')), findsNothing);

    // 정렬 팝업에서 '크기'를 고른다.
    await tester.tap(find.byTooltip('정렬'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<String>, '크기'));
    await tester.pumpAndSettle();

    // 폴더 기록이 생기고 안내 바가 뜬다.
    expect(find.byKey(const Key('folder_pref_bar')), findsOneWidget);
    expect(FolderPrefsStore.instance.count, 1);

    // '전역 기본값으로도'를 누르면 전역 정렬이 바뀌고 바가 닫힌다.
    await tester.tap(find.byKey(const Key('folder_pref_global')));
    await tester.pumpAndSettle();
    expect(SettingsStore.instance.gallerySortBy, LocalSortBy.size);
    expect(find.byKey(const Key('folder_pref_bar')), findsNothing);
  });

  testWidgets('APK 타일은 런처 아이콘을 그린다', (WidgetTester tester) async {
    File('${root.path}${_sep}KakaoTalk.apk')
        .writeAsBytesSync(<int>[0x50, 0x4b]);
    ApkIcon.clear();
    final TestDefaultBinaryMessenger messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(NativeChannel.channel, (
      MethodCall call,
    ) async {
      return call.method == 'apkIcon' ? _png : null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(NativeChannel.channel, null);
      ApkIcon.clear();
    });

    await _boot(tester, _screen(startPath: root.path));

    final Iterable<Image> images = tester.widgetList<Image>(find.byType(Image));
    expect(
      images.where((Image image) => image.image is MemoryImage),
      isNotEmpty,
    );
  });
}
