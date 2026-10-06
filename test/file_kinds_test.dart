import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/file_kinds.dart';
import 'package:laf_gallery/data/file_times.dart';

void main() {
  test('파일 종류를 확장자로 판별한다', () {
    expect(fileKindOf('a.jpg'), FileKind.image);
    expect(fileKindOf('a.MP4'), FileKind.video);
    expect(fileKindOf('book.cbz'), FileKind.book);
    expect(fileKindOf('book.7z'), FileKind.book);
    expect(fileKindOf('note.txt'), FileKind.text);
    expect(fileKindOf('blob.bin'), FileKind.other);
    expect(fileKindOf('folder', isDir: true), FileKind.folder);
  });

  test('타일 비율: 폴더는 정사각형, 책은 세로로 길고 영상은 가로로 넓다', () {
    expect(tileAspectFor(FileKind.folder), 1.0);
    expect(tileAspectFor(FileKind.image), 1.0);
    expect(tileAspectFor(FileKind.book), greaterThan(1.0));
    expect(tileAspectFor(FileKind.video), lessThan(1.0));
    // 스태거드가 실제로 엇갈리려면 종류별 값이 서로 달라야 한다.
    expect(tileAspectFor(FileKind.book), isNot(tileAspectFor(FileKind.folder)));
  });

  test('수정/생성 시각 줄은 있는 값만 보여준다', () {
    expect(formatTimesLine(), '');
    expect(formatTimesLine(modifiedMs: 0, createdMs: 0), '');
    final String both = formatTimesLine(
      modifiedMs: DateTime(2026, 10, 4, 20, 31).millisecondsSinceEpoch,
      createdMs: DateTime(2026, 9, 30, 14, 2).millisecondsSinceEpoch,
    );
    expect(both, '수정 2026-10-04 20:31  ·  생성 2026-09-30 14:02');
    final String onlyModified = formatTimesLine(
      modifiedMs: DateTime(2026, 1, 2, 3, 4).millisecondsSinceEpoch,
    );
    expect(onlyModified, '수정 2026-01-02 03:04');
  });
}
