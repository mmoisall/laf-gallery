import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/cover_cache.dart';
import 'package:laf_gallery/data/favorites_store.dart';
import 'package:laf_gallery/data/history_store.dart';
import 'package:laf_gallery/data/reading_settings.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/widgets/entry_view.dart';
import 'package:laf_gallery/data/thumb_cache.dart';
import 'package:laf_gallery/screens/book_preview_screen.dart';
import 'package:laf_gallery/screens/favorites_screen.dart';
import 'package:laf_gallery/screens/folder_preview_screen.dart';
import 'package:laf_gallery/screens/reading_mode_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 1x1 투명 PNG(사진·책 페이지 픽스처).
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('laf_fav');
    ReadingSettingsStore.tabletProbeOverride = () => false;
  });

  tearDown(() {
    ReadingSettingsStore.tabletProbeOverride = null;
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } catch (_) {
      // 이미지 디코더가 잡고 있으면 실패할 수 있다.
    }
  });

  /// 저장값을 심고 저장소들을 초기화한다(즐겨찾기 탭은 단독 저장소를 읽는다).
  Future<void> seed(List<FavoriteEntry> entries) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'fsMode': 'direct',
      'favEntries': <String>[
        for (final FavoriteEntry e in entries) jsonEncode(e.toJson()),
      ],
    });
    await SettingsStore.init();
    SettingsStore.instance.setFsSource('direct');
    await ReadingSettingsStore.init();
    await HistoryStore.init();
    await FavoritesStore.init();
  }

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

  /// 사진을 담은 폴더를 만든다(폴더 썸네일·폴더 미리보기용).
  String writePhotoFolder({int count = 4}) {
    final Directory folder =
        Directory(p('clips'))..createSync(recursive: true);
    for (int i = 1; i <= count; i++) {
      File('${folder.path}${Platform.pathSeparator}p$i.png')
          .writeAsBytesSync(_png);
    }
    return folder.path;
  }

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1000, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: FavoritesScreen()));
    await tester.pump();
  }

  /// 실제 파일 IO(썸네일·폴더 목록)가 끝날 때까지 프레임을 돌린다.
  Future<void> settle(WidgetTester tester) async {
    for (int i = 0; i < 25; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    // 미리보기 라우트 전환 애니메이션을 끝낸다.
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// [a]가 [b]보다 목록에서 앞에 있는가(같은 줄이면 가로 위치로 판단).
  bool checkBefore(WidgetTester tester, String a, String b) {
    final Offset pa = tester.getTopLeft(find.text(a));
    final Offset pb = tester.getTopLeft(find.text(b));
    return pa.dy < pb.dy || (pa.dy == pb.dy && pa.dx < pb.dx);
  }

  /// 스낵바 타이머를 정리한다.
  Future<void> drainSnackBars(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  }

  testWidgets('북마크 썸네일은 담긴 폴더의 그 순번 항목 그림을 쓴다', (WidgetTester tester) async {
    final String folder = writePhotoFolder(count: 3);
    await seed(<FavoriteEntry>[
      FavoriteEntry.bookmark(
        path: folder,
        name: 'p2.png',
        index: 1,
        location: dir.path,
      ),
    ]);
    await pump(tester);
    await settle(tester);

    final FileThumb thumb = tester.widget<FileThumb>(
      find.byType(FileThumb).first,
    );
    expect(thumb.path, '$folder${Platform.pathSeparator}p2.png');
  });

  testWidgets('책 페이지 북마크에는 페이지 번호가 붙는다', (WidgetTester tester) async {
    final File book = writeZip('comic.cbz', 4);
    await seed(<FavoriteEntry>[
      FavoriteEntry.bookmark(
        path: book.path,
        name: 'comic.cbz 3페이지',
        index: 2,
        location: dir.path,
      ),
    ]);
    await pump(tester);
    await settle(tester);

    // 표지를 못 그려 아이콘으로 대체돼도 페이지 번호는 보인다.
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('섹션 헤더에 개수가 뜨고, 썸네일을 못 그리면 종류 아이콘', (WidgetTester tester) async {
    await seed(<FavoriteEntry>[
      FavoriteEntry.shortcut(
        path: p('no-folder'),
        name: '없는 폴더',
        isFolder: true,
        location: dir.path,
      ),
      FavoriteEntry.shortcut(
        path: p('none.cbz'),
        name: 'none.cbz',
        isFolder: false,
        location: dir.path,
      ),
      FavoriteEntry.bookmark(
        path: '${dir.path}${Platform.pathSeparator}none2.cbz',
        name: 'none2.cbz 3페이지',
        index: 2,
        location: dir.path,
      ),
    ]);
    await pump(tester);
    await settle(tester);

    // 섹션별 개수.
    expect(find.text('바로가기'), findsOneWidget);
    expect(find.text('2개'), findsOneWidget);
    expect(find.text('북마크'), findsOneWidget);
    expect(find.text('1개'), findsOneWidget);

    // 바로가기는 종류를, 북마크는 위치를 부제로 보여 준다.
    // 바로가기는 아이콘/확장자 배지로 구분되므로 이름 아래 부제를 쓰지 않는다.
    expect(find.text('폴더'), findsNothing);
    expect(find.text('CBZ'), findsNothing, reason: '바로가기 부제는 쓰지 않는다');
    expect(find.text('none2.cbz'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);

    // 표지를 못 얻으면 조용히 아이콘.
    expect(find.byIcon(Icons.folder), findsOneWidget);
    expect(find.byIcon(Icons.menu_book_outlined), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('한 섹션이 비면 그 자리에 안내 문구', (WidgetTester tester) async {
    writePhotoFolder();
    await seed(<FavoriteEntry>[
      FavoriteEntry.shortcut(
        path: p('clips'),
        name: '클립',
        isFolder: true,
        location: dir.path,
      ),
    ]);
    await pump(tester);
    await settle(tester);

    expect(find.text('1개'), findsOneWidget);
    expect(find.text('0개'), findsWidgets);
    expect(find.text('북마크한 페이지가 없습니다'), findsOneWidget);
    expect(find.textContaining('책 갤러리'), findsOneWidget);
  });

  testWidgets('폴더 바로가기를 누르면 폴더 미리보기가 뜬다', (WidgetTester tester) async {
    final String folder = writePhotoFolder();
    await seed(<FavoriteEntry>[
      FavoriteEntry.shortcut(
        path: folder,
        name: '클립',
        isFolder: true,
        location: dir.path,
      ),
    ]);
    await pump(tester);
    await settle(tester);

    await tester.tap(find.text('클립'));
    await tester.pump();
    await settle(tester);

    expect(find.byType(FolderPreviewScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('북마크(책 페이지)를 누르면 히스토리처럼 책 미리보기가 그 페이지로 뜬다',
      (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 5);
    await seed(<FavoriteEntry>[
      FavoriteEntry.bookmark(
        path: book.path,
        name: 'book.cbz 3페이지',
        index: 2,
        location: dir.path,
      ),
    ]);
    await pump(tester);
    await settle(tester);

    await tester.tap(find.text('book.cbz'));
    await tester.pump();
    await settle(tester);

    // 히스토리와 같은 흐름: 책 미리보기가 담아 둔 페이지(3페이지 = index 2)로 뜬다.
    expect(find.byType(BookPreviewScreen), findsOneWidget);
    final BookPreviewScreen preview = tester.widget<BookPreviewScreen>(
      find.byType(BookPreviewScreen),
    );
    expect(preview.startPage, 2);
    expect(find.byType(ReadingModeScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('북마크(폴더 안 미디어)를 누르면 히스토리처럼 폴더 미리보기가 뜬다',
      (WidgetTester tester) async {
    final String folder = writePhotoFolder(count: 4);
    await seed(<FavoriteEntry>[
      FavoriteEntry.bookmark(
        path: folder,
        name: 'p2.png',
        index: 1,
        location: dir.path,
      ),
    ]);
    await pump(tester);
    await settle(tester);

    // 제목은 담긴 폴더 이름, 부제는 '현재/전체 - 진행률'.
    expect(find.text('clips'), findsOneWidget);
    expect(find.text('2/4 - 50%'), findsOneWidget);

    await tester.tap(find.text('clips'));
    await tester.pump();
    await settle(tester);

    // 히스토리와 같은 흐름: 리딩모드가 아니라 폴더 미리보기가 뜨고,
    // 담아 둔 항목(p2.png)이 가운데로 잡힌다.
    expect(find.byType(FolderPreviewScreen), findsOneWidget);
    expect(find.byType(ReadingModeScreen), findsNothing);
    final FolderPreviewScreen preview = tester.widget<FolderPreviewScreen>(
      find.byType(FolderPreviewScreen),
    );
    expect(preview.path, folder);
    expect(preview.focusPath, contains('p2.png'));
  });

  testWidgets('북마크 부제는 현재/전체 페이지로 보인다', (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 5);
    await seed(<FavoriteEntry>[
      FavoriteEntry.bookmark(
        path: book.path,
        name: 'book.cbz 3페이지',
        index: 2,
        location: dir.path,
      ),
    ]);
    // 읽던 위치(전체 5페이지)를 기록해 두면 부제가 3/5가 된다.
    HistoryStore.instance.record(
      id: book.path,
      name: 'book.cbz',
      kind: HistoryKind.book,
      pageCount: 5,
      lastPage: 3,
    );
    await pump(tester);
    await settle(tester);

    expect(find.text('book.cbz'), findsOneWidget);
    expect(find.text('3/5 - 60%'), findsOneWidget);
  });

  testWidgets('북마크 타일은 갤모드처럼 책 비율로 엇갈리고, 부제에 퍼센트가 붙는다',
      (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 81);
    await seed(<FavoriteEntry>[
      FavoriteEntry.bookmark(
        path: book.path,
        name: 'book.cbz 12페이지',
        index: 11,
        location: dir.path,
      ),
    ]);
    HistoryStore.instance.record(
      id: book.path,
      name: 'book.cbz',
      kind: HistoryKind.book,
      pageCount: 81,
      lastPage: 12,
    );
    SettingsStore.instance.setEntryViewMode(EntryViewMode.staggered);
    SettingsStore.instance.setEntryStaggerKind(StaggerKind.vertical);
    await pump(tester);
    await settle(tester);

    // 12/81 · 15%
    expect(find.text('12/81 - 15%'), findsOneWidget);

    // 책 타일은 세로로 길다(갤모드의 책 타일과 같은 1.45 비율).
    final Rect tile = tester.getRect(
      find.byKey(ValueKey<String>('${book.path}#11')),
    );
    expect(tile.height, greaterThan(tile.width));
  });

  testWidgets('그룹을 만들면 그룹 섹션에 나타나고, 누르면 그 그룹 북마크만 보인다',
      (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 3);
    await seed(<FavoriteEntry>[
      FavoriteEntry.shortcut(
        path: book.path,
        name: 'book.cbz',
        isFolder: false,
        location: dir.path,
      ),
    ]);
    await pump(tester);
    await settle(tester);

    // 그룹 섹션이 바로가기와 북마크 사이에 있고, 처음엔 비어 있다.
    expect(find.text('그룹'), findsOneWidget);
    expect(find.text('아직 그룹이 없습니다'), findsOneWidget);

    // 툴바 ＋ 로 그룹 만들기.
    await tester.tap(find.byKey(const Key('fav_group_add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '야간');
    await tester.tap(find.widgetWithText(FilledButton, '저장'));
    await tester.pumpAndSettle();
    expect(find.text('야간'), findsOneWidget);
    expect(find.text('아직 그룹이 없습니다'), findsNothing);
    expect(FavoritesStore.instance.groups.single.name, '야간');
  });

  testWidgets('그룹을 고르면 그 그룹 북마크만 보인다', (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 3);
    final FavoriteEntry grouped = FavoriteEntry.bookmark(
      path: book.path,
      name: 'book.cbz 2페이지',
      index: 1,
      location: dir.path,
      groupId: 'g1',
    );
    await seed(<FavoriteEntry>[
      FavoriteEntry.shortcut(
        path: book.path,
        name: 'book.cbz',
        isFolder: false,
        location: dir.path,
      ),
      grouped,
    ]);
    FavoritesStore.instance.addGroup('야간');
    FavoritesStore.instance.setEntryGroup(grouped.id, FavoritesStore.instance.groups.single.id);
    await pump(tester);
    await settle(tester);

    // 그룹 개수 1, 누르면 그 북마크만 남고 바로가기는 숨는다.
    await tester.tap(find.text('야간'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(find.text('book.cbz'), findsOneWidget);
    expect(find.text('바로가기'), findsNothing);

    // 저장소에 그룹/소속이 남는다.
    await FavoritesStore.init();
    expect(FavoritesStore.instance.groups.single.name, '야간');
    expect(
      FavoritesStore.instance.entries
          .firstWhere((FavoriteEntry e) => e.kind == FavoriteKind.bookmark)
          .groupId,
      FavoritesStore.instance.groups.single.id,
    );
  });

  testWidgets('선택모드 더보기 메뉴에서 즐겨찾기에서 제거', (WidgetTester tester) async {
    writePhotoFolder();
    await seed(<FavoriteEntry>[
      FavoriteEntry.shortcut(
        path: p('clips'),
        name: '클립',
        isFolder: true,
        location: dir.path,
      ),
    ]);
    await pump(tester);
    await settle(tester);

    // 그리드에서는 길게 누르기가 선택모드로 들어가고, 같은 기능이 더보기 메뉴에 있다.
    await tester.longPress(find.text('클립'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('fav_actions')));
    await tester.pumpAndSettle();

    expect(find.text('미리보기로 열기'), findsOneWidget);
    expect(find.text('갤모드로 열기'), findsOneWidget);
    expect(find.text('홈 화면에 바로가기'), findsOneWidget);
    expect(find.text('즐겨찾기에서 제거'), findsOneWidget);

    await tester.tap(find.text('즐겨찾기에서 제거'));
    await tester.pumpAndSettle();
    await drainSnackBars(tester);

    expect(FavoritesStore.instance.entries, isEmpty);
    expect(find.text('즐겨찾기가 비어 있습니다'), findsOneWidget);
  });

  testWidgets('자세히 목록의 ⋮ 메뉴에도 같은 동작이 있다', (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 5);
    await seed(<FavoriteEntry>[
      FavoriteEntry.bookmark(
        path: book.path,
        name: 'book.cbz 2페이지',
        index: 1,
        location: dir.path,
      ),
    ]);
    SettingsStore.instance.setEntryViewMode(EntryViewMode.detail);
    await pump(tester);
    await settle(tester);

    expect(find.byIcon(Icons.more_vert), findsOneWidget);
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();

    expect(find.text('리딩모드로 열기'), findsOneWidget);
    expect(find.text('갤모드로 그 위치 열기'), findsOneWidget);
    expect(find.text('즐겨찾기에서 제거'), findsOneWidget);
  });

  testWidgets('전체 비우기는 확인 대화상자를 거친다', (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 5);
    await seed(<FavoriteEntry>[
      FavoriteEntry.shortcut(
        path: book.path,
        name: 'book.cbz',
        isFolder: false,
        location: dir.path,
      ),
      FavoriteEntry.bookmark(
        path: book.path,
        name: 'book.cbz 2페이지',
        index: 1,
        location: dir.path,
      ),
    ]);
    await pump(tester);
    await settle(tester);

    await tester.tap(find.byIcon(Icons.delete_sweep_outlined));
    await tester.pumpAndSettle();
    expect(find.text('즐겨찾기 비우기'), findsOneWidget);

    // 취소하면 그대로 남는다.
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(FavoritesStore.instance.entries, hasLength(2));

    await tester.tap(find.byIcon(Icons.delete_sweep_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('비우기'));
    await tester.pumpAndSettle();
    await drainSnackBars(tester);

    expect(FavoritesStore.instance.entries, isEmpty);
    expect(find.text('즐겨찾기가 비어 있습니다'), findsOneWidget);
  });

  testWidgets('툴바 검색은 이름으로 걸러낸다', (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 3);
    await seed(<FavoriteEntry>[
      FavoriteEntry.shortcut(
        path: book.path,
        name: 'book.cbz',
        isFolder: false,
        location: dir.path,
      ),
      FavoriteEntry.bookmark(
        path: book.path,
        name: 'book.cbz 2페이지',
        index: 1,
        location: dir.path,
      ),
    ]);
    await pump(tester);
    await settle(tester);
    expect(find.text('총 2개'), findsOneWidget);

    await tester.tap(find.byKey(const Key('fav_search_toggle')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('fav_search')), '2페이지');
    await tester.pump();

    expect(find.text('총 1개'), findsOneWidget);
    expect(find.text('북마크한 페이지가 없습니다'), findsNothing);
  });

  testWidgets('툴바 필터로 북마크만 볼 수 있다', (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 3);
    await seed(<FavoriteEntry>[
      FavoriteEntry.shortcut(
        path: book.path,
        name: 'book.cbz',
        isFolder: false,
        location: dir.path,
      ),
      FavoriteEntry.bookmark(
        path: book.path,
        name: 'book.cbz 2페이지',
        index: 1,
        location: dir.path,
      ),
    ]);
    await pump(tester);
    await settle(tester);
    expect(find.text('바로가기'), findsOneWidget);

    await tester.tap(find.byKey(const Key('fav_filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('북마크').last);
    await tester.pumpAndSettle();

    // 바로가기 섹션이 사라지고 북마크만 남는다.
    expect(find.text('바로가기'), findsNothing);
    expect(find.text('book.cbz'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('총 1개'), findsOneWidget);
  });

  testWidgets('툴바 정렬을 이름 순으로 바꾸면 순서가 바뀐다', (WidgetTester tester) async {
    await seed(<FavoriteEntry>[
      FavoriteEntry.shortcut(
        path: p('b-folder'),
        name: 'beta',
        isFolder: true,
        location: dir.path,
      ),
      FavoriteEntry.shortcut(
        path: p('a-folder'),
        name: 'alpha',
        isFolder: true,
        location: dir.path,
      ),
    ]);
    await pump(tester);
    await settle(tester);
    // 저장(추가) 순서는 beta → alpha.
    expect(checkBefore(tester, 'beta', 'alpha'), isTrue);

    await tester.tap(find.byKey(const Key('fav_sort')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('이름 순').last);
    await tester.pumpAndSettle();

    expect(checkBefore(tester, 'alpha', 'beta'), isTrue);
  });

  testWidgets('선택 모드에서 여러 항목을 즐겨찾기에서 제거한다', (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 3);
    await seed(<FavoriteEntry>[
      FavoriteEntry.shortcut(
        path: book.path,
        name: 'book.cbz',
        isFolder: false,
        location: dir.path,
      ),
      FavoriteEntry.bookmark(
        path: book.path,
        name: 'book.cbz 2페이지',
        index: 1,
        location: dir.path,
      ),
    ]);
    await pump(tester);
    await settle(tester);

    await tester.longPress(find.text('book.cbz').first);
    await tester.pump();
    expect(find.text('1개 선택'), findsOneWidget);

    await tester.tap(find.byKey(const Key('fav_select_all')));
    await tester.pump();
    expect(find.text('2개 선택'), findsOneWidget);

    await tester.tap(find.byKey(const Key('fav_remove_selected')));
    await tester.pumpAndSettle();
    await drainSnackBars(tester);

    expect(FavoritesStore.instance.entries, isEmpty);
    expect(find.text('즐겨찾기가 비어 있습니다'), findsOneWidget);
  });

  testWidgets('선택한 항목들을 리딩모드로 한 번에 연다', (WidgetTester tester) async {
    final File book = writeZip('book.cbz', 3);
    await seed(<FavoriteEntry>[
      FavoriteEntry.shortcut(
        path: book.path,
        name: 'book.cbz',
        isFolder: false,
        location: dir.path,
      ),
      FavoriteEntry.bookmark(
        path: book.path,
        name: 'book.cbz 2페이지',
        index: 1,
        location: dir.path,
      ),
    ]);
    await pump(tester);
    await settle(tester);

    // 하단바의 선택 버튼은 없어졌다: 길게 눌러 선택모드로 들어간다.
    await tester.longPress(find.text('book.cbz').first);
    await tester.pump();
    await tester.tap(find.byKey(const Key('fav_select_all')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('fav_open_selected')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final ReadingModeScreen reader = tester.widget<ReadingModeScreen>(
      find.byType(ReadingModeScreen),
    );
    expect(reader.items.length, 2);
    expect(reader.items.first.name, 'book.cbz');
  });

  testWidgets('툴바 보기 방식 메뉴로 엇갈림 배치를 고른다', (WidgetTester tester) async {
    writePhotoFolder();
    await seed(<FavoriteEntry>[
      FavoriteEntry.shortcut(
        path: p('clips'),
        name: '클립',
        isFolder: true,
        location: dir.path,
      ),
    ]);
    await pump(tester);
    await settle(tester);

    await tester.tap(find.byTooltip('보기 방식'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('엇갈림 가로').last);
    await tester.pumpAndSettle();

    expect(SettingsStore.instance.entryViewMode, EntryViewMode.staggered);
    expect(SettingsStore.instance.entryStaggerKind, StaggerKind.horizontal);
  });

  testWidgets('비었으면 무엇을 하면 채워지는지 안내한다', (WidgetTester tester) async {
    await seed(<FavoriteEntry>[]);
    await pump(tester);

    expect(find.text('즐겨찾기가 비어 있습니다'), findsOneWidget);
    expect(find.textContaining('★'), findsOneWidget);
    // 항목이 없으면 툴바만 남고 항목 메뉴는 없다.
    expect(find.byIcon(Icons.more_vert), findsNothing);
    expect(find.text('총 0개'), findsOneWidget);
  });
}
