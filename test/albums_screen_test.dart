import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/albums_store.dart';
import 'package:laf_gallery/data/gallery_request.dart';
import 'package:laf_gallery/data/network_store.dart';
import 'package:laf_gallery/data/settings_store.dart';
import 'package:laf_gallery/screens/albums_screen.dart';
import 'package:laf_gallery/screens/home_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SettingsStore.init();
    await NetworkStore.init();
    AlbumsStore.resetForTest(const <AlbumNode>[], const <String>{});
    AlbumsStore.resetForTest(const <AlbumNode>[], const <String>{},
        kind: CollectionKind.book);
  });

  testWidgets('홈의 앨범/라이브러리 타일이 각각의 화면을 연다',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(onOpenInExplorer: (GalleryRequest _) {})),
    );
    await tester.pump();

    expect(find.text('메인갤러리'), findsOneWidget);
    expect(find.text('앨범'), findsOneWidget);
    expect(find.text('라이브러리'), findsOneWidget);

    // 앨범(사진) 화면.
    await tester.tap(find.text('앨범'));
    await tester.pumpAndSettle();
    expect(find.byType(AlbumsScreen), findsOneWidget);
    expect(
      tester.widget<AlbumsScreen>(find.byType(AlbumsScreen)).kind,
      CollectionKind.photo,
    );
    expect(find.text('등록된 앨범이 없습니다'), findsOneWidget);
    // 가운데 + 버튼.
    expect(find.byIcon(Icons.add), findsOneWidget);
  });

  testWidgets('+ 버튼이 폴더 등록/그룹 만들기/모든 폴더 등록을 보여준다',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: AlbumsScreen(kind: CollectionKind.book)),
    );
    await tester.pump();

    expect(find.text('등록된 라이브러리가 없습니다'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    expect(find.text('폴더 등록하기'), findsOneWidget);
    expect(find.text('그룹 만들기'), findsOneWidget);
    expect(find.text('모든 폴더 등록하기'), findsOneWidget);
  });

  testWidgets('그룹을 만들면 폴더처럼 목록에 나타난다', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: AlbumsScreen()),
    );
    await tester.pump();

    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    await tester.tap(find.text('그룹 만들기'));
    await tester.pumpAndSettle();

    // 이름 입력 다이얼로그.
    await tester.enterText(find.byType(TextField), '여행');
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();

    expect(find.text('여행'), findsOneWidget);
    expect(find.text('그룹 · 0개'), findsOneWidget);
    expect(AlbumsStore.instance.items.single, isA<AlbumGroup>());

    // 다시 그리지 않고도 저장소가 늘어난다(재시작 유지).
    expect(AlbumsStore.instance.items.length, 1);
  });

  testWidgets('등록된 폴더를 삭제하면 목록에서 사라진다', (WidgetTester tester) async {
    AlbumsStore.resetForTest(
      const <AlbumNode>[
        AlbumFolder(albumId: 'a1', name: 'Camera'),
      ],
      const <String>{},
    );

    await tester.pumpWidget(
      const MaterialApp(home: AlbumsScreen()),
    );
    await tester.pump();

    expect(find.text('Camera'), findsOneWidget);
    expect(find.text('그룹 · 0개'), findsNothing);

    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();

    expect(find.text('Camera'), findsNothing);
    expect(find.text('등록된 앨범이 없습니다'), findsOneWidget);
    expect(AlbumsStore.instance.items, isEmpty);
  });

  testWidgets('폴더와 그룹이 같은 목록에서 관리된다', (WidgetTester tester) async {
    AlbumsStore.resetForTest(
      <AlbumNode>[
        const AlbumFolder(albumId: 'a1', name: 'Camera'),
        AlbumGroup(
          id: 'g:1',
          name: '여행',
          children: <AlbumFolder>[
            const AlbumFolder(albumId: 'a2', name: '제주'),
          ],
        ),
      ],
      const <String>{},
    );

    await tester.pumpWidget(
      const MaterialApp(home: AlbumsScreen()),
    );
    await tester.pump();

    expect(find.text('Camera'), findsOneWidget);
    expect(find.text('여행'), findsOneWidget);
    expect(find.text('그룹 · 1개'), findsOneWidget);

    // 그룹은 ⋮ 메뉴에 '폴더 추가'가 있고, 폴더에는 없다.
    await tester.tap(find.byType(PopupMenuButton<String>).last);
    await tester.pumpAndSettle();
    expect(find.text('폴더 추가'), findsOneWidget);
    expect(find.text('이름 변경'), findsOneWidget);
  });
}
