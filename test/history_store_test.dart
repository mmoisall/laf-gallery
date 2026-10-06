import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/history_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('record: 추가·중복 갱신·최신순', () async {
    await HistoryStore.init();
    final HistoryStore s = HistoryStore.instance;
    s.record(id: 'a', name: 'A', kind: HistoryKind.image);
    s.record(id: 'b', name: 'B', kind: HistoryKind.folder);
    expect(s.entries.map((HistoryEntry e) => e.id).toList(), <String>['b', 'a']);

    // 같은 id면 맨 앞으로 올리고 값/종류를 갱신한다(중복 없음).
    s.record(
      id: 'a',
      name: 'A2',
      kind: HistoryKind.book,
      pageCount: 10,
      lastPage: 3,
    );
    expect(s.entries.length, 2);
    expect(s.entries.first.id, 'a');
    expect(s.entries.first.name, 'A2');
    expect(s.entries.first.kind, HistoryKind.book);
    expect(s.entries.first.pageCount, 10);
    expect(s.entries.first.lastPage, 3);
  });

  test('progress: 0 / 부분 / 가득 / 클램프', () async {
    await HistoryStore.init();
    final HistoryStore s = HistoryStore.instance;
    s.record(id: 'x', name: 'x', kind: HistoryKind.book, lastPage: 5);
    expect(s.entries.first.progress, 0); // pageCount 0 = 모름
    s.record(
        id: 'y', name: 'y', kind: HistoryKind.book, pageCount: 240, lastPage: 12);
    expect(s.entries.first.progress, closeTo(12 / 240, 1e-9));
    s.record(
        id: 'z', name: 'z', kind: HistoryKind.book, pageCount: 10, lastPage: 10);
    expect(s.entries.first.progress, 1.0);
    s.record(
        id: 'w', name: 'w', kind: HistoryKind.book, pageCount: 10, lastPage: 40);
    expect(s.entries.first.progress, 1.0); // 0..1로 자른다
  });

  test('JSON 왕복: kind/pageCount/lastPage/thumb', () async {
    await HistoryStore.init();
    HistoryStore.instance.record(
      id: '/a/book.cbz',
      name: 'book.cbz',
      kind: HistoryKind.book,
      location: '/a',
      pageCount: 100,
      lastPage: 25,
      thumb: '/t/x.png',
    );
    await pumpEventQueue();

    // 다음 실행처럼 디스크에서 다시 읽는다.
    await HistoryStore.init();
    final HistoryEntry e = HistoryStore.instance.entries.single;
    expect(e.id, '/a/book.cbz');
    expect(e.kind, HistoryKind.book);
    expect(e.location, '/a');
    expect(e.pageCount, 100);
    expect(e.lastPage, 25);
    expect(e.thumb, '/t/x.png');
    expect(e.progress, closeTo(0.25, 1e-9));
  });

  test('예전 JSON(새 필드 없음)을 관대하게 읽는다', () async {
    final String legacy = jsonEncode(<String, Object?>{
      'id': '/old/file.pdf',
      'name': 'old.pdf',
      'folder': false,
      'loc': '/old',
      'p': 0.5,
      't': 1000,
    });
    SharedPreferences.setMockInitialValues(<String, Object>{
      'historyEntries': <String>[legacy],
    });
    await HistoryStore.init();
    final HistoryEntry e = HistoryStore.instance.entries.single;
    expect(e.id, '/old/file.pdf');
    expect(e.kind, HistoryKind.other);
    expect(e.pageCount, 0);
    expect(e.lastPage, 0);
    expect(e.progress, 0);
    expect(e.location, '/old');
  });

  test('예전 folder JSON은 folder 종류로 읽는다', () async {
    final String legacy = jsonEncode(<String, Object?>{
      'id': '/old/dir',
      'name': 'dir',
      'folder': true,
      'loc': '/old',
      't': 2000,
    });
    SharedPreferences.setMockInitialValues(<String, Object>{
      'historyEntries': <String>[legacy],
    });
    await HistoryStore.init();
    final HistoryEntry e = HistoryStore.instance.entries.single;
    expect(e.kind, HistoryKind.folder);
    expect(e.isFolder, isTrue);
  });

  test('updateProgress / remove / clear', () async {
    await HistoryStore.init();
    final HistoryStore s = HistoryStore.instance;
    s.record(id: 'a', name: 'a', kind: HistoryKind.book);
    s.updateProgress(id: 'a', pageCount: 50, lastPage: 5, thumb: '/t.png');
    expect(s.entries.single.pageCount, 50);
    expect(s.entries.single.lastPage, 5);
    expect(s.entries.single.thumb, '/t.png');
    s.updateProgress(id: '없는 id', lastPage: 9); // 기록이 없으면 무시
    expect(s.entries.length, 1);

    s.remove('a');
    expect(s.entries, isEmpty);

    s.record(id: 'b', name: 'b', kind: HistoryKind.image);
    s.clear();
    expect(s.entries, isEmpty);
  });

  test('최대 보관 개수(200)를 넘지 않는다', () async {
    await HistoryStore.init();
    final HistoryStore s = HistoryStore.instance;
    for (int i = 0; i < 210; i++) {
      s.record(id: 'i$i', name: 'n$i', kind: HistoryKind.image);
    }
    expect(s.entries.length, 200);
    expect(s.entries.first.id, 'i209');
  });
}
