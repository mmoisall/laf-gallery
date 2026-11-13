import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/archive_scanner.dart';
import 'package:laf_gallery/data/local_fs.dart';

/// 맵 기반 가짜 파일 트리. key: 폴더 id, value: 그 안의 항목들.
class FakeFsSource implements LocalFsSource {
  FakeFsSource(this.tree, {this.failing = const <String>{}});

  final Map<String, List<LocalEntry>> tree;
  final Set<String> failing;
  final List<String> visited = <String>[];

  @override
  String get kind => 'fake';

  @override
  bool get canMutate => true;

  @override
  String get rootLabel => '가짜';

  @override
  Future<List<LocalEntry>> list(String id) async {
    visited.add(id);
    if (failing.contains(id)) {
      throw Exception('권한 없음: $id');
    }
    return tree[id] ?? <LocalEntry>[];
  }

  @override
  Future<String> readToCache(String id, String name) async => id;

  @override
  Future<void> rename(String id, bool isDir, String newName) async {}

  @override
  Future<void> delete(String id, bool isDir) async {}

  @override
  @override
  Future<Uint8List?> readRange(String id, int offset, int length) async => null;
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

  @override
  Future<void> createDir(String parentId, String name) async {}

  @override
  Future<List<LocalEntry>> search(
    String rootId,
    String query, {
    int limit = 300,
  }) async => <LocalEntry>[];

  @override
  void dispose() {}
}

LocalEntry dir(String name, String id) =>
    LocalEntry(name: name, id: id, isDir: true);
LocalEntry file(String name, String id, [int size = 0]) =>
    LocalEntry(name: name, id: id, isDir: false, size: size);

