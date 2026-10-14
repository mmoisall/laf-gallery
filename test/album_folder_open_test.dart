import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/albums_store.dart';
import 'package:laf_gallery/data/local_fs.dart';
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
    AlbumsStore.resetForTest(const <AlbumNode>[], const <String>{},
        kind: CollectionKind.book);
  });

  test('등록 항목이 책 파일인지 확장자로 판별한다(폴더 등록값은 하위 호환)',
      () async {
    final AlbumsStore s = AlbumsStore.forKind(CollectionKind.book);

    expect(s.isFileEntry('/books/모래의 여자.cbz'), isTrue);
    expect(s.isFileEntry(r'C:\books\a.zip'), isTrue);
    expect(s.isFileEntry('/books/a.cb7'), isTrue);
    expect(s.isFileEntry('/books/a.pdf'), isTrue);

    // 예전에 등록한 폴더 경로는 확장자가 없어 폴더로 남는다.
    expect(s.isFileEntry('/books/만화방'), isFalse);
    expect(s.isFileEntry(r'C:\books\스캔본'), isFalse);
  });

  testWidgets('라이브러리에서 책 파일을 누르면 미리보기 화면이 뜬다',
      (WidgetTester tester) async {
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

  testWidgets('라이브러리의 폴더를 누르면 미디어만 보이는 갤모드로 열린다',
      (WidgetTester tester) async {
    AlbumsStore.resetForTest(
      const <AlbumNode>[
        AlbumFolder(albumId: '/books/만화방', name: '만화방'),
      ],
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

    final GalleryModeScreen screen =
        tester.widget<GalleryModeScreen>(find.byType(GalleryModeScreen));
    expect(screen.mediaOnly, isTrue);
    expect(screen.startPath, '/books/만화방');
  });

  test('사진 앨범 폴더를 갤모드로 열 수 있는지 판정한다', () {
    // 경로를 못 찾았거나(권한 없음) 직접 경로가 아니면 갤모드로 못 연다.
    expect(canOpenFolderInGalleryMode(null, null), isFalse);
    expect(canOpenFolderInGalleryMode('/a/b', null), isFalse);
    expect(canOpenFolderInGalleryMode(null, _FakeSource('direct')), isFalse);
    expect(canOpenFolderInGalleryMode('/a/b', _FakeSource('saf')), isFalse);
    expect(canOpenFolderInGalleryMode('/a/b', _FakeSource('direct')), isTrue);
  });

  testWidgets('라이브러리 등록 화면은 기본이 책 파일이고 폴더 모드로도 열린다',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: AlbumFoldersScreen(kind: CollectionKind.book)),
    );
    await tester.pump();
    expect(find.text('책 파일 등록'), findsOneWidget);

    await tester.pumpWidget(
      const MaterialApp(
        home: AlbumFoldersScreen(
          kind: CollectionKind.book,
          foldersMode: true,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('라이브러리 폴더 등록'), findsOneWidget);
  });

  testWidgets('그룹 타일에 자식이 있어도 콜라주 경로가 예외 없이 그려진다',
      (WidgetTester tester) async {
    AlbumsStore.resetForTest(
      <AlbumNode>[
        AlbumGroup(
          id: 'g:1',
          name: '여행',
          children: <AlbumNode>[
            const AlbumFolder(albumId: 'a1', name: 'Camera'),
            const AlbumFolder(albumId: 'a2', name: '제주'),
          ],
        ),
      ],
      const <String>{},
    );

    await tester.pumpWidget(const MaterialApp(home: AlbumsScreen()));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey<String>('g:1')), findsOneWidget);
    expect(find.text('그룹 · 2개'), findsOneWidget);
  });
}

/// [LocalFsSource]를 흉내 내는 최소 구현(종류 판정만 필요하다).
class _FakeSource implements LocalFsSource {
  @override
  final String kind;

  _FakeSource(this.kind);

  @override
  Future<List<LocalEntry>> list(String id) async => <LocalEntry>[];

  @override
  String get rootLabel => '테스트';

  @override
  Future<String> readToCache(String id, String name) =>
      throw UnimplementedError();

  @override
  Future<void> rename(String id, bool isDir, String newName) async {}

  @override
  Future<void> delete(String id, bool isDir) async {}

  @override
  @override
  Future<Uint8List?> readRange(String id, int offset, int length) async =>
      null;
  @override
  Future<Uint8List?> thumbBytes(String id, {int size = 400}) async => null;
  @override
  Future<void> move(String id, bool isDir, String destDirId) async {
    throw UnsupportedError('move');
  }

  @override
  Future<void> copy(String id, bool isDir, String destDirId) async {
    throw UnsupportedError('copy');
  }
  Future<String> createDir(String parentId, String name) async => '';

  @override
  Future<List<LocalEntry>> search(String rootId, String query,
          {int limit = 300}) async =>
      <LocalEntry>[];

  @override
  void dispose() {}
}
