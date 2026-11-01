import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/mega_crypto.dart';
import 'package:laf_gallery/data/mega_link.dart';

String _key(int length) =>
    megaBase64Encode(List<int>.generate(length, (int i) => i));

void main() {
  final String fileKey = _key(32);
  final String folderKey = _key(16);

  test('새 형식 파일 링크', () {
    final MegaLink link =
        MegaLink.parse('https://mega.nz/file/AbCd1234#$fileKey');
    expect(link.type, MegaLinkType.file);
    expect(link.id, 'AbCd1234');
    expect(link.key.length, 32);
    expect(link.keyBase64, endsWith('='));
  });

  test('새 형식 폴더 링크(mega.co.nz/mega.io 포함)', () {
    for (final String host in <String>['mega.nz', 'mega.co.nz', 'mega.io']) {
      final MegaLink link =
          MegaLink.parse('https://$host/folder/AbCd1234#$folderKey');
      expect(link.type, MegaLinkType.folder);
      expect(link.id, 'AbCd1234');
      expect(link.key.length, 16);
    }
  });

  test('옛 형식 링크(#! / #F!)', () {
    final MegaLink file =
        MegaLink.parse('https://mega.nz/#!AbCd1234!$fileKey');
    expect(file.type, MegaLinkType.file);
    final MegaLink folder =
        MegaLink.parse('https://mega.nz/#F!AbCd1234!$folderKey');
    expect(folder.type, MegaLinkType.folder);
  });

  test('키 뒤 추적 파라미터는 무시', () {
    final MegaLink link =
        MegaLink.parse('https://mega.nz/file/AbCd1234#$fileKey?utm=x');
    expect(link.id, 'AbCd1234');
  });

  test('잘못된 링크는 한국어 예외', () {
    expect(
      () => MegaLink.parse('https://example.com/file/AbCd1234#$fileKey'),
      throwsA(isA<MegaLinkException>()),
    );
    expect(
      () => MegaLink.parse('https://mega.nz/file/AbCd1234'),
      throwsA(isA<MegaLinkException>()),
    );
    expect(
      () => MegaLink.parse('https://mega.nz/folder/AbCd1234#$fileKey'),
      throwsA(isA<MegaLinkException>()),
    );
    expect(
      () => MegaLink.parse('https://mega.nz/file/short#$fileKey'),
      throwsA(isA<MegaLinkException>()),
    );
    expect(() => MegaLink.parse(''), throwsA(isA<MegaLinkException>()));
  });
}
