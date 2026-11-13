import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/albums_store.dart';
import 'package:laf_gallery/data/favorites_store.dart';
import 'package:laf_gallery/data/history_store.dart';
import 'package:laf_gallery/data/reading_settings.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/album_folders_screen.dart';
import 'package:laf_gallery/screens/albums_screen.dart';
import 'package:laf_gallery/screens/book_preview_screen.dart';
import 'package:laf_gallery/screens/gallery_mode_screen.dart';

import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
    await ReadingSettingsStore.init();
    await HistoryStore.init();
    await FavoritesStore.init();
    AlbumsStore.resetForTest(const <AlbumNode>[], const <String>{});
    AlbumsStore.resetForTest(
      const <AlbumNode>[],
      const <String>{},
      kind: CollectionKind.book,
    );
  });

  test('등록 항목이 책 파일인지 확장자로 판별한다(폴더 등록값은 하위 호환)', () async {
    final AlbumsStore s = AlbumsStore.forKind(CollectionKind.book);

    expect(s.isFileEntry('/books/모래의 여자.cbz'), isTrue);
    expect(s.isFileEntry(r'C:\books\a.zip'), isTrue);
    expect(s.isFileEntry('/books/a.cb7'), isTrue);
    expect(s.isFileEntry('/books/a.pdf'), isTrue);

    // 예전에 등록한 폴더 경로는 확장자가 없어 폴더로 남는다.
    expect(s.isFileEntry('/books/만화방'), isFalse);
    expect(s.isFileEntry(r'C:\books\스캔본'), isFalse);
  });

  testWidgets('라이브러리에서 책 파일을 누르면 미리보기 화면이 뜬다', (WidgetTester tester) async {
    AlbumsStore.resetForTest(
      const <AlbumNode>[
        AlbumFolder(albumId: '/books/모래의 여자.cbz', name: '모래의 여자.cbz'),
      ],
      const <String>{},
      kind: CollectionKind.book,
    );

    await tester.pumpWidget(
      const MaterialApp(home: AlbumsScreen(kind: CollectionKind.book)),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey<String>('/books/모래의 여자.cbz')));
    // 페이지 전환을 넘긴다(커버 로딩 스피너 때문에 pumpAndSettle은 피한다).
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(BookPreviewScreen), findsOneWidget);
    expect(find.byType(GalleryModeScreen), findsNothing);
  });

  testWidgets('라이브러리의 폴더를 누르면 미디어만 보이는 갤모드로 열린다', (WidgetTester tester) async {
    AlbumsStore.resetForTest(
      const <AlbumNode>[AlbumFolder(albumId: '/books/만화방', name: '만화방')],
      const <String>{},
      kind: CollectionKind.book,
    );

    await tester.pumpWidget(
      const MaterialApp(home: AlbumsScreen(kind: CollectionKind.book)),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey<String>('/books/만화방')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final GalleryModeScreen screen = tester.widget<GalleryModeScreen>(
      find.byType(GalleryModeScreen),
    );
    expect(screen.mediaOnly, isTrue);
    expect(screen.startPath, '/books/만화방');
  });

  testWidgets('라이브러리 등록 화면은 기본이 책 파일이고 폴더 모드로도 열린다', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: AlbumFoldersScreen(kind: CollectionKind.book)),
    );
    await tester.pump();
    expect(find.text('책 파일 등록'), findsOneWidget);

    await tester.pumpWidget(
      const MaterialApp(
        home: AlbumFoldersScreen(kind: CollectionKind.book, foldersMode: true),
      ),
    );
    await tester.pump();
    expect(find.text('라이브러리 폴더 등록'), findsOneWidget);
  });

  testWidgets('그룹 타일에 자식이 있어도 콜라주 경로가 예외 없이 그려진다', (WidgetTester tester) async {
    AlbumsStore.resetForTest(<AlbumNode>[
      AlbumGroup(
        id: 'g:1',
        name: '여행',
        children: <AlbumNode>[
          const AlbumFolder(albumId: 'a1', name: 'Camera'),
          const AlbumFolder(albumId: 'a2', name: '제주'),
        ],
      ),
    ], const <String>{});

    await tester.pumpWidget(const MaterialApp(home: AlbumsScreen()));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey<String>('g:1')), findsOneWidget);
    expect(find.text('그룹 · 2개'), findsOneWidget);
  });
}
