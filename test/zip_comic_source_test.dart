import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/archive_utils.dart';
import 'package:laf_gallery/data/zip_comic_source.dart';

void main() {
  test('ZipComicSource skips non-images and reads pages lazily', () async {
    final Archive archive = Archive();
    for (final String name in <String>[
      'page10.jpg',
      'page2.jpg',
      'page1.jpg',
      'cover.png',
      'readme.txt',
    ]) {
      archive.addFile(
        ArchiveFile.bytes(name, Uint8List.fromList(List<int>.filled(8, 7))),
      );
    }
    final List<int> encoded = ZipEncoder().encode(archive);
    final Directory dir = Directory.systemTemp.createTempSync('laf_test');
    final File file = File('${dir.path}${Platform.pathSeparator}test.cbz');
    await file.writeAsBytes(encoded, flush: true);

    final ZipComicSource source = await ZipComicSource.open(file.path);
    expect(source.pageCount, 4);
    expect((await source.pageBytes(0)).length, 8);
    expect((await source.pageBytes(3)).first, 7);
    await source.dispose();

    dir.deleteSync(recursive: true);
  });

  test('archive_utils helpers', () {
    expect(isImageName('a/b/Page 01.JPG'), isTrue);
    expect(isImageName('notes.txt'), isFalse);
    expect(lowerExtension('a/B.CBZ'), '.cbz');
    expect(baseName('x/y/z.cbz'), 'z.cbz');

    final List<String> list = <String>['page10', 'page2', 'page1'];
    list.sort(naturalCompare);
    expect(list, <String>['page1', 'page2', 'page10']);
  });
}
