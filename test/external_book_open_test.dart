import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/favorites_store.dart';
import 'package:laf_gallery/data/history_store.dart';
import 'package:laf_gallery/data/reading_settings.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/book_preview_screen.dart';
import 'package:laf_gallery/screens/open_file.dart';
import 'package:laf_gallery/screens/reading_mode_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 1x1 투명 PNG (책 페이지 픽스처).
final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg==',
);

Uint8List _buildZip() {
  final Archive archive = Archive();
  archive.addFile(ArchiveFile.bytes('p1.png', _png));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

Future<void> _pumpLauncher(
  WidgetTester tester, {
  required String path,
  required String name,
  required bool external,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (BuildContext context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () =>
                  openLocalFile(context, path, fromExternal: external),
              child: const Text('열기'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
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
    HistoryStore.instance.clear();
    dir = Directory.systemTemp.createTempSync('laf_external_book');
  });

  tearDown(() {
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  File writeBook(String name) {
    final File file = File('${dir.path}${Platform.pathSeparator}$name');
    file.writeAsBytesSync(_buildZip());
    return file;
  }

  test('외부 열기 미리보기는 기본 꺼짐이고 저장된다', () async {
    expect(SettingsStore.instance.externalBookPreview, isFalse);

    SettingsStore.instance.setExternalBookPreview(true);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('externalBookPreview'), isTrue);

    await SettingsStore.init();
    expect(SettingsStore.instance.externalBookPreview, isTrue);
  });

  testWidgets('외부에서 연 책은 기본으로 리딩모드로 열린다', (WidgetTester tester) async {
    final File book = writeBook('external.cbz');

    await _pumpLauncher(
      tester,
      path: book.path,
      name: 'external.cbz',
      external: true,
    );
    await tester.tap(find.text('열기'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(ReadingModeScreen), findsOneWidget);
    expect(find.byType(BookPreviewScreen), findsNothing);
  });

  testWidgets('외부 열기 미리보기를 켜면 기존 미리보기로 열린다', (WidgetTester tester) async {
    SettingsStore.instance.setExternalBookPreview(true);
    final File book = writeBook('external-preview.cbz');

    await _pumpLauncher(
      tester,
      path: book.path,
      name: 'external-preview.cbz',
      external: true,
    );
    await tester.tap(find.text('열기'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(BookPreviewScreen), findsOneWidget);
    expect(find.byType(ReadingModeScreen), findsNothing);
  });

  testWidgets('내부에서 연 책은 기존처럼 미리보기로 열린다', (WidgetTester tester) async {
    final File book = writeBook('internal.cbz');

    await _pumpLauncher(
      tester,
      path: book.path,
      name: 'internal.cbz',
      external: false,
    );
    await tester.tap(find.text('열기'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(BookPreviewScreen), findsOneWidget);
    expect(find.byType(ReadingModeScreen), findsNothing);
  });
}
