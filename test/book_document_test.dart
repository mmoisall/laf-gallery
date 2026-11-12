import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/book_document.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('isBookPath 확장자 판별(대소문자 무시)', () {
    for (final String ext in <String>[
      '.zip',
      '.cbz',
      '.rar',
      '.cbr',
      '.7z',
      '.cb7',
      '.pdf',
    ]) {
      expect(isBookPath('a/b/book$ext'), isTrue, reason: ext);
      expect(isBookPath('a/b/BOOK${ext.toUpperCase()}'), isTrue, reason: ext);
    }
    expect(isBookPath('a/b/pic.jpg'), isFalse);
    expect(isBookPath('a/b/notes.txt'), isFalse);
    expect(isBookPath('a/b/noext'), isFalse);
    expect(isBookPath('a/b/archive.tar'), isFalse);
  });

  test('zip: pageCount/pageBytes 일치, 이미지 아닌 항목 제외', () async {
    final Directory dir = Directory.systemTemp.createTempSync('laf_bd_zip');
    final Uint8List page1 = Uint8List.fromList(List<int>.filled(16, 7));
    final Uint8List page2 = Uint8List.fromList(List<int>.filled(32, 9));
    final Archive archive = Archive()
      ..addFile(ArchiveFile.bytes('page1.png', page1))
      ..addFile(ArchiveFile.bytes('page2.png', page2))
      ..addFile(ArchiveFile.bytes('readme.txt', Uint8List.fromList(<int>[1])));
    final File file = File('${dir.path}${Platform.pathSeparator}book.cbz');
    await file.writeAsBytes(ZipEncoder().encode(archive), flush: true);

    final BookDocument doc = await openBookDocument(file.path);
    expect(doc.pageCount, 2);
    expect(doc.pageName(0), 'page1.png');
    expect(doc.pageName(1), 'page2.png');
    expect(doc.title, 'book.cbz');
    expect((await doc.pageBytes(0)).length, 16);
    expect((await doc.pageBytes(1)).length, 32);
    expect((await doc.pageBytes(0)).first, 7);
    await doc.dispose();
    // dispose는 다시 불러도 안전하다.
    await doc.dispose();

    dir.deleteSync(recursive: true);
  });

  test('잘못된 경로/형식 -> 예외', () async {
    final String missing =
        '${Directory.systemTemp.path}${Platform.pathSeparator}laf_missing.cbz';
    await expectLater(openBookDocument(missing), throwsA(anything));
    await expectLater(
      openBookDocument('archive.tar'),
      throwsA(isA<FormatException>()),
    );
  });

  test('7z: 네이티브 채널(목)로 열기', () async {
    final MethodChannel channel = MethodChannel('laf/7z');
    final TestDefaultBinaryMessenger messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
      switch (call.method) {
        case 'list':
          return <String>['page10.png', 'page2.png', 'note.txt'];
        case 'read':
          final Map<String, Object?> args =
              (call.arguments as Map<Object?, Object?>).cast<String, Object?>();
          return Uint8List.fromList(
            args['name'] == 'page2.png' ? <int>[1, 2, 3] : <int>[9],
          );
      }
      return null;
    });
    try {
      final BookDocument doc = await openBookDocument('x/y/book.7z');
      expect(doc.pageCount, 2); // 자연 정렬: page2, page10
      expect((await doc.pageBytes(0)).length, 3);
      expect((await doc.pageBytes(1)).length, 1);
      await doc.dispose();
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
    }
  });

  test('7z: 이미지가 없으면 예외', () async {
    final MethodChannel channel = MethodChannel('laf/7z');
    final TestDefaultBinaryMessenger messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
      if (call.method == 'list') return <String>['note.txt'];
      return null;
    });
    try {
      await expectLater(
        openBookDocument('x/y/empty.cb7'),
        throwsA(isA<FormatException>()),
      );
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
    }
  });
}
