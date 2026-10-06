import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/book_gallery_screen.dart';
import 'package:laf_gallery/screens/book_preview_screen.dart';
import 'package:laf_gallery/screens/gallery_mode_screen.dart';
import 'package:laf_gallery/widgets.dart' show ScrollChromeController;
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
}) =>
    GalleryModeScreen(
      chrome: ScrollChromeController(),
      startPath: startPath,
      onOpenItem: onOpenItem,
      onOpenOther: onOpenOther,
    );

void main() {
  late Directory root;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{'fsMode': 'direct'});
    await SettingsStore.init();
    SettingsStore.instance.setFsSource('direct');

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

  testWidgets('renders a tile for every file kind', (WidgetTester tester) async {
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

  testWidgets('taps into a folder and back up again', (WidgetTester tester) async {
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

  testWidgets('other file delegates to onOpenOther', (WidgetTester tester) async {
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

  testWidgets('책 파일을 누르면 미리보기 대신 책 갤러리가 열린다',
      (WidgetTester tester) async {
    await _boot(tester, _screen(startPath: root.path));

    await _act(tester, () => tester.tap(find.text('book.zip')));

    expect(find.byType(BookGalleryScreen), findsOneWidget);
    expect(find.byType(BookPreviewScreen), findsNothing);
  });

  testWidgets('onOpenItem receives scope and index', (WidgetTester tester) async {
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

  testWidgets('folder/file split toggle shows and hides group headers',
      (WidgetTester tester) async {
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

    await _act(
        tester, () => tester.enterText(find.byType(TextField), 'note'));

    expect(find.text('note.txt'), findsOneWidget);
    expect(find.text('a.png'), findsNothing);
    expect(find.text('blob.bin'), findsNothing);
  });

  testWidgets('shows connection setup when no source is configured',
      (WidgetTester tester) async {
    SettingsStore.instance.setFsSource('');
    await _boot(tester, _screen(startPath: root.path));

    expect(find.text('전체 파일 접근 허용'), findsOneWidget);
    expect(find.text('폴더 선택'), findsOneWidget);
  });

  testWidgets('하단바 라벨 토글이 사진 라벨을 껐다 켠다',
      (WidgetTester tester) async {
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

  testWidgets('스크롤로 상단 바가 숨으면 경로(브레드크럼)도 함께 사라진다',
      (WidgetTester tester) async {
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
    SettingsStore.instance
        .setTileView(staggered: true, kind: StaggerKind.vertical);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: button, matching: find.byIcon(Icons.view_week)),
      findsOneWidget,
    );

    SettingsStore.instance
        .setTileView(staggered: true, kind: StaggerKind.horizontal);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: button, matching: find.byIcon(Icons.view_day)),
      findsOneWidget,
    );
  });
}
