import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/book_document.dart';
import 'package:laf_gallery/data/cover_cache.dart';

import 'pdf_fixture.dart';

/// PNG 시그니처(89 50 4E 47).
bool _isPng(Uint8List bytes) =>
    bytes.length > 8 &&
    bytes[0] == 0x89 &&
    bytes[1] == 0x50 &&
    bytes[2] == 0x4E &&
    bytes[3] == 0x47;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('laf_pdf');
    // pdfrx는 임시 폴더(path_provider)를 쓴다 — 테스트에선 채널을 흉내 낸다.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall call) async => dir.path,
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      null,
    );
  });

  tearDown(() {
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } catch (_) {
      // 네이티브가 파일을 잡고 있으면 실패할 수 있다.
    }
  });

  test('PDF를 열면 페이지 수가 맞고 각 페이지를 PNG로 렌더한다', () async {
    final String path = writePdf(dir, 'doc.pdf', 3);
    final BookDocument doc = await openBookDocument(path);
    addTearDown(doc.dispose);

    expect(doc.pageCount, 3);
    expect(doc.title, 'doc.pdf');

    // 렌더는 1600px PNG라 테스트 환경에선 느리다 — 한 페이지만 확인한다.
    final Uint8List bytes = await doc.pageBytes(0);
    expect(bytes, isNotEmpty);
    expect(_isPng(bytes), isTrue);
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('모든 페이지가 실제 내용으로 렌더된다(빈/검은 화면 아님)', () async {
    final String path = writePdf(dir, 'multi.pdf', 3);
    final BookDocument doc = await openBookDocument(path);
    addTearDown(doc.dispose);

    final List<Uint8List> pixels = <Uint8List>[];
    for (int i = 0; i < 3; i++) {
      pixels.add(await _rawPixels(await doc.pageBytes(i)));
    }
    // 각 페이지에 글자가 그려져 있어야 한다(빈 페이지면 검은 픽셀이 거의 없다).
    for (int i = 0; i < 3; i++) {
      expect(_darkCount(pixels[i]), greaterThan(30),
          reason: '$i 페이지가 비어 있음(빈 페이지 렌더)');
    }
    // 페이지마다 내용이 달라야 한다(전부 첫 장이면 실패).
    expect(pixels[0], isNot(equals(pixels[1])));
    expect(pixels[1], isNot(equals(pixels[2])));
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('표지 캐시가 PDF 첫 페이지를 렌더한다', () async {
    final String path = writePdf(dir, 'cover.pdf', 2);
    final Directory cacheDir =
        Directory('${dir.path}${Platform.pathSeparator}covers');
    await CoverCache.init(cacheDir);

    final File pdf = File(path);
    final String? cover = await CoverCache.instance.coverFor(
      path,
      mtimeMs: pdf.lastModifiedSync().millisecondsSinceEpoch,
      sizeBytes: pdf.lengthSync(),
    );
    expect(cover, isNotNull);
    final File f = File(cover!);
    expect(f.existsSync(), isTrue);
    expect(_isPng(f.readAsBytesSync()), isTrue);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('깨진 PDF는 예외를 던진다(삼키지 않음)', () async {
    final File bad = File('${dir.path}${Platform.pathSeparator}bad.pdf')
      ..writeAsBytesSync(Uint8List.fromList(<int>[1, 2, 3, 4, 5]));
    await expectLater(openBookDocument(bad.path), throwsA(anything));
  }, timeout: const Timeout(Duration(minutes: 3)));
}

/// PNG 바이트를 RGBA 픽셀로 푼다.
Future<Uint8List> _rawPixels(Uint8List png) async {
  final ui.Codec codec = await ui.instantiateImageCodec(png);
  final ui.FrameInfo frame = await codec.getNextFrame();
  final ByteData? data =
      await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
  frame.image.dispose();
  codec.dispose();
  final Uint8List out = data!.buffer
      .asUint8List(data.offsetInBytes, data.lengthInBytes);
  return out;
}

/// 어두운(글자) 픽셀 수.
int _darkCount(Uint8List rgba) {
  int n = 0;
  for (int i = 0; i + 3 < rgba.length; i += 4) {
    if (rgba[i] < 128 && rgba[i + 1] < 128 && rgba[i + 2] < 128) n++;
  }
  return n;
}
