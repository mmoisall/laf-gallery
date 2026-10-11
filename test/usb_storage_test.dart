import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/usb_storage.dart';

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('laf_usb');
  });

  tearDown(() {
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } catch (_) {}
  });

  String mk(String name) {
    Directory('${root.path}${Platform.pathSeparator}$name')
        .createSync(recursive: true);
    return name;
  }

  test('내부 저장소(emulated/self)와 숨김 폴더는 제외한다', () async {
    mk('emulated');
    mk('self');
    mk('.hidden');
    mk('ABCD-1234');
    mk('EFGH-5678');

    final List<String> paths = await usbStoragePaths(
      root: root.path,
      entries: <String>['emulated', 'self', '.hidden', 'ABCD-1234', 'EFGH-5678'],
    );
    expect(paths.length, 2);
    expect(paths.first.endsWith('ABCD-1234'), isTrue);
    expect(paths.last.endsWith('EFGH-5678'), isTrue);
  });

  test('실제로 없는 이름은 제외하고 정렬한다', () async {
    mk('ZZ-9');
    mk('AA-1');
    final List<String> paths = await usbStoragePaths(
      root: root.path,
      entries: <String>['ZZ-9', 'AA-1', 'NOPE'],
    );
    expect(paths.length, 2);
    expect(paths.first.endsWith('AA-1'), isTrue);
    expect(paths.last.endsWith('ZZ-9'), isTrue);
  });

  test('주입 없이 root를 훑어서도 동작한다', () async {
    mk('emulated');
    mk('USB-1234');
    final List<String> paths = await usbStoragePaths(root: root.path);
    expect(paths.length, 1);
    expect(paths.single.endsWith('USB-1234'), isTrue);
  });

  test('root가 없으면 빈 목록', () async {
    final List<String> paths = await usbStoragePaths(
      root: '${root.path}${Platform.pathSeparator}nope',
    );
    expect(paths, isEmpty);
  });
}
