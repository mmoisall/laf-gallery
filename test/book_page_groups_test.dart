import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/book_page_groups.dart';

void main() {
  test('unnamed PDF pages above 100 split into 100-page folders', () {
    final List<BookPageGroup> groups = buildBookPageGroups(
      pageCount: 205,
      pageName: (int _) => null,
    );

    expect(groups.map((BookPageGroup group) => group.name), <String>[
      '1–100',
      '101–200',
      '201–205',
    ]);
    expect(groups.map((BookPageGroup group) => group.pageCount), <int>[
      100,
      100,
      5,
    ]);
    expect(groups.first.pageIndices.first, 0);
    expect(groups.first.pageIndices.last, 99);
    expect(groups[1].pageIndices.first, 100);
    expect(groups[1].pageIndices.last, 199);
    expect(groups.last.pageIndices, <int>[200, 201, 202, 203, 204]);
  });

  test('root archive pages join directory groups under 기타', () {
    final List<String> names = <String>[
      'cover.png',
      'Chapter 1/001.jpg',
      'Chapter 2/001.jpg',
    ];
    final List<BookPageGroup> groups = buildBookPageGroups(
      pageCount: names.length,
      pageName: (int index) => names[index],
    );

    expect(groups.map((BookPageGroup group) => group.name), <String>[
      '기타',
      'Chapter 1',
      'Chapter 2',
    ]);
    expect(groups.first.isLoosePages, isTrue);
    expect(groups.first.pageIndices, <int>[0]);
  });

  test('unnamed PDF with at most 100 pages stays flat', () {
    expect(
      buildBookPageGroups(pageCount: 100, pageName: (int _) => null),
      isEmpty,
    );
  });
}