void main() {
  test('isArchiveName: 아카이브 확장자만 true', () {
    expect(isArchiveName('a.zip'), isTrue);
    expect(isArchiveName('a.ZIP'), isTrue);
    expect(isArchiveName('a.cbz'), isTrue);
    expect(isArchiveName('a.cbr'), isTrue);
    expect(isArchiveName('a.rar'), isTrue);
    expect(isArchiveName('a.7z'), isTrue);
    expect(isArchiveName('a.pdf'), isTrue);
    expect(isArchiveName('a.jpg'), isFalse);
    expect(isArchiveName('a.txt'), isFalse);
    expect(isArchiveName('noext'), isFalse);
    expect(isArchiveName('.zip'), isFalse);
  });

  test('1. 중첩 폴더의 zip/cbz/7z/pdf를 찾고 이미지/텍스트는 제외', () async {
    final FakeFsSource src = FakeFsSource(<String, List<LocalEntry>>{
      'root': <LocalEntry>[
        dir('a', 'root/a'),
        file('cover.jpg', 'root/cover.jpg'),
        file('note.txt', 'root/note.txt'),
      ],
      'root/a': <LocalEntry>[
        dir('b', 'root/a/b'),
        file('one.zip', 'root/a/one.zip', 10),
        file('pic.png', 'root/a/pic.png'),
      ],
      'root/a/b': <LocalEntry>[
        file('two.cbz', 'root/a/b/two.cbz', 20),
        file('three.7z', 'root/a/b/three.7z', 30),
        file('book.pdf', 'root/a/b/book.pdf', 40),
        file('movie.mp4', 'root/a/b/movie.mp4'),
        file('readme.TXT', 'root/a/b/readme.TXT'),
      ],
    });

    final List<ArchiveFile> found = await scanArchives(src, rootId: 'root');
    final Map<String, ArchiveFile> byName = <String, ArchiveFile>{
      for (final ArchiveFile f in found) f.name: f,
    };

    expect(byName.keys.toSet(), <String>{
      'one.zip',
      'two.cbz',
      'three.7z',
      'book.pdf',
    });
    expect(byName['one.zip']!.ext, 'zip');
    expect(byName['two.cbz']!.ext, 'cbz');
    expect(byName['three.7z']!.ext, '7z');
    expect(byName['book.pdf']!.ext, 'pdf');
    expect(byName['two.cbz']!.size, 20);
    expect(byName['two.cbz']!.id, 'root/a/b/two.cbz');
  });

  test('2. maxDepth를 넘는 깊이의 파일은 제외', () async {
    final FakeFsSource src = FakeFsSource(<String, List<LocalEntry>>{
      'root': <LocalEntry>[dir('l1', 'root/l1')],
      'root/l1': <LocalEntry>[
        dir('l2', 'root/l1/l2'),
        file('shallow.zip', 'root/l1/shallow.zip'),
      ],
      'root/l1/l2': <LocalEntry>[dir('l3', 'root/l1/l2/l3')],
      'root/l1/l2/l3': <LocalEntry>[file('deep.zip', 'root/l1/l2/l3/deep.zip')],
    });

    // l1(깊이1)까지 스캔 → shallow.zip만.
    final List<ArchiveFile> shallow = await scanArchives(
      src,
      rootId: 'root',
      maxDepth: 1,
    );
    expect(shallow.map((ArchiveFile f) => f.name), <String>['shallow.zip']);

    // 깊이3까지 늘리면 deep.zip도 포함.
    final List<ArchiveFile> deep = await scanArchives(
      src,
      rootId: 'root',
      maxDepth: 3,
    );
    expect(deep.map((ArchiveFile f) => f.name).toSet(), <String>{
      'shallow.zip',
      'deep.zip',
    });
  });

  test('3. shouldStop이 true면 그때까지 찾은 것만 반환', () async {
    final Map<String, List<LocalEntry>> tree = <String, List<LocalEntry>>{
      'root': <LocalEntry>[for (int i = 0; i < 5; i++) dir('d$i', 'root/d$i')],
    };
    for (int i = 0; i < 5; i++) {
      tree['root/d$i'] = <LocalEntry>[file('f$i.zip', 'root/d$i/f$i.zip')];
    }
    final FakeFsSource src = FakeFsSource(tree);

    int calls = 0;
    final List<ArchiveFile> found = await scanArchives(
      src,
      rootId: 'root',
      shouldStop: () {
        calls++;
        return calls > 3; // 폴더 3개 처리 후 중단.
      },
    );

    // root(0건) + d4(1건) + d3(1건) = 3단계, 2건.
    expect(src.visited.length, 3);
    expect(found.length, 2);
    expect(found.map((ArchiveFile f) => f.name).toSet(), <String>{
      'f3.zip',
      'f4.zip',
    });
  });

  test('4. list()가 실패하는 폴더가 있어도 계속 탐색', () async {
    final FakeFsSource src = FakeFsSource(
      <String, List<LocalEntry>>{
        'root': <LocalEntry>[dir('bad', 'root/bad'), dir('good', 'root/good')],
        'root/good': <LocalEntry>[file('ok.zip', 'root/good/ok.zip')],
      },
      failing: <String>{'root/bad'},
    );

    final List<ArchiveFile> found = await scanArchives(src, rootId: 'root');
    expect(found.map((ArchiveFile f) => f.name), <String>['ok.zip']);
    expect(src.visited.contains('root/bad'), isTrue);
    expect(src.visited.contains('root/good'), isTrue);
  });

  test('5. 숨김 폴더 안의 아카이브는 제외', () async {
    final FakeFsSource src = FakeFsSource(<String, List<LocalEntry>>{
      'root': <LocalEntry>[
        dir('.hidden', 'root/.hidden'),
        file('.secret.zip', 'root/.secret.zip'),
        dir('visible', 'root/visible'),
      ],
      'root/.hidden': <LocalEntry>[
        file('hidden.zip', 'root/.hidden/hidden.zip'),
      ],
      'root/visible': <LocalEntry>[file('shown.zip', 'root/visible/shown.zip')],
    });

    final List<ArchiveFile> found = await scanArchives(src, rootId: 'root');
    expect(found.map((ArchiveFile f) => f.name), <String>['shown.zip']);
    expect(src.visited.contains('root/.hidden'), isFalse);
  });

  test('onProgress가 폴더 방문마다 호출된다', () async {
    final FakeFsSource src = FakeFsSource(<String, List<LocalEntry>>{
      'root': <LocalEntry>[dir('sub', 'root/sub')],
      'root/sub': <LocalEntry>[file('x.zip', 'root/sub/x.zip')],
    });

    final List<List<int>> calls = <List<int>>[];
    final List<ArchiveFile> found = await scanArchives(
      src,
      rootId: 'root',
      onProgress: (int scanned, int found) => calls.add(<int>[scanned, found]),
    );

    expect(found.length, 1);
    expect(calls.length, 2);
    expect(calls.last, <int>[2, 1]);
  });
}
