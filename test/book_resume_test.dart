import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/history_store.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/open_file.dart';
import 'package:laf_gallery/screens/reading_mode_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
    await HistoryStore.init();
    HistoryStore.instance.clear();
  });

  Future<void> pumpLauncher(
    WidgetTester tester, {
    required String path,
    required String name,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (BuildContext context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () =>
                    openBookReading(context, path: path, name: name),
                child: const Text('열기'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('기록이 있으면 이어보기/처음부터를 묻고, 이어보기는 그 페이지로 연다',
      (WidgetTester tester) async {
    HistoryStore.instance.record(
      id: '/books/sample.cbz',
      name: 'sample.cbz',
      kind: HistoryKind.book,
      pageCount: 240,
      lastPage: 12,
    );

    await pumpLauncher(
      tester,
      path: '/books/sample.cbz',
      name: 'sample.cbz',
    );

    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();

    // 선택지.
    expect(find.text('이어보기'), findsOneWidget);
    expect(find.text('처음부터'), findsOneWidget);
    expect(find.textContaining('12'), findsWidgets);

    await tester.tap(find.text('이어보기'));
    await tester.pumpAndSettle();

    final ReadingModeScreen reader =
        tester.widget<ReadingModeScreen>(find.byType(ReadingModeScreen));
    expect(reader.startPage, 11); // 12페이지 = 인덱스 11
  });

  testWidgets('처음부터를 고르면 첫 페이지로 연다', (WidgetTester tester) async {
    HistoryStore.instance.record(
      id: '/books/sample.cbz',
      name: 'sample.cbz',
      kind: HistoryKind.book,
      pageCount: 240,
      lastPage: 12,
    );

    await pumpLauncher(
      tester,
      path: '/books/sample.cbz',
      name: 'sample.cbz',
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('처음부터'));
    await tester.pumpAndSettle();

    final ReadingModeScreen reader =
        tester.widget<ReadingModeScreen>(find.byType(ReadingModeScreen));
    expect(reader.startPage, 0);
  });

  testWidgets('기록이 없으면 묻지 않고 바로 연다', (WidgetTester tester) async {
    await pumpLauncher(
      tester,
      path: '/books/new.cbz',
      name: 'new.cbz',
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();

    expect(find.text('이어보기'), findsNothing);
    expect(find.byType(ReadingModeScreen), findsOneWidget);
    final ReadingModeScreen reader =
        tester.widget<ReadingModeScreen>(find.byType(ReadingModeScreen));
    expect(reader.startPage, 0);
  });

  testWidgets('1페이지 기록뿐이면 묻지 않는다', (WidgetTester tester) async {
    HistoryStore.instance.record(
      id: '/books/one.cbz',
      name: 'one.cbz',
      kind: HistoryKind.book,
      pageCount: 100,
      lastPage: 1,
    );

    await pumpLauncher(tester, path: '/books/one.cbz', name: 'one.cbz');
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();

    expect(find.text('이어보기'), findsNothing);
    expect(find.byType(ReadingModeScreen), findsOneWidget);
  });
}
