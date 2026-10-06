import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/local_fs.dart';
import 'package:laf_gallery/data/local_sort.dart';

LocalEntry _f(String name, {int size = 0}) =>
    LocalEntry(name: name, id: name, isDir: false, size: size);

LocalEntry _d(String name) =>
    LocalEntry(name: name, id: name, isDir: true);

void main() {
  test('folders stay first and name sort is case-insensitive', () {
    final List<LocalEntry> list = <LocalEntry>[
      _f('b.txt'),
      _d('Zeta'),
      _f('A.txt'),
      _d('alpha'),
    ];
    final List<LocalEntry> sorted =
        sortEntries(list, by: LocalSortBy.name, asc: true);
    expect(sorted.map((LocalEntry e) => e.name).toList(),
        <String>['alpha', 'Zeta', 'A.txt', 'b.txt']);

    final List<LocalEntry> desc =
        sortEntries(list, by: LocalSortBy.name, asc: false);
    expect(desc.map((LocalEntry e) => e.name).toList(),
        <String>['Zeta', 'alpha', 'b.txt', 'A.txt']);
  });

  test('size sort orders files by size and keeps folders first', () {
    final List<LocalEntry> list = <LocalEntry>[
      _f('small', size: 10),
      _f('big', size: 900),
      _d('dir'),
      _f('mid', size: 100),
    ];
    final List<LocalEntry> sorted =
        sortEntries(list, by: LocalSortBy.size, asc: true);
    expect(sorted.first.isDir, isTrue);
    expect(sorted.skip(1).map((LocalEntry e) => e.name).toList(),
        <String>['small', 'mid', 'big']);
  });

  test('type sort groups by extension', () {
    final List<LocalEntry> list = <LocalEntry>[
      _f('c.png'),
      _f('a.zip'),
      _f('b.jpg'),
      _f('d.PNG'),
    ];
    final List<LocalEntry> sorted =
        sortEntries(list, by: LocalSortBy.type, asc: true);
    expect(sorted.map((LocalEntry e) => e.name).toList(),
        <String>['b.jpg', 'c.png', 'd.PNG', 'a.zip']);
  });

  test('foldersFirst=false면 폴더와 파일을 섞어 기준대로만 정렬한다', () {
    final List<LocalEntry> list = <LocalEntry>[
      _f('b.txt'),
      _d('Mdir'),
      _f('A.txt'),
      _d('adir'),
    ];
    final List<LocalEntry> sorted = sortEntries(
      list,
      by: LocalSortBy.name,
      asc: true,
      foldersFirst: false,
    );
    expect(sorted.map((LocalEntry e) => e.name).toList(),
        <String>['A.txt', 'adir', 'b.txt', 'Mdir']);
    // 기준 값이 같으면 그때만 폴더를 먼저 둔다.
    final List<LocalEntry> same = sortEntries(
      <LocalEntry>[_f('x'), _d('x')],
      by: LocalSortBy.name,
      asc: true,
      foldersFirst: false,
    );
    expect(same.first.isDir, isTrue);
  });

  test('date 정렬은 수정 시각을 쓰고 시각이 없으면 0으로 본다', () {
    final List<LocalEntry> list = <LocalEntry>[
      LocalEntry(name: 'old.txt', id: 'old.txt', isDir: false, mtimeMs: 100),
      LocalEntry(name: 'none.txt', id: 'none.txt', isDir: false),
      LocalEntry(name: 'new.txt', id: 'new.txt', isDir: false, mtimeMs: 900),
    ];
    final List<LocalEntry> asc = sortEntries(
      list,
      by: LocalSortBy.date,
      asc: true,
      foldersFirst: false,
    );
    expect(asc.map((LocalEntry e) => e.name).toList(),
        <String>['none.txt', 'old.txt', 'new.txt']);

    final List<LocalEntry> desc = sortEntries(
      list,
      by: LocalSortBy.date,
      asc: false,
      foldersFirst: false,
    );
    expect(desc.map((LocalEntry e) => e.name).toList(),
        <String>['new.txt', 'old.txt', 'none.txt']);
  });
}
