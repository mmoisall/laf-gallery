import 'archive_utils.dart';
import 'local_fs.dart';

/// 만화/문서 아카이브 한 건.
class ArchiveFile {
  final String id; // LocalFsSource의 id
  final String name;
  final int size;
  final String ext; // 'zip' | 'cbz' | 'cbr' | 'rar' | '7z' | 'pdf'

  const ArchiveFile({
    required this.id,
    required this.name,
    required this.size,
    required this.ext,
  });

  @override
  String toString() => 'ArchiveFile($name, $ext, $size)';
}

/// 아카이브로 취급할 확장자(점 제외, 소문자).
const Set<String> kArchiveExtensions = <String>{
  'zip',
  'cbz',
  'cbr',
  'rar',
  '7z',
  'pdf',
};

/// 아카이브로 취급할 확장자인가.
bool isArchiveName(String name) => kArchiveExtensions.contains(_ext(name));

String _ext(String name) {
  // '.zip'처럼 점으로 시작하는 이름은 확장자가 아니라 숨김 파일로 본다.
  if (name.startsWith('.')) return '';
  final String ext = lowerExtension(name);
  return ext.isEmpty ? '' : ext.substring(1);
}

class _Pending {
  final String id;
  final int depth;
  const _Pending(this.id, this.depth);
}

/// [source]를 재귀 탐색해 아카이브 파일을 모은다.
/// - `onProgress(scanned, found)`: 폴더를 하나씩 방문할 때마다 호출(진행률 표시용)
/// - `shouldStop`: true를 반환하면 중단
/// - `maxDepth`: 기본 12단계
/// - 숨김 폴더(`.`으로 시작)는 건너뛴다.
/// - 권한 오류 등으로 `list()`가 실패하면 그 폴더는 건너뛰고 계속한다.
/// - [rootId]가 null이면 빈 목록을 돌려준다(탐색 시작점 없음).
Future<List<ArchiveFile>> scanArchives(
  LocalFsSource source, {
  String? rootId,
  void Function(int scanned, int found)? onProgress,
  bool Function()? shouldStop,
  int maxDepth = 12,
}) async {
  final List<ArchiveFile> out = <ArchiveFile>[];
  if (rootId == null) return out;

  final List<_Pending> stack = <_Pending>[_Pending(rootId, 0)];
  int scanned = 0;

  while (stack.isNotEmpty) {
    if (shouldStop != null && shouldStop()) break;
    final _Pending cur = stack.removeLast();
    scanned++;

    List<LocalEntry> entries;
    try {
      entries = await source.list(cur.id);
    } catch (_) {
      // 권한 오류 등 — 이 폴더만 건너뛴다.
      onProgress?.call(scanned, out.length);
      continue;
    }

    for (final LocalEntry e in entries) {
      if (e.name.startsWith('.')) continue; // 숨김 항목 제외.
      if (e.isDir) {
        if (cur.depth + 1 <= maxDepth) {
          stack.add(_Pending(e.id, cur.depth + 1));
        }
      } else if (isArchiveName(e.name)) {
        out.add(ArchiveFile(
          id: e.id,
          name: e.name,
          size: e.size,
          ext: _ext(e.name),
        ));
      }
    }
    onProgress?.call(scanned, out.length);
  }

  out.sort((ArchiveFile a, ArchiveFile b) =>
      naturalCompare(a.name, b.name));
  return out;
}
