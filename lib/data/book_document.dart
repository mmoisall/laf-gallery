import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:pdfrx/pdfrx.dart';

import 'archive_utils.dart';
import 'comic_source.dart';
import 'rar_comic_source.dart';
import 'seven_zip_comic_source.dart';
import 'zip_comic_source.dart';

/// 통합 책 문서(zip/cbz, rar/cbr, 7z/cb7, pdf).
abstract class BookDocument {
  String get title;

  int get pageCount;

  /// Source entry path for an archive page; null when pages have no names.
  String? pageName(int index);

  /// [index] 페이지의 표시용 바이트. pdf는 렌더된 PNG 이미지 바이트.
  Future<Uint8List> pageBytes(int index);

  Future<void> dispose();
}

const Set<String> _bookExtensions = <String>{
  '.zip',
  '.cbz',
  '.rar',
  '.cbr',
  '.7z',
  '.cb7',
  '.pdf',
};

/// [path]가 지원하는 책 파일인지(대소문자 무시).
bool isBookPath(String path) => _bookExtensions.contains(lowerExtension(path));

/// [path]를 종류에 맞는 [BookDocument]로 연다.
///
/// 열기 실패/암호 필요는 예외를 그대로 던진다.
Future<BookDocument> openBookDocument(String path, {String? password}) async {
  switch (lowerExtension(path)) {
    case '.zip':
    case '.cbz':
      return _ComicBookDocument(await ZipComicSource.open(path));
    case '.rar':
    case '.cbr':
      return _ComicBookDocument(
        await RarComicSource.open(path, password: password),
      );
    case '.7z':
    case '.cb7':
      return _ComicBookDocument(await SevenZipComicSource.open(path));
    case '.pdf':
      return PdfBookDocument.open(path, password: password);
    default:
      throw FormatException('지원하지 않는 책 파일입니다: $path');
  }
}

/// [ComicSource]를 [BookDocument]로 감싼다.
class _ComicBookDocument extends BookDocument {
  final ComicSource _source;

  _ComicBookDocument(this._source);

  @override
  String get title => _source.title;

  @override
  int get pageCount => _source.pageCount;
  @override
  String? pageName(int index) => _source.pageName(index);

  @override
  Future<Uint8List> pageBytes(int index) => _source.pageBytes(index);

  @override
  Future<void> dispose() async {
    try {
      await _source.dispose();
    } catch (_) {
      // dispose는 안전하게: 실패해도 조용히 넘어간다.
    }
  }
}

/// pdfrx로 페이지를 이미지로 렌더하는 PDF 문서.
class PdfBookDocument extends BookDocument {
  /// 렌더 목표 가로 픽셀(세로는 원본 비율 유지).
  static const double renderTargetWidth = 1600;
  static const int _renderTargetWidthPx = 1600;

  final PdfDocument _document;
  @override
  final String title;

  PdfBookDocument._(this._document, this.title);

  static Future<PdfBookDocument> open(String path, {String? password}) async {
    await pdfrxFlutterInitialize();
    final PdfDocument document;
    try {
      document = await PdfDocument.openFile(
        path,
        passwordProvider: password == null ? null : () async => password,
        // 점진 로딩을 쓰면 아직 로드되지 않은 페이지를 '빈 페이지'로 렌더해서
        // 첫 장 말고는 검은/빈 화면이 나온다 -> 처음부터 전부 로드한다.
        useProgressiveLoading: false,
      );
    } on PdfPasswordException catch (e) {
      // 화면이 '비밀번호 입력'을 띄울 수 있게 공통 예외로 바꿔 던진다.
      throw PasswordRequiredException(e.message);
    }
    return PdfBookDocument._(document, baseName(path));
  }

  @override
  int get pageCount => _document.pages.length;
  @override
  String? pageName(int index) => null;

  @override
  Future<Uint8List> pageBytes(int index) async {
    final PdfPage page = await _document.pages[index].ensureLoaded();
    final double width = page.width > 0 ? page.width : renderTargetWidth;
    final double height = page.height > 0 ? page.height : renderTargetWidth;
    final double scale = renderTargetWidth / width;
    final PdfImage? rendered = await page.render(
      fullWidth: renderTargetWidth,
      fullHeight: height * scale,
    );
    if (rendered == null) {
      throw StateError('페이지를 렌더하지 못했습니다: ${index + 1}');
    }
    ui.Image? decoded;
    try {
      decoded = await rendered.createImage(
        pixelSizeThreshold: _renderTargetWidthPx,
      );
      final ByteData? data = await decoded.toByteData(
        format: ui.ImageByteFormat.png,
      );
      if (data == null) {
        throw StateError('페이지 이미지를 만들지 못했습니다: ${index + 1}');
      }
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      decoded?.dispose();
      rendered.dispose();
    }
  }

  @override
  Future<void> dispose() async {
    try {
      await _document.dispose();
    } catch (_) {
      // dispose는 안전하게.
    }
  }
}
