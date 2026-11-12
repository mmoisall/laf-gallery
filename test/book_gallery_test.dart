import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/book_document.dart';
import 'package:laf_gallery/data/favorites_store.dart';
import 'package:laf_gallery/data/history_store.dart';
import 'package:laf_gallery/data/reading_settings.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/book_gallery_screen.dart';
import 'package:laf_gallery/screens/book_preview_screen.dart';
import 'package:laf_gallery/screens/reading_mode_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 1x1 투명 PNG (페이지 픽스처).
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
    dir = Directory.systemTemp.createTempSync('laf_book_gallery');
  });

  tearDown(() {
    ReadingSettingsStore.tabletProbeOverride = null;
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } catch (_) {
      // Windows에서 열린 핸들이 남아 있으면 삭제가 실패할 수 있다.
    }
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

  testWidgets('페이지 타일 3개와 앱바(이름/페이지 수)가 보인다', (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 3);

    await _pump(tester, BookGalleryScreen(path: book.path, name: 'book.cbz'));
    await _settleIO(tester);

    expect(find.byType(BookGalleryScreen), findsOneWidget);
    expect(find.text('book.cbz'), findsOneWidget);
    // 앱바 부제(페이지 수) + 3페이지 타일 라벨.
    expect(find.text('3페이지'), findsNWidgets(2));

    expect(find.byKey(const ValueKey<String>('book_page_0')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('book_page_1')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('book_page_2')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('book_page_3')), findsNothing);

    // 페이지 항목은 'n페이지' 라벨로 보인다.
    expect(find.text('1페이지'), findsOneWidget);
    expect(find.text('2페이지'), findsOneWidget);

    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'archive directories open as folders and back returns to the group list',
    (WidgetTester tester) async {
      final File book = File(p('chapters.cbz'))
        ..writeAsBytesSync(
          _buildZip(<String, List<int>>{
            'Chapter 1/001.jpg': _png,
            'Chapter 1/002.jpg': _png,
            'Chapter 2/001.jpg': _png,
          }),
        );

      await _pump(
        tester,
        Builder(
          builder: (BuildContext context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (BuildContext _) => BookGalleryScreen(
                      path: book.path,
                      name: 'chapters.cbz',
                    ),
                  ),
                ),
                child: const Text('open book'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open book'));
      await tester.pump();
      await _settleIO(tester);

      expect(find.text('Chapter 1'), findsOneWidget);
      expect(find.text('Chapter 2'), findsOneWidget);
      expect(find.byIcon(Icons.folder), findsNWidgets(2));
      expect(find.byKey(const ValueKey<String>('book_page_0')), findsNothing);

      await tester.tap(find.text('Chapter 1'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('book_page_0')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('book_page_1')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('book_page_2')), findsNothing);

      await tester.tap(find.byTooltip('뒤로'));
      await tester.pumpAndSettle();
      expect(find.text('Chapter 1'), findsOneWidget);
      expect(find.text('Chapter 2'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('book_page_0')), findsNothing);

      await tester.tap(find.byTooltip('뒤로'));
      await tester.pumpAndSettle();
      expect(find.byType(BookGalleryScreen), findsNothing);
      expect(find.text('open book'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('startPage enters its matching archive folder', (
    WidgetTester tester,
  ) async {
    final File book = File(p('chapters.cbz'))
      ..writeAsBytesSync(
        _buildZip(<String, List<int>>{
          'Chapter 1/001.jpg': _png,
          'Chapter 2/001.jpg': _png,
        }),
      );

    await _pump(
      tester,
      BookGalleryScreen(path: book.path, name: 'chapters.cbz', startPage: 1),
    );
    await _settleIO(tester);

    expect(find.text('Chapter 2'), findsOneWidget);
    expect(find.text('Chapter 1'), findsNothing);
    expect(find.byKey(const ValueKey<String>('book_page_1')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('book_page_0')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('page search numbers and opens pages within the active folder', (
    WidgetTester tester,
  ) async {
    final File book = File(p('chapters.cbz'))
      ..writeAsBytesSync(
        _buildZip(<String, List<int>>{
          'Chapter 1/001.jpg': _png,
          'Chapter 1/002.jpg': _png,
          'Chapter 2/001.jpg': _png,
        }),
      );

    await _pump(
      tester,
      BookGalleryScreen(path: book.path, name: 'chapters.cbz'),
    );
    await _settleIO(tester);
    await tester.tap(find.text('Chapter 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('검색'));
    await tester.pumpAndSettle();
    expect(find.text('페이지 (1~2)'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '2');
    await tester.tap(find.text('열기'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final ReadingModeScreen reading = tester.widget<ReadingModeScreen>(
      find.byType(ReadingModeScreen),
    );
    expect(reading.startPage, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('하단 툴바에 검색·보기 방식·줌·읽기 버튼이 있다', (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 3);

    await _pump(tester, BookGalleryScreen(path: book.path, name: 'book.cbz'));
    await _settleIO(tester);

    expect(find.byTooltip('검색'), findsOneWidget);
    expect(find.byTooltip('보기 방식'), findsOneWidget);
    expect(find.byTooltip('줌 아웃'), findsOneWidget);
    expect(find.byTooltip('줌 인'), findsOneWidget);
    expect(find.byTooltip('읽기'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('보기 방식 팝업에 그리드/엇갈림 항목이 있다', (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 3);

    await _pump(tester, BookGalleryScreen(path: book.path, name: 'book.cbz'));
    await _settleIO(tester);

    await tester.tap(find.byTooltip('보기 방식'));
    await tester.pumpAndSettle();

    expect(find.text('그리드'), findsOneWidget);
    expect(find.text('엇갈림 세로'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('검색 버튼 -> 페이지 번호로 열기 다이얼로그', (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 3);

    await _pump(tester, BookGalleryScreen(path: book.path, name: 'book.cbz'));
    await _settleIO(tester);

    await tester.tap(find.byTooltip('검색'));
    await tester.pumpAndSettle();
    expect(find.text('페이지 번호로 열기'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '2');
    await tester.tap(find.text('열기'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final ReadingModeScreen reading = tester.widget<ReadingModeScreen>(
      find.byType(ReadingModeScreen),
    );
    expect(reading.startPage, 1); // 2페이지 -> 0부터 세는 1
    expect(tester.takeException(), isNull);
  });

  testWidgets('⋮ 처음부터 읽기 -> 리딩모드가 0페이지부터 열린다', (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 3);

    await _pump(tester, BookGalleryScreen(path: book.path, name: 'book.cbz'));
    await _settleIO(tester);

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text('처음부터 읽기'), findsOneWidget);

    await tester.tap(find.text('처음부터 읽기'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final ReadingModeScreen reading = tester.widget<ReadingModeScreen>(
      find.byType(ReadingModeScreen),
    );
    expect(reading.startPage ?? 0, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('타일을 탭하면 리딩모드가 그 페이지부터 열린다', (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 3);

    await _pump(tester, BookGalleryScreen(path: book.path, name: 'book.cbz'));
    await _settleIO(tester);
    expect(find.byType(ReadingModeScreen), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('book_page_1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final ReadingModeScreen reading = tester.widget<ReadingModeScreen>(
      find.byType(ReadingModeScreen),
    );
    expect(reading.startPage, 1);
    expect(reading.items, hasLength(1));
    expect(reading.items.first.kind, ReadingItemKind.book);
    expect(reading.items.first.path, book.path);
    expect(reading.items.first.name, 'book.cbz');
    expect(reading.title, 'book.cbz');
    expect(tester.takeException(), isNull);
  });

  testWidgets('열 수 없는 책 -> 한국어 오류 + 다시 시도, 무예외', (WidgetTester tester) async {
    await _pump(
      tester,
      BookGalleryScreen(path: p('nope.cbz'), name: 'nope.cbz'),
    );
    await _settleIO(tester);

    expect(find.text('책을 열 수 없습니다'), findsOneWidget);
    expect(find.text('nope.cbz'), findsWidgets); // 앱바 제목 + 본문
    expect(find.text('다시 시도'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dispose하면 문서가 닫히고 중복 dispose도 무예외', (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 1);

    await _pump(tester, BookGalleryScreen(path: book.path, name: 'book.cbz'));
    await _settleIO(tester);

    final BookGalleryScreenState state = tester.state<BookGalleryScreenState>(
      find.byType(BookGalleryScreen),
    );
    final BookDocument doc = state.document!;
    expect(state.document, isNotNull);

    await tester.pumpWidget(const SizedBox());
    expect(state.document, isNull);

    // 화면 dispose가 실제로 문서를 닫았는지 확인한다. Windows에서는 열린
    // 파일 핸들이 남아 있으면 삭제가 실패하므로, 삭제 가능 여부가 곧 닫힘 증거다.
    bool released = false;
    await tester.runAsync(() async {
      for (int i = 0; i < 20 && !released; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        try {
          book.deleteSync();
          released = true;
        } catch (_) {
          // 아직 잠겨 있음: 조금 더 기다린다.
        }
      }
    });
    expect(released, isTrue, reason: 'dispose가 문서를 닫지 않아 파일이 잠겨 있음');

    // 중복 dispose도 예외가 나지 않아야 한다.
    await tester.runAsync(() => doc.dispose());
    await tester.runAsync(() => doc.dispose());
    expect(tester.takeException(), isNull);
  });

  testWidgets('페이지 꾹누르기 -> 선택모드에 전체/완료와 북마크가 있다', (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 3);

    await _pump(tester, BookGalleryScreen(path: book.path, name: 'book.cbz'));
    await _settleIO(tester);

    await tester.longPress(find.byKey(const ValueKey<String>('book_page_0')));
    await tester.pumpAndSettle();

    expect(find.text('1개 선택'), findsOneWidget);
    expect(find.text('전체'), findsOneWidget);
    expect(find.text('완료'), findsOneWidget);
    expect(find.text('북마크'), findsOneWidget);
    expect(find.text('압축 파일은 수정할 수 없습니다'), findsOneWidget);

    // 탭으로 토글: 하나 더 고르면 2개.
    await tester.tap(find.byKey(const ValueKey<String>('book_page_1')));
    await tester.pumpAndSettle();
    expect(find.text('2개 선택'), findsOneWidget);

    // 모두 해제하면 선택모드에서 빠져나온다.
    await tester.tap(find.byKey(const ValueKey<String>('book_page_0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('book_page_1')));
    await tester.pumpAndSettle();
    expect(find.text('북마크'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('선택 후 북마크 -> 페이지들이 즐겨찾기에 등록된다', (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 3);

    await _pump(tester, BookGalleryScreen(path: book.path, name: 'book.cbz'));
    await _settleIO(tester);

    await tester.longPress(find.byKey(const ValueKey<String>('book_page_0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('전체'));
    await tester.pumpAndSettle();
    expect(find.text('3개 선택'), findsOneWidget);

    await tester.tap(find.text('북마크'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      FavoritesStore.instance
          .bookmarksOf(book.path)
          .map((FavoriteEntry e) => e.index),
      <int>[0, 1, 2],
    );
    expect(find.text('3개를 북마크했습니다'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('⋮ 정보 미리보기 -> showBookPreview 화면이 뜬다', (
    WidgetTester tester,
  ) async {
    final File book = writeZip('book.cbz', 2);

    await _pump(tester, BookGalleryScreen(path: book.path, name: 'book.cbz'));
    await _settleIO(tester);

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('정보 미리보기'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(BookPreviewScreen), findsOneWidget);
    expect(find.byType(BackdropFilter), findsWidgets);

    await _settleIO(tester);
    expect(tester.takeException(), isNull);
  });
}
