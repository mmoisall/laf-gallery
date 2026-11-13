import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/local_fs.dart';

/// 직접 접근(내 기기) 소스의 이동/복사 동작.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('laf_mv');
  });

  tearDown(() {
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } catch (_) {}
  });

  String p(String name) => '${root.path}${Platform.pathSeparator}$name';

  Directory dir(String name) => Directory(p(name))..createSync(recursive: true);

  File file(String name, [String data = 'x']) =>
      File(p(name))..writeAsStringSync(data);

  test('파일 복사: 원본은 남고 대상 폴더에 사본이 생긴다', () async {
    final DirectFsSource src = DirectFsSource();
    final File a = file('a.txt', 'hello');
    final Directory dest = dir('dest');

    await src.copy(a.path, false, dest.path);

    expect(a.existsSync(), isTrue);
    expect(
      File('${dest.path}${Platform.pathSeparator}a.txt').readAsStringSync(),
      'hello',
    );
  });

  test('파일 이동: 원본은 사라지고 대상 폴더로 간다', () async {
    final DirectFsSource src = DirectFsSource();
    final File a = file('a.txt', 'hello');
    final Directory dest = dir('dest');

    await src.move(a.path, false, dest.path);

    expect(a.existsSync(), isFalse);
    expect(
      File('${dest.path}${Platform.pathSeparator}a.txt').existsSync(),
      isTrue,
    );
  });

  test('폴더 복사: 하위 파일까지 함께 복사된다', () async {
    final DirectFsSource src = DirectFsSource();
    final Directory from = dir('from');
    File('${from.path}${Platform.pathSeparator}in.txt')
        .writeAsStringSync('inner');
    Directory('${from.path}${Platform.pathSeparator}sub')
        .createSync(recursive: true);
    File(
      '${from.path}${Platform.pathSeparator}sub'
      '${Platform.pathSeparator}deep.txt',
    ).writeAsStringSync('deep');
    final Directory dest = dir('dest');

    await src.copy(from.path, true, dest.path);

    final String copied = '${dest.path}${Platform.pathSeparator}from';
    expect(
      File('$copied${Platform.pathSeparator}in.txt').readAsStringSync(),
      'inner',
    );
    expect(
      File(
        '$copied${Platform.pathSeparator}sub${Platform.pathSeparator}deep.txt',
      ).existsSync(),
      isTrue,
    );
  });

  test('같은 이름이 있으면 실패한다(덮어쓰지 않는다)', () async {
    final DirectFsSource src = DirectFsSource();
    final File a = file('a.txt');
    final Directory dest = dir('dest');
    File('${dest.path}${Platform.pathSeparator}a.txt')
        .writeAsStringSync('keep');

    await expectLater(src.copy(a.path, false, dest.path), throwsA(anything));
    expect(
      File('${dest.path}${Platform.pathSeparator}a.txt').readAsStringSync(),
      'keep',
    );
  });

  test('네트워크 저장공간은 이동/복사를 지원하지 않는다', () async {
    // 인터페이스 기본 구현이 예외를 던진다(NetFsSource는 그대로 상속).
    final LocalFsSource net = _Net();
    await expectLater(net.move('a', false, 'b'), throwsA(anything));
    await expectLater(net.copy('a', false, 'b'), throwsA(anything));
  });
}

/// 이동/복사 미지원 소스(네트워크와 같은 취급).
class _Net implements LocalFsSource {
  @override
  String get kind => 'net';

  @override
  bool get canMutate => true;

  @override
  String get rootLabel => 'net';

  @override
  void dispose() {}

  @override
  Future<List<LocalEntry>> list(String id) async => <LocalEntry>[];

  @override
  Future<String> readToCache(String id, String name) async => '';

  @override
  Future<void> rename(String id, bool isDir, String newName) async {}

  @override
  Future<void> delete(String id, bool isDir) async {}

  @override
  Future<void> createDir(String parentId, String name) async {}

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
  Future<List<LocalEntry>> search(
    String rootId,
    String query, {
    int limit = 300,
  }) async => <LocalEntry>[];
}
