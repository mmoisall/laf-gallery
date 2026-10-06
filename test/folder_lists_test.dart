import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/archive_scanner.dart';
import 'package:laf_gallery/data/folder_lists.dart';

ArchiveFile _a(String path) {
  final String name = path.split(RegExp(r'[\\/]')).last;
  final String ext = name.contains('.') ? name.split('.').last : '';
  return ArchiveFile(id: path, name: name, size: 1, ext: ext);
}

void main() {
  group('folderName', () {
    test('절대 경로의 마지막 세그먼트', () {
      expect(folderName('/storage/emulated/0/DCIM/Camera'), 'Camera');
      expect(folderName('/a/b/c'), 'c');
    });

    test('꼬리 구분자를 무시', () {
      expect(folderName('/a/b/c/'), 'c');
      expect(folderName('/a/b/c///'), 'c');
    });

    test('윈도우/혼합 구분자 처리', () {
      expect(folderName(r'C:\Users\HUN\Pictures'), 'Pictures');
      expect(folderName(r'a\b\c/'), 'c');
    });

    test('구분자가 없는 이름/빈 문자열/루트', () {
      expect(folderName('name'), 'name');
      expect(folderName(''), '');
      expect(folderName('/'), '');
      expect(folderName('///'), '');
    });
  });

  group('parentPath', () {
    test('마지막 세그먼트를 제거', () {
      expect(parentPath('/a/b/c'), '/a/b');
      expect(parentPath('/storage/emulated/0/DCIM/Camera'),
          '/storage/emulated/0/DCIM');
    });

    test('꼬리 구분자를 무시', () {
      expect(parentPath('/a/b/c/'), '/a/b');
      expect(parentPath('/a/b/c///'), '/a/b');
    });

    test('윈도우 구분자 유지', () {
      expect(parentPath(r'\a\b'), r'\a');
      expect(parentPath(r'C:\Users\HUN'), r'C:\Users');
    });

    test('루트/구분자 없음은 빈 문자열', () {
      expect(parentPath('/a'), '');
      expect(parentPath('/'), '');
      expect(parentPath('name'), '');
      expect(parentPath(''), '');
    });
  });

  group('archiveFolders', () {
    test('같은 부모 폴더로 묶고 개수를 합산', () {
      final List<MediaFolder> folders = archiveFolders(<ArchiveFile>[
        _a('/books/Comics/a.zip'),
        _a('/books/Comics/b.cbz'),
        _a('/books/Books/c.pdf'),
      ]);

      expect(folders.length, 2);

      final MediaFolder comics =
          folders.firstWhere((MediaFolder f) => f.path == '/books/Comics');
      expect(comics.name, 'Comics');
      expect(comics.itemCount, 2);
      expect(comics.kind, 'archive');

      final MediaFolder books =
          folders.firstWhere((MediaFolder f) => f.path == '/books/Books');
      expect(books.name, 'Books');
      expect(books.itemCount, 1);
    });

    test('윈도우 구분자 경로도 부모 폴더 이름을 뽑는다', () {
      final List<MediaFolder> folders = archiveFolders(<ArchiveFile>[
        _a(r'C:\Media\Comics\x.zip'),
        _a(r'C:\Media\Comics\y.rar'),
      ]);

      expect(folders.length, 1);
      expect(folders.single.path, r'C:\Media\Comics');
      expect(folders.single.name, 'Comics');
      expect(folders.single.itemCount, 2);
    });

    test('빈 입력은 빈 목록', () {
      expect(archiveFolders(<ArchiveFile>[]), isEmpty);
    });
  });

  group('mergePhotoFolders', () {
    test('같은 경로는 하나로 합치고 개수를 더한다', () {
      final List<MediaFolder> merged = mergePhotoFolders(<MediaFolder>[
        const MediaFolder(
            name: 'Camera', path: '/dcim/Camera', itemCount: 2, kind: 'photo'),
        const MediaFolder(
            name: 'Camera', path: '/dcim/Camera', itemCount: 3, kind: 'photo'),
        const MediaFolder(
            name: 'Pictures', path: '/dcim/Pictures', itemCount: 1,
            kind: 'photo'),
      ]);

      expect(merged.length, 2);
      expect(merged[0].path, '/dcim/Camera');
      expect(merged[0].itemCount, 5);
      expect(merged[0].kind, 'photo');
      expect(merged[1].itemCount, 1);
    });

    test('itemCount가 0인 항목은 제외', () {
      final List<MediaFolder> merged = mergePhotoFolders(<MediaFolder>[
        const MediaFolder(
            name: 'Empty', path: '/dcim/Empty', itemCount: 0, kind: 'photo'),
        const MediaFolder(
            name: 'Camera', path: '/dcim/Camera', itemCount: 4,
            kind: 'photo'),
      ]);

      expect(merged.length, 1);
      expect(merged.single.name, 'Camera');
    });

    test('빈 입력은 빈 목록', () {
      expect(mergePhotoFolders(<MediaFolder>[]), isEmpty);
    });
  });
}
