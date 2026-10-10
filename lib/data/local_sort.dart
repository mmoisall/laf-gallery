import 'local_fs.dart';

/// 파일 목록 정렬 기준.
enum LocalSortBy { name, size, type, date, created }

/// 이름의 첫 글자에서 초성을 뽑는다(한글 음절 → ㄱ~ㅎ, 그 밖은 첫 글자).
///
/// 이름 색인(스크러버 초성 눈금)에 쓴다. 한글이 아니면 영문 대문자, 숫자는
/// '0-9', 나머지 기호는 '#'로 묶는다.
const List<String> kChoseongTable = <String>[
  'ㄱ', 'ㄲ', 'ㄴ', 'ㄷ', 'ㄸ', 'ㄹ', 'ㅁ', 'ㅂ', 'ㅃ', 'ㅅ',
  'ㅆ', 'ㅇ', 'ㅈ', 'ㅉ', 'ㅊ', 'ㅋ', 'ㅌ', 'ㅍ', 'ㅎ',
];

String choseongOf(String name) {
  if (name.isEmpty) return '#';
  final int c = name.codeUnitAt(0);
  if (c >= 0xAC00 && c <= 0xD7A3) {
    return kChoseongTable[(c - 0xAC00) ~/ 588];
  }
  final String ch = String.fromCharCode(c).toUpperCase();
  if (RegExp(r'[A-Z]').hasMatch(ch)) return ch;
  if (RegExp(r'[0-9]').hasMatch(ch)) return '0-9';
  return '#';
}

/// [by] 기준으로 정렬한다. [asc]가 false면 내림차순.
///
/// [foldersFirst]가 true면 폴더를 항상 위에 둔다. false면 폴더/파일을 섞어
/// 기준대로만 정렬한다(파일 앱처럼 한 목록).
List<LocalEntry> sortEntries(
  List<LocalEntry> entries, {
  required LocalSortBy by,
  required bool asc,
  bool foldersFirst = true,
  /// 경로 -> 생성 시각(ms). [LocalSortBy.created]에만 쓴다(없으면 수정 시각).
  Map<String, int>? createdMs,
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
      case LocalSortBy.created:
        // 생성 시각을 모르면 수정 시각으로 대신한다(0으로 밀리지 않게).
        final int ac = createdMs?[a.id] ?? a.mtimeMs ?? 0;
        final int bc = createdMs?[b.id] ?? b.mtimeMs ?? 0;
        c = ac.compareTo(bc);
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
