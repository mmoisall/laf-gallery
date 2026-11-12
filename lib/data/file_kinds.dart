import 'archive_utils.dart';
import 'text_preview.dart';

/// 갤러리모드 타일이 어떤 모양으로 그려질지 결정하는 파일 종류.
enum FileKind {
  /// 사진(썸네일 그대로).
  image,

  /// 동영상(썸네일 + 재생 표시).
  video,

  /// 책파일: zip · cbz · rar · cbr · 7z · pdf (첫장 썸네일 + 형식 라벨).
  book,

  /// 텍스트로 열 수 있는 파일(내용 미리보기 썸네일).
  text,

  /// 폴더(폴더 아이콘 블록).
  folder,

  /// 그 밖의 파일(밝은 회색 블록 + 확장자, 탭하면 연결프로그램).
  other,
}

/// 책파일 확장자.
const Set<String> kBookExtensions = <String>{
  '.zip',
  '.cbz',
  '.rar',
  '.cbr',
  '.7z',
  '.cb7',
  '.pdf',
};

/// 동영상 확장자.
const Set<String> kVideoExtensions = <String>{
  '.mp4',
  '.m4v',
  '.mkv',
  '.webm',
  '.avi',
  '.mov',
  '.qt',
  '.3gp',
  '.3g2',
  '.ts',
  '.m2ts',
  '.mts',
  '.m2t',
  '.flv',
  '.f4v',
  '.wmv',
  '.asf',
  '.mpg',
  '.mpeg',
  '.mpe',
  '.m1v',
  '.m2v',
  '.mpv',
  '.vob',
  '.ogv',
  '.ogg',
  '.rm',
  '.rmvb',
  '.divx',
  '.mxf',
  '.dv',
  '.amv',
  '.wtv',
};

/// 이름에서 확장자를 뽑는다(소문자, 점 포함). 없으면 빈 문자열.
String extensionOf(String name) {
  final int dot = name.lastIndexOf('.');
  if (dot <= 0 || dot == name.length - 1) return '';
  return name.substring(dot).toLowerCase();
}

bool _extIn(String name, Set<String> set) => set.contains(extensionOf(name));

/// 책파일인가.
bool isBookName(String name) => _extIn(name, kBookExtensions);

/// 동영상인가.
bool isVideoName(String name) => _extIn(name, kVideoExtensions);

/// 사진인가.
bool isImageFileName(String name) => isImageName(name);

/// 텍스트로 열 수 있는 파일인가.
bool isTextFileName(String name) => TextPreview.isTextName(name);

/// 파일 종류 판별.
FileKind fileKindOf(String name, {bool isDir = false}) {
  if (isDir) return FileKind.folder;
  if (isBookName(name)) return FileKind.book;
  if (isImageName(name)) return FileKind.image;
  if (isVideoName(name)) return FileKind.video;
  if (TextPreview.isTextName(name)) return FileKind.text;
  return FileKind.other;
}

/// 타일 우하단에 붙일 형식 라벨(예: 'ZIP', 'PDF', 'JPG'). 없으면 ''.
String fileExtLabel(String name) {
  final String ext = extensionOf(name);
  if (ext.isEmpty) return '';
  return ext.substring(1).toUpperCase();
}

/// 외부 앱 연결에 쓸 MIME 타입.
String mimeTypeForName(String name) {
  final String ext = extensionOf(name);
  switch (ext) {
    case '.zip':
      return 'application/zip';
    case '.cbz':
      return 'application/x-cbz';
    case '.rar':
      return 'application/vnd.rar';
    case '.cbr':
      return 'application/x-cbr';
    case '.7z':
      return 'application/x-7z-compressed';
    case '.pdf':
      return 'application/pdf';
    case '.jpg':
    case '.jpeg':
      return 'image/jpeg';
    case '.png':
      return 'image/png';
    case '.gif':
      return 'image/gif';
    case '.webp':
      return 'image/webp';
    case '.bmp':
      return 'image/bmp';
    case '.heic':
      return 'image/heic';
    case '.avif':
      return 'image/avif';
    case '.mp4':
    case '.m4v':
      return 'video/mp4';
    case '.mkv':
      return 'video/x-matroska';
    case '.webm':
      return 'video/webm';
    case '.avi':
      return 'video/x-msvideo';
    case '.mov':
      return 'video/quicktime';
    case '.3gp':
      return 'video/3gpp';
    case '.3g2':
      return 'video/3gpp2';
    case '.ts':
    case '.m2ts':
    case '.mts':
    case '.m2t':
      return 'video/mp2t';
    case '.flv':
      return 'video/x-flv';
    case '.f4v':
      return 'video/x-f4v';
    case '.wmv':
      return 'video/x-ms-wmv';
    case '.asf':
      return 'video/x-ms-asf';
    case '.mpg':
    case '.mpeg':
    case '.mpe':
    case '.m1v':
    case '.m2v':
    case '.mpv':
      return 'video/mpeg';
    case '.vob':
      return 'video/dvd';
    case '.ogv':
    case '.ogg':
      return 'video/ogg';
    case '.rm':
      return 'application/vnd.rn-realmedia';
    case '.rmvb':
      return 'application/vnd.rn-realmedia-vbr';
    case '.divx':
      return 'video/divx';
    case '.mxf':
      return 'application/mxf';
    case '.qt':
      return 'video/quicktime';
    case '.dv':
      return 'video/x-dv';
    case '.amv':
      return 'video/x-amv';
    case '.wtv':
      return 'video/x-ms-wtv';
    case '.txt':
      return 'text/plain';
    case '.json':
      return 'application/json';
    case '.xml':
      return 'application/xml';
    case '.html':
      return 'text/html';
    case '.css':
      return 'text/css';
    case '.js':
      return 'text/javascript';
    case '.csv':
      return 'text/csv';
    case '.md':
      return 'text/markdown';
    default:
      return 'application/octet-stream';
  }
}

/// 갤러리모드 스태거드 배치에 쓰는 타일 세로/가로 비.
///
/// 폴더는 정사각형, 책은 표지처럼 세로로 길고, 영상은 가로로 넓다.
double tileAspectFor(FileKind kind) => switch (kind) {
  FileKind.folder => 1.0,
  FileKind.book => 1.45,
  FileKind.text => 1.12,
  FileKind.video => 0.72,
  FileKind.image => 1.0,
  FileKind.other => 1.0,
};
