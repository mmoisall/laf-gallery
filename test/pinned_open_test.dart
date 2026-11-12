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
import 'package:laf_gallery/screens/gallery_mode_screen.dart';
import 'package:laf_gallery/screens/open_file.dart';
import 'package:laf_gallery/screens/reading_mode_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
    dir = Directory.systemTemp.createTempSync('laf_pinned');
  });

  tearDown(() {
    ReadingSettingsStore.tabletProbeOverride = null;
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } catch (_) {
      // 이미지 디코더가 파일을 잡고 있으면 실패할 수 있다.
    }
  });

  /// 4장짜리 cbz를 만든다.
  String writeBook() {
    final Archive archive = Archive();
    for (int i = 1; i <= 4; i++) {
      archive.addFile(
        ArchiveFile.bytes('p$i.png', Uint8List.fromList(<int>[1, 2, 3, 4])),
      );
    }
    final String path = '${dir.path}${Platform.pathSeparator}book.cbz';
    File(path).writeAsBytesSync(ZipEncoder().encode(archive));
    return path;
  }

  Future<void> pumpOpen(
    WidgetTester tester,
    String path, {
    PinnedOpenMode mode = PinnedOpenMode.read,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (BuildContext context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => openPinnedPath(context, path, mode: mode),
                child: const Text('열기'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('바로가기로 들어온 책은 리딩모드로 열린다', (WidgetTester tester) async {
    final String cbz = writeBook();
    await pumpOpen(tester, cbz);
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(ReadingModeScreen), findsOneWidget);
  });

  testWidgets('바로가기로 들어온 폴더는 갤러리모드로 열린다',
      (WidgetTester tester) async {
    final Directory sub = Directory('${dir.path}${Platform.pathSeparator}sub')
      ..createSync();
    File('${sub.path}${Platform.pathSeparator}a.txt').writeAsStringSync('x');
    await pumpOpen(tester, sub.path);

    expect(find.byType(GalleryModeScreen), findsOneWidget);
  });

  testWidgets('바로가기마다 미리보기 모드를 쓸 수 있다', (WidgetTester tester) async {
    final String cbz = writeBook();
    await pumpOpen(tester, cbz, mode: PinnedOpenMode.preview);
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(BookPreviewScreen), findsOneWidget);
    expect(find.byType(ReadingModeScreen), findsNothing);
  });

  testWidgets('바로가기마다 책 갤러리 모드를 쓸 수 있다', (WidgetTester tester) async {
    final String cbz = writeBook();
    await pumpOpen(tester, cbz, mode: PinnedOpenMode.gallery);
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(BookGalleryScreen), findsOneWidget);
  });
}
