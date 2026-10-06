import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/albums_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    AlbumsStore.resetForTest(<AlbumNode>[], <String>{});
    AlbumsStore.resetForTest(<AlbumNode>[], <String>{}, kind: CollectionKind.book);
  });

  test('폴더 등록 · 중복 무시 · 삭제', () async {
    final AlbumsStore s = AlbumsStore.forKind(CollectionKind.photo);
    await s.addFolder(const AlbumFolder(albumId: 'a', name: '카메라'));
    await s.addFolder(const AlbumFolder(albumId: 'a', name: '카메라(중복)'));
    await s.addFolder(const AlbumFolder(albumId: 'b', name: '스크린샷'));

    expect(s.items.length, 2);
    expect(s.isRegistered('a'), isTrue);
    expect((s.items.first as AlbumFolder).name, '카메라');

    await s.remove('a');
    expect(s.isRegistered('a'), isFalse);
    expect(s.items.length, 1);
  });

  test('일괄 등록은 중복을 건너뛴다', () async {
    final AlbumsStore s = AlbumsStore.forKind(CollectionKind.photo);
    await s.addFolder(const AlbumFolder(albumId: 'a', name: 'A'));
    await s.addFolders(const <AlbumFolder>[
      AlbumFolder(albumId: 'a', name: 'A'),
      AlbumFolder(albumId: 'b', name: 'B'),
      AlbumFolder(albumId: 'c', name: 'C'),
    ]);
    expect(s.items.map((AlbumNode n) => n.id), <String>['a', 'b', 'c']);
  });

  test('그룹에 새 폴더 넣기 · moveTo로 옮기기 · 빼기', () async {
    final AlbumsStore s = AlbumsStore.forKind(CollectionKind.photo);
    await s.addFolder(const AlbumFolder(albumId: 'a', name: 'A'));
    await s.addGroup(AlbumGroup(id: 'g:1', name: '여행'));

    // 새 폴더는 그룹에 바로 들어간다.
    await s.addToGroup('g:1', const AlbumFolder(albumId: 'b', name: 'B'));
    final AlbumGroup g = s.items.whereType<AlbumGroup>().single;
    expect(g.children.map((AlbumNode n) => n.id), <String>['b']);
    expect(s.isRegistered('b'), isTrue);

    // 같은 id를 다시 넣어도 중복되지 않는다.
    await s.addToGroup('g:1', const AlbumFolder(albumId: 'b', name: 'B'));
    expect(g.children.length, 1);

    // 이미 루트에 있는 폴더는 addToGroup이 아니라 moveTo로 옮긴다.
    await s.moveTo('a', 'g:1');
    expect(g.children.map((AlbumNode n) => n.id), <String>['b', 'a']);
    expect(s.items.whereType<AlbumFolder>(), isEmpty);
    expect(s.isRegistered('a'), isTrue);

    // 루트로 되돌리기.
    await s.moveTo('a', null);
    expect(s.items.whereType<AlbumFolder>().map((AlbumFolder f) => f.albumId),
        <String>['a']);

    await s.removeFromGroup('g:1', 'b');
    expect(g.children, isEmpty);
  });

  test('하위 그룹 생성 · 중첩 등록(트리 조회)', () async {
    final AlbumsStore s = AlbumsStore.forKind(CollectionKind.photo);
    final String? g1 = await s.createGroup(name: '여행');
    expect(g1, isNotNull);
    final String? g2 = await s.createGroup(parentId: g1, name: '제주');
    expect(g2, isNotNull);
    await s.addToGroup(g2!, const AlbumFolder(albumId: 'a', name: 'A'));

    expect(s.groupById(g1!)!.name, '여행');
    expect(s.groupById(g2)!.name, '제주');
    expect(s.depthOfGroup(g1), 0);
    expect(s.depthOfGroup(g2), 1);
    expect(s.childrenOfGroup(g1).map((AlbumNode n) => n.id), <String>[g2]);
    expect(
      s.childrenOfGroup(g2)
          .whereType<AlbumFolder>()
          .map((AlbumFolder f) => f.albumId),
      <String>['a'],
    );
    expect(s.isRegistered('a'), isTrue);
    expect(s.nodeById('a'), isA<AlbumFolder>());
  });

  test('중첩 이름 변경 · 삭제(재귀)', () async {
    final AlbumsStore s = AlbumsStore.forKind(CollectionKind.photo);
    final String g1 = (await s.createGroup(name: 'G1'))!;
    final String g2 = (await s.createGroup(parentId: g1, name: 'G2'))!;
    await s.addToGroup(g2, const AlbumFolder(albumId: 'a', name: 'A'));

    await s.rename(g2, 'G2b');
    expect(s.groupById(g2)!.name, 'G2b');
    await s.rename('a', 'A2');
    expect((s.nodeById('a')! as AlbumFolder).name, 'A2');

    await s.remove(g1);
    expect(s.groupById(g1), isNull);
    expect(s.groupById(g2), isNull);
    expect(s.isRegistered('a'), isFalse);
  });

  test('순환 방지: 자기 자신/자기 하위로는 못 옮긴다', () async {
    final AlbumsStore s = AlbumsStore.forKind(CollectionKind.photo);
    final String g1 = (await s.createGroup(name: 'G1'))!;
    final String g2 = (await s.createGroup(parentId: g1, name: 'G2'))!;

    // g1을 자기 하위(g2)로 옮기려는 시도는 무시된다.
    await s.moveTo(g1, g2);
    expect(s.depthOfGroup(g1), 0);
    expect(s.groupById(g2)!.children.any((AlbumNode n) => n.id == g1), isFalse);

    // 자기 자신으로도 무시.
    await s.moveTo(g1, g1);
    expect(s.depthOfGroup(g1), 0);

    // 이미 트리에 있는 id를 addToGroup으로 넣으려 해도 무시(중복 방지).
    await s.addToGroup(g2, s.groupById(g1)!);
    expect(s.groupById(g2)!.children, isEmpty);
  });

  test('숨김 설정/해제', () async {
    final AlbumsStore s = AlbumsStore.forKind(CollectionKind.photo);
    await s.setHidden('x', true);
    await s.setHidden('y', true);
    expect(s.hiddenAlbumIds, <String>{'x', 'y'});
    await s.setHidden('x', false);
    expect(s.hiddenAlbumIds, <String>{'y'});
  });

  test('이름 변경(루트 폴더 · 그룹)', () async {
    final AlbumsStore s = AlbumsStore.forKind(CollectionKind.photo);
    await s.addFolder(const AlbumFolder(albumId: 'a', name: 'A'));
    await s.addGroup(AlbumGroup(id: 'g:1', name: 'G'));
    await s.rename('a', 'A2');
    await s.rename('g:1', 'G2');
    expect(s.items.first.name, 'A2');
    expect(s.items.whereType<AlbumGroup>().single.name, 'G2');
  });

  test('JSON 왕복(중첩) · 재시작 후 유지', () async {
    final AlbumsStore s = AlbumsStore.forKind(CollectionKind.photo);
    await s.addFolder(const AlbumFolder(albumId: 'a', name: '카메라'));
    final String g1 = (await s.createGroup(name: '여행'))!;
    final String g2 = (await s.createGroup(parentId: g1, name: '제주'))!;
    await s.addToGroup(g2, const AlbumFolder(albumId: 'b', name: 'B'));
    await s.setHidden('c', true);

    // 다음 실행처럼 저장소에서 다시 읽는다.
    await AlbumsStore.init(CollectionKind.photo);
    expect(s.items.map((AlbumNode n) => n.id), <String>['a', g1]);
    final AlbumGroup g1b = s.groupById(g1)!;
    expect(g1b.name, '여행');
    final AlbumGroup g2b = s.groupById(g2)!;
    expect(g2b.name, '제주');
    expect((g2b.children.single as AlbumFolder).albumId, 'b');
    expect(s.hiddenAlbumIds, <String>{'c'});
  });

  test('예전 평면 JSON(1단계)도 그대로 읽힌다', () {
    final AlbumsStore s = AlbumsStore.forKind(CollectionKind.photo);
    s.loadForTest(
      '{"items":[{"t":"f","id":"a","name":"A"},'
      '{"t":"g","id":"g:1","name":"G","children":[{"id":"x","name":"X"}]}],'
      '"hidden":[]}',
    );
    expect(s.isRegistered('a'), isTrue);
    final AlbumGroup g = s.groupById('g:1')!;
    expect((g.children.single as AlbumFolder).albumId, 'x');
    expect(s.isRegistered('x'), isTrue);
  });

  test('종류별로 저장 키가 분리된다', () async {
    final AlbumsStore photo = AlbumsStore.forKind(CollectionKind.photo);
    final AlbumsStore book = AlbumsStore.forKind(CollectionKind.book);
    await photo.addFolder(const AlbumFolder(albumId: 'p', name: 'P'));
    await book.addFolder(const AlbumFolder(albumId: 'b', name: 'B'));

    await AlbumsStore.init(CollectionKind.photo);
    await AlbumsStore.init(CollectionKind.book);
    expect(photo.items.map((AlbumNode n) => n.id), <String>['p']);
    expect(book.items.map((AlbumNode n) => n.id), <String>['b']);
  });

  test('잘못된 JSON은 조용히 무시한다', () {
    final AlbumsStore s = AlbumsStore.forKind(CollectionKind.photo);
    s.loadForTest('not json');
    expect(s.items, isEmpty);
    expect(s.hiddenAlbumIds, isEmpty);
    s.loadForTest('{"items":[{"t":"f","id":"a","name":"A"}],"hidden":["a"]}');
    expect(s.items.single.id, 'a');
    expect(s.hiddenAlbumIds, <String>{'a'});
  });
}