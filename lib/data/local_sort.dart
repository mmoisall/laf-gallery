import 'local_fs.dart';

/// 파일 목록 정렬 기준.
enum LocalSortBy { name, size, type, date }

/// [by] 기준으로 정렬한다. [asc]가 false면 내림차순.
///
/// [foldersFirst]가 true면 폴더를 항상 위에 둔다. false면 폴더/파일을 섞어
/// 기준대로만 정렬한다(파일 앱처럼 한 목록).
List<LocalEntry> sortEntries(
  List<LocalEntry> entries, {
  required LocalSortBy by,
  required bool asc,
  bool foldersFirst = true,
}) {
  final List<LocalEntry> list = <LocalEntry>[...entries];
  int extensionRank(LocalEntry e) => e.isDir ? 0 : 1;
  int nameCmp(LocalEntry a, LocalEntry b) =>
      a.name.toLowerCase().compareTo(b.name.toLowerCase());

  list.sort((LocalEntry a, LocalEntry b) {
    if (foldersFirst && a.isDir != b.isDir) return a.isDir ? -1 : 1;
    final int c;
    switch (by) {
      case LocalSortBy.name:
        c = nameCmp(a, b);
      case LocalSortBy.size:
        c = a.size.compareTo(b.size);
      case LocalSortBy.date:
        final int am = a.mtimeMs ?? 0;
        final int bm = b.mtimeMs ?? 0;
        c = am.compareTo(bm);
      case LocalSortBy.type:
        final int ra = extensionRank(a);
        final int rb = extensionRank(b);
        if (ra != rb) {
          c = ra.compareTo(rb);
        } else {
          c = _ext(a.name).compareTo(_ext(b.name));
        }
    }
    if (c != 0) return asc ? c : -c;
    // 같은 값이면 폴더를 먼저, 그 다음 이름순으로 안정화한다.
    if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
    return nameCmp(a, b);
  });
  return list;
}

String _ext(String name) {
  final int dot = name.lastIndexOf('.');
  if (dot <= 0 || dot == name.length - 1) return '';
  return name.substring(dot + 1).toLowerCase();
}
