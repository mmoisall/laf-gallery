import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/external_open.dart';
import 'package:laf_gallery/data/favorites_store.dart';
import 'package:laf_gallery/data/history_store.dart';
import 'package:laf_gallery/data/reading_settings.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/book_gallery_screen.dart';
import 'package:laf_gallery/screens/book_preview_screen.dart';
import 'package:laf_gallery/screens/reading_mode_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 1x1 투명 PNG (책 페이지 픽스처).
final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg==',
);

/// 이름 있는 항목들을 담은 zip 바이트.
Uint8List _buildZip(Map<String, List<int>> files) {
  final Archive archive = Archive();
  files.forEach((String name, List<int> data) {
    archive.addFile(ArchiveFile.bytes(name, data));
  });
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

/// 화면이 넉넉히 보이도록 큰 표면에 위젯을 올린다.
Future<void> _pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(1000, 2000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: child));
}

/// 실제 파일 IO(FutureBuilder)가 끝날 때까지 프레임을 돌린다.
Future<void> _settleIO(WidgetTester tester) async {
  for (int i = 0; i < 25; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty) return;
  }
}

/// 버튼을 누르고 (플랫폼 채널 future 포함) 프레임을 돌린다.
Future<void> _tap(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 30)),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// 스낵바 수명(4초)을 넘겨 타이머를 정리한다.
Future<void> _drainSnackBars(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
    await ReadingSettingsStore.init();
    await HistoryStore.init();
    await FavoritesStore.init();
    ReadingSettingsStore.tabletProbeOverride = () => false;
    dir = Directory.systemTemp.createTempSync('laf_book_preview');
    // 채널이 없는(=핸들러 없는) 테스트 환경을 보장한다.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ExternalOpen.channel, null);
  });

  tearDown(() {
    ReadingSettingsStore.tabletProbeOverride = null;
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  String p(String name) => '${dir.path}${Platform.pathSeparator}$name';

  File writeZip(String name, int pages) {
    final Map<String, List<int>> files = <String, List<int>>{};
    for (int i = 0; i < pages; i++) {
      files['p${i + 1}.png'] = _png;
    }
    final File file = File(p(name));
    file.writeAsBytesSync(_buildZip(files));
    return file;
  }

  testWidgets('책: 큰 표지 + 다음 N페이지 미리보기 + 버튼들이 보인다',
      (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 5);

    await _pump(tester, BookPreviewScreen(path: book.path, name: 'book.cbz'));
    await _settleIO(tester);

    // 페이지 겹침 스트립(가운데 = 보던/첫 페이지)이 그려진다.
    expect(find.byType(PageView), findsNothing);
    expect(find.byType(Image), findsWidgets);
    final Stack stack = tester.widget<Stack>(
      find.byKey(const Key('book_preview_stack')),
    );
    expect(stack.children.last.key, const ValueKey<String>('book_preview_center'));
    final List<Positioned> cards = stack.children.cast<Positioned>().toList();
    final Positioned center = cards.last;
    // 모든 카드의 기준 상단이 같아 우측 카드가 위로 뜨지 않는다.
    expect(cards.every((Positioned card) => card.top == center.top), isTrue);

    expect(find.text('처음부터'), findsOneWidget);
    expect(find.text('이어보기'), findsNothing);
    expect(find.text('갤러리모드로 열기'), findsOneWidget);
    expect(find.text('다른앱에서 열기'), findsOneWidget);
    expect(find.text('즐겨찾기'), findsOneWidget);
    expect(find.text('바로가기'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('미리보기 장수 설정(1~8)을 책 스트립의 양옆 장수로 쓴다',
      (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 8);
    SettingsStore.instance.setBookPreviewCount(5);

    await _pump(tester, BookPreviewScreen(path: book.path, name: 'book.cbz'));
    await _settleIO(tester);

    // 가운데 1페이지 + 양옆 5장씩(오른쪽 2~6페이지)이 스택에 생성된다.
    expect(find.text('6'), findsOneWidget);
    expect(find.text('7'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('스트립은 끄는 동안 손가락을 따라 미끄러지고, 놓으면 그 자리에 선다',
      (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 5);
    await _pump(tester, BookPreviewScreen(path: book.path, name: 'book.cbz'));
    await _settleIO(tester);

    final Finder stack = find.byKey(const Key('book_preview_stack'));
    // 3번째 페이지는 끄는 동안에도 멈춘 뒤에도 이웃으로 남는다.
    final Finder third = find.byKey(const ValueKey<String>('book_preview_2'));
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
    // 로딩 표시(스피너) 때문에 pumpAndSettle은 못 쓴다.
    for (int i = 0; i < 14; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    final double settled = tester.getTopLeft(third).dx;

    // 손을 떼면 그 자리에 그대로 선다(항목 경계로 튕기지 않는다).
    expect(afterUp, closeTo(beforeUp, 1));
    expect(settled, closeTo(beforeUp, 1));
    // 지금 항목은 가장 가까운 항목이 된다.
    expect(find.text('2 / 5'), findsOneWidget);
  });

  testWidgets('세게 튕기면 관성으로 더 멀리 간다', (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 5);
    await _pump(tester, BookPreviewScreen(path: book.path, name: 'book.cbz'));
    await _settleIO(tester);

    final Finder stack = find.byKey(const Key('book_preview_stack'));
    // 같은 거리를 천천히 끌면 제자리에 붙는다.
    final TestGesture g = await tester.startGesture(tester.getCenter(stack));
    await g.moveBy(const Offset(-40, 0));
    await tester.pump();
    await g.moveBy(const Offset(-20, 0));
    await tester.pump();
    await g.up();
    for (int i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    final int slow = _previewPage(tester);
    expect(slow, 1);

    // 같은 거리를 세게 튕기면 관성으로 두 칸 이상 굴러간다.
    await tester.fling(stack, const Offset(-60, 0), 1400);
    for (int i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    expect(_previewPage(tester), greaterThan(slow + 1));
    await _settleIO(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('기록이 있으면 이어보기 + 진행도가 표시된다', (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 5);
    HistoryStore.instance.record(
      id: book.path,
      name: 'book.cbz',
      kind: HistoryKind.book,
      pageCount: 5,
      lastPage: 3,
    );

    await _pump(tester, BookPreviewScreen(path: book.path, name: 'book.cbz'));
    await _settleIO(tester);

    // 보던 페이지(3)가 스트립 가운데 -> 진행도도 그 위치.
    expect(find.text('3 / 5 · 60%'), findsOneWidget);
    expect(find.text('3 / 5'), findsOneWidget);
    expect(find.text('처음부터'), findsOneWidget);
    expect(find.text('이어보기'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('이어보기 -> 기록 페이지부터 리딩모드가 열린다', (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 5);
    HistoryStore.instance.record(
      id: book.path,
      name: 'book.cbz',
      kind: HistoryKind.book,
      pageCount: 5,
      lastPage: 3,
    );

    await _pump(tester, BookPreviewScreen(path: book.path, name: 'book.cbz'));
    await _settleIO(tester);

    await _tap(tester, '이어보기');
    await _settleIO(tester);

    final ReadingModeScreen reading =
        tester.widget<ReadingModeScreen>(find.byType(ReadingModeScreen));
    expect(reading.startPage, 2); // 3페이지 -> 0부터 세는 2
    expect(tester.takeException(), isNull);
  });

  testWidgets('처음부터 -> 0페이지부터 리딩모드가 열린다', (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 5);

    await _pump(tester, BookPreviewScreen(path: book.path, name: 'book.cbz'));
    await _settleIO(tester);

    await _tap(tester, '처음부터');
    await _settleIO(tester);

    final ReadingModeScreen reading =
        tester.widget<ReadingModeScreen>(find.byType(ReadingModeScreen));
    expect(reading.startPage ?? 0, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('갤러리모드로 열기 -> BookGalleryScreen이 열린다', (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 3);

    await _pump(tester, BookPreviewScreen(path: book.path, name: 'book.cbz'));
    await _settleIO(tester);

    await _tap(tester, '갤러리모드로 열기');
    await _settleIO(tester);

    expect(find.byType(BookGalleryScreen), findsOneWidget);
    // 기록이 없으면 0페이지부터.
    final BookGalleryScreen gallery =
        tester.widget<BookGalleryScreen>(find.byType(BookGalleryScreen));
    expect(gallery.startPage, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('갤러리모드로 열기는 보던 페이지 위치로 연다', (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 40);
    HistoryStore.instance.record(
      id: book.path,
      name: 'book.cbz',
      kind: HistoryKind.book,
      pageCount: 40,
      lastPage: 25,
    );

    await _pump(tester, BookPreviewScreen(path: book.path, name: 'book.cbz'));
    await _settleIO(tester);

    await _tap(tester, '갤러리모드로 열기');
    await _settleIO(tester);

    final BookGalleryScreen gallery =
        tester.widget<BookGalleryScreen>(find.byType(BookGalleryScreen));
    expect(gallery.startPage, 24);
  });

  testWidgets('startPage를 주면 그 페이지가 스트립 가운데에 온다',
      (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 6);

    await _pump(
      tester,
      BookPreviewScreen(path: book.path, name: 'book.cbz', startPage: 3),
    );
    await _settleIO(tester);

    expect(find.text('4 / 6'), findsOneWidget);
    // 그 페이지부터 읽기.
    await _tap(tester, '처음부터');
    await _settleIO(tester);
    final ReadingModeScreen screen =
        tester.widget<ReadingModeScreen>(find.byType(ReadingModeScreen));
    expect(screen.start, 0);
  });

  testWidgets('빈 화면을 누르면 닫힌다(뒤로가기)', (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 2);
    // 실제 흐름처럼 push해서 띄운다(닫기 = pop).
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (BuildContext context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showBookPreview(
                  context,
                  path: book.path,
                  name: 'book.cbz',
                ),
                child: const Text('열기'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await tester.tap(find.text('열기'));
      await tester.pump();
      for (int i = 0; i < 12; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        await tester.pump();
      }
    });
    await tester.pump();
    expect(find.byType(BookPreviewScreen), findsOneWidget);

    // 닫기(X)를 누르면 화면이 닫힌다.
    await tester.tap(find.byIcon(Icons.close));
    for (int i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(find.byType(BookPreviewScreen), findsNothing);
  });

  testWidgets('다른앱에서 열기: 채널이 없어도 무예외 + 안내', (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 1);

    await _pump(tester, BookPreviewScreen(path: book.path, name: 'book.cbz'));
    await _settleIO(tester);

    await _tap(tester, '다른앱에서 열기');

    expect(tester.takeException(), isNull);
    // 채널이 없으면 '앱 없음' 안내이거나 '열지 못했습니다' 안내가 뜬다(둘 다 무예외).
    expect(find.byType(SnackBar), findsOneWidget);
    await _drainSnackBars(tester);
  });

  testWidgets('즐겨찾기 버튼은 바로가기를 토글한다', (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 1);

    await _pump(tester, BookPreviewScreen(path: book.path, name: 'book.cbz'));
    await _settleIO(tester);

    expect(find.byIcon(Icons.star_border), findsOneWidget);
    await _tap(tester, '즐겨찾기');
    expect(FavoritesStore.instance.hasShortcut(book.path), isTrue);
    expect(find.byIcon(Icons.star), findsOneWidget);
    await _drainSnackBars(tester);

    await _tap(tester, '즐겨찾기');
    expect(FavoritesStore.instance.hasShortcut(book.path), isFalse);
    expect(find.byIcon(Icons.star_border), findsOneWidget);
    await _drainSnackBars(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('바로가기: 홈 화면에 바로가기를 추가한다', (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 1);
    final List<MethodCall> calls = <MethodCall>[];
    _mockIo(tester, calls, canPin: true, pin: true);

    await _pump(tester, BookPreviewScreen(path: book.path, name: 'book.cbz'));
    await _settleIO(tester);

    await _tap(tester, '바로가기');
    await tester.tap(find.byKey(const Key('shortcut_mode_read')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final MethodCall pin =
        calls.firstWhere((MethodCall c) => c.method == 'pinShortcut');
    final Map<Object?, Object?> args = pin.arguments as Map<Object?, Object?>;
    expect(args['filePath'], book.path);
    expect(args['label'], 'book.cbz');
    expect(args['target'], 'laf');
    expect(args['mode'], 'read');
    expect(find.text('홈 화면에 바로가기를 추가했습니다'), findsOneWidget);
    await _drainSnackBars(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('바로가기: 지원하지 않는 기기면 안내만 한다', (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 1);
    final List<MethodCall> calls = <MethodCall>[];
    _mockIo(tester, calls, canPin: false, pin: false);

    await _pump(tester, BookPreviewScreen(path: book.path, name: 'book.cbz'));
    await _settleIO(tester);

    await _tap(tester, '바로가기');

    expect(calls.any((MethodCall c) => c.method == 'pinShortcut'), isFalse);
    expect(find.text('이 기기에서는 홈 화면 바로가기를 지원하지 않습니다'), findsOneWidget);
    await _drainSnackBars(tester);
  });

  testWidgets('열 수 없는 책 -> 한국어 안내, 무예외', (WidgetTester tester) async {
    await _pump(
      tester,
      BookPreviewScreen(path: p('nope.cbz'), name: 'nope.cbz'),
    );
    await _settleIO(tester);

    expect(find.text('책을 열 수 없습니다.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dispose하면 문서가 닫히고 중복 dispose도 무예외',
      (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 1);

    await _pump(tester, BookPreviewScreen(path: book.path, name: 'book.cbz'));
    await _settleIO(tester);

    final BookPreviewScreenState state = tester
        .state<BookPreviewScreenState>(find.byType(BookPreviewScreen));
    expect(state.document, isNotNull);

    await tester.pumpWidget(const SizedBox());
    expect(state.document, isNull);

    // 두 번째 dispose도 예외가 나지 않아야 한다.
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);

    // 실제로 닫혔는지: Windows에서는 열린 핸들이 남으면 삭제가 실패한다.
    bool released = false;
    await tester.runAsync(() async {
      for (int i = 0; i < 20 && !released; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        try {
          book.deleteSync();
          released = true;
        } catch (_) {}
      }
    });
    expect(released, isTrue);
  });

  testWidgets('showBookPreview: 블러 배경 위에 화면을 띄운다',
      (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 2);

    await _pump(
      tester,
      Builder(
        builder: (BuildContext context) => Center(
          child: ElevatedButton(
            onPressed: () => showBookPreview(
              context,
              path: book.path,
              name: 'book.cbz',
            ),
            child: const Text('열기'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('열기'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(BookPreviewScreen), findsOneWidget);
    expect(find.byType(BackdropFilter), findsWidgets);
    await _settleIO(tester);
    expect(tester.takeException(), isNull);
  });
}

/// laf/io 채널을 흉내 내 바로가기 호출을 기록한다.
void _mockIo(
  WidgetTester tester,
  List<MethodCall> calls, {
  required bool canPin,
  required bool pin,
}) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(ExternalOpen.channel, (MethodCall call) async {
    calls.add(call);
    if (call.method == 'canPinShortcut') return canPin;
    if (call.method == 'pinShortcut') return pin;
    return null;
  });
  addTearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ExternalOpen.channel, null);
  });
}

/// 미리보기 상단의 "N / M"에서 N(1부터)을 읽는다.
int _previewPage(WidgetTester tester) {
  final Finder f = find.textContaining(RegExp(r'^\d+ / \d+$'));
  return int.parse(tester.widget<Text>(f.first).data!.split(" / ").first);
}
