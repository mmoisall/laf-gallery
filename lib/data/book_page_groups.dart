/// A folder-like group of book pages.
///
/// [pageIndices] contains pages directly inside this group. [children] contains
/// nested directories. Page indices remain document-global so reading,
/// bookmarks, and thumbnail caching keep addressing the original page.
class BookPageGroup {
  final String id;
  final String name;
  final List<int> pageIndices;
  final List<BookPageGroup> children;
  final int pageCount;
  final int firstPageIndex;

  /// Root-level pages grouped alongside archive directories under “기타”.
  final bool isLoosePages;

  const BookPageGroup({
    required this.id,
    required this.name,
    required this.pageIndices,
    required this.children,
    required this.pageCount,
    required this.firstPageIndex,
    this.isLoosePages = false,
  });
}

/// Builds archive directory groups, or 100-page folders for an unnamed PDF.
///
/// A document whose first page has no name is treated as a PDF. PDFs with at
/// most 100 pages stay flat; archive pages without directories stay flat.
List<BookPageGroup> buildBookPageGroups({
  required int pageCount,
  required String? Function(int index) pageName,
}) {
  if (pageCount == 0) return const <BookPageGroup>[];
  final String? firstName = pageName(0);
  if (firstName == null) {
    if (pageCount <= 100) return const <BookPageGroup>[];
    return <BookPageGroup>[
      for (int start = 0; start < pageCount; start += 100)
        _virtualPageGroup(start, pageCount),
    ];
  }

  final Map<String, _BookPageGroupBuilder> directories =
      <String, _BookPageGroupBuilder>{};
  final List<int> rootPages = <int>[];
  for (int index = 0; index < pageCount; index++) {
    final String normalized = (index == 0 ? firstName : pageName(index) ?? '')
        .replaceAll('\\', '/');
    final List<String> parts = normalized
        .split('/')
        .where((String part) => part.isNotEmpty && part != '.')
        .toList(growable: false);
    if (parts.length < 2) {
      rootPages.add(index);
      continue;
    }

    Map<String, _BookPageGroupBuilder> siblings = directories;
    String parentId = '';
    _BookPageGroupBuilder? leaf;
    for (final String part in parts.take(parts.length - 1)) {
      final String id = parentId.isEmpty
          ? 'directory:$part'
          : '$parentId/$part';
      leaf = siblings.putIfAbsent(
        part,
        () => _BookPageGroupBuilder(id: id, name: part),
      );
      siblings = leaf.children;
      parentId = id;
    }
    leaf!.pageIndices.add(index);
  }

  if (directories.isEmpty) return const <BookPageGroup>[];
  final List<BookPageGroup> groups = <BookPageGroup>[
    for (final _BookPageGroupBuilder builder in directories.values)
      builder.build(),
  ];
  if (rootPages.isNotEmpty) {
    groups.add(
      BookPageGroup(
        id: '@root-pages',
        name: '기타',
        pageIndices: List<int>.unmodifiable(rootPages),
        children: const <BookPageGroup>[],
        pageCount: rootPages.length,
        firstPageIndex: rootPages.first,
        isLoosePages: true,
      ),
    );
  }
  groups.sort(
    (BookPageGroup a, BookPageGroup b) =>
        a.firstPageIndex.compareTo(b.firstPageIndex),
  );
  return List<BookPageGroup>.unmodifiable(groups);
}

BookPageGroup _virtualPageGroup(int start, int totalPages) {
  final int end = (start + 100).clamp(0, totalPages);
  return BookPageGroup(
    id: '@pdf:$start:$end',
    name: '${start + 1}–$end',
    pageIndices: List<int>.unmodifiable(
      List<int>.generate(end - start, (int offset) => start + offset),
    ),
    children: const <BookPageGroup>[],
    pageCount: end - start,
    firstPageIndex: start,
  );
}

class _BookPageGroupBuilder {
  final String id;
  final String name;
  final List<int> pageIndices = <int>[];
  final Map<String, _BookPageGroupBuilder> children =
      <String, _BookPageGroupBuilder>{};

  _BookPageGroupBuilder({required this.id, required this.name});

  BookPageGroup build() {
    final List<BookPageGroup> builtChildren =
        <BookPageGroup>[
          for (final _BookPageGroupBuilder child in children.values)
            child.build(),
        ]..sort(
          (BookPageGroup a, BookPageGroup b) =>
              a.firstPageIndex.compareTo(b.firstPageIndex),
        );
    int count = pageIndices.length;
    int first = pageIndices.isEmpty ? 0x7fffffff : pageIndices.first;
    for (final BookPageGroup child in builtChildren) {
      count += child.pageCount;
      if (child.firstPageIndex < first) first = child.firstPageIndex;
    }
    return BookPageGroup(
      id: id,
      name: name,
      pageIndices: List<int>.unmodifiable(pageIndices),
      children: List<BookPageGroup>.unmodifiable(builtChildren),
      pageCount: count,
      firstPageIndex: first,
    );
  }
}
