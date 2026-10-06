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

  test('그룹 생성 · 폴더 넣기/빼기(루트에서 이동)', () async {
    final AlbumsStore s = AlbumsStore.forKind(CollectionKind.photo);
    await s.addFolder(const AlbumFolder(albumId: 'a', name: 'A'));
    await s.addGroup(AlbumGroup(id: 'g:1', name: '여행'));

    await s.addToGroup('g:1', const AlbumFolder(albumId: 'a', name: 'A'));
    final AlbumGroup g = s.items.whereType<AlbumGroup>().single;
    expect(g.children.map((AlbumFolder f) => f.albumId), <String>['a']);
    // 루트에서는 사라지고 그룹 안에만 남는다(중복 방지).
    expect(s.items.whereType<AlbumFolder>(), isEmpty);
    expect(s.isRegistered('a'), isTrue);

    // 같은 폴더를 다시 넣어도 중복되지 않는다.
    await s.addToGroup('g:1', const AlbumFolder(albumId: 'a', name: 'A'));
    expect(g.children.length, 1);

    await s.removeFromGroup('g:1', 'a');
    expect(g.children, isEmpty);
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

  test('JSON 왕복 · 재시작 후 유지', () async {
    final AlbumsStore s = AlbumsStore.forKind(CollectionKind.photo);
    await s.addFolder(const AlbumFolder(albumId: 'a', name: '카메라'));
    await s.addGroup(AlbumGroup(
      id: 'g:1',
      name: '여행',
      children: <AlbumFolder>[const AlbumFolder(albumId: 'b', name: 'B')],
    ));
    await s.setHidden('c', true);

    // 다음 실행처럼 저장소에서 다시 읽는다.
    await AlbumsStore.init(CollectionKind.photo);
    expect(s.items.map((AlbumNode n) => n.id), <String>['a', 'g:1']);
    final AlbumGroup g = s.items.whereType<AlbumGroup>().single;
    expect(g.name, '여행');
    expect(g.children.single.albumId, 'b');
    expect(s.hiddenAlbumIds, <String>{'c'});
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
