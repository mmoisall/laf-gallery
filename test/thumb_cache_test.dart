import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/thumb_cache.dart';
import 'package:laf_gallery/widgets/animated_thumb.dart';

/// [width] x [height] 단색 PNG 바이트를 실제 인코더로 만든다.
Future<Uint8List> _makePng(int width, int height) async {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  final ui.Canvas canvas = ui.Canvas(recorder);
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = const ui.Color(0xFF3366FF),
  );
  final ui.Image image = await recorder.endRecording().toImage(width, height);
  try {
    final ByteData? data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data == null
        ? Uint8List(0)
        : Uint8List.fromList(
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
  } finally {
    image.dispose();
  }
}

const Key _fbKey = Key('fallback');

Widget _host(Widget child) => MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(width: 120, height: 120, child: child),
        ),
      ),
    );

String _path(Directory dir, String name) =>
    '${dir.path}${Platform.pathSeparator}$name';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Uint8List png;

  setUpAll(() async {
    png = await _makePng(4, 4);
  });

  setUp(() {
    root = Directory.systemTemp.createTempSync('laf_thumb_cache');
  });

  tearDown(() {
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
    } catch (_) {}
  });

  // 규칙: clamp(ceil(extent*dpr / 64) * 64, 64, 1024)
  //      = extent*dpr를 64px 단위로 올림한 값(64의 배수), 최소 64, 최대 1024.
  group('thumbBucketPx', () {
    test('extent*dpr을 64px 단위로 올림한다', () {
      expect(thumbBucketPx(300, 3), 960); // 900 -> 960
      expect(thumbBucketPx(100, 3), 320); // 300 -> 320
      expect(thumbBucketPx(64, 1), 64); // 이미 64의 배수
      expect(thumbBucketPx(65, 1), 128); // 65 -> 128
      expect(thumbBucketPx(1, 1), 64);
    });

    test('최소 64, 최대 1024로 자른다', () {
      expect(thumbBucketPx(0, 3), 64);
      expect(thumbBucketPx(-10, 2), 64);
      expect(thumbBucketPx(4000, 3), 1024); // 12000 -> 1024
      expect(thumbBucketPx(400, 3), 1024); // 1200 -> 1024
      expect(thumbBucketPx(double.infinity, 2), 1024);
    });

    test('dpr이 비정상이면 1로 본다', () {
      expect(thumbBucketPx(100, 0), 128); // 100 -> 128
      expect(thumbBucketPx(100, double.nan), 128);
    });
  });

  group('FileThumb', () {
    testWidgets('임시 PNG를 그린다(버킷 크기로 디코드)', (WidgetTester tester) async {
      final File file = File(_path(root, 'ok.png'))..writeAsBytesSync(png);
      await tester.pumpWidget(_host(FileThumb(
        path: file.path,
        extent: 100,
        fallback: const Text('FB', key: _fbKey),
      )));

      expect(find.byType(Image), findsOneWidget);
      expect(find.byKey(_fbKey), findsNothing);

      final Image widget = tester.widget<Image>(find.byType(Image));
      final ImageProvider<Object> provider = widget.image;
      expect(provider, isA<ResizeImage>());
      expect(
        (provider as ResizeImage).width,
        thumbBucketPx(100, tester.view.devicePixelRatio),
      );
      expect(widget.gaplessPlayback, isTrue);
      expect(widget.filterQuality, FilterQuality.low);

      // 큰 extent에서도 버킷은 1024를 넘지 않는다.
      await tester.pumpWidget(_host(FileThumb(path: file.path, extent: 4000)));
      final Image big = tester.widget<Image>(find.byType(Image));
      expect((big.image as ResizeImage).width, thumbBucketPx(4000, 3));
      expect((big.image as ResizeImage).width, 1024);

      // extent가 null이면 원본 크기(디코드 크기 힌트 없음).
      await tester.pumpWidget(_host(FileThumb(path: file.path)));
      expect(tester.widget<Image>(find.byType(Image)).image, isA<FileImage>());
    });

    testWidgets('없는 파일이면 fallback(무예외)', (WidgetTester tester) async {
      await tester.pumpWidget(_host(FileThumb(
        path: _path(root, 'nope.png'),
        extent: 100,
        fallback: const Text('FB', key: _fbKey),
      )));
      // 실제 파일 IO(실패)는 실제 이벤트 루프에서만 완료된다.
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump();

      expect(find.byKey(_fbKey), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('비이미지 파일이면 fallback(무예외)', (WidgetTester tester) async {
      final File file = File(_path(root, 'note.txt'))
        ..writeAsStringSync('hello');
      await tester.pumpWidget(_host(FileThumb(
        path: file.path,
        extent: 100,
        fallback: const Text('FB', key: _fbKey),
      )));

      expect(find.byKey(_fbKey), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('같은 extent 두 번 빌드 -> 이미지 캐시 재사용',
        (WidgetTester tester) async {
      final File file = File(_path(root, 'cache.png'))..writeAsBytesSync(png);
      final ImageCache cache = PaintingBinding.instance.imageCache;
      cache.clear();
      cache.clearLiveImages();

      Widget tree() => _host(Column(children: <Widget>[
            FileThumb(path: file.path, extent: 100),
            FileThumb(path: file.path, extent: 100),
          ]));

      // 실제 파일 IO + 디코드는 실제 이벤트 루프에서만 끝난다.
      Future<void> build(Widget w) async {
        await tester.runAsync(() async {
          await tester.pumpWidget(w);
          await Future<void>.delayed(const Duration(milliseconds: 250));
        });
        await tester.pump();
      }

      await build(tree());
      expect(cache.currentSize, 1); // 같은 경로 + 같은 버킷 = 한 항목

      // 트리를 비웠다가 다시 지어도 캐시는 그대로 재사용된다.
      await build(_host(const SizedBox()));
      await build(tree());
      expect(cache.currentSize, 1);

      // 버킷이 달라지면(줌) 새 항목이 생긴다.
      await build(_host(FileThumb(path: file.path, extent: 4000)));
      expect(cache.currentSize, 2);
    });

    testWidgets('GIF/WebP는 AnimatedThumb에 위임한다', (WidgetTester tester) async {
      final File file = File(_path(root, 'anim.gif'))
        ..writeAsBytesSync(<int>[0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0x3B]);
      await tester.pumpWidget(_host(FileThumb(
        path: file.path,
        extent: 100,
        fallback: const Text('FB', key: _fbKey),
      )));

      expect(find.byType(AnimatedThumb), findsOneWidget);
      expect(find.byKey(_fbKey), findsNothing);
    });

    testWidgets('없는 GIF는 fallback', (WidgetTester tester) async {
      await tester.pumpWidget(_host(FileThumb(
        path: _path(root, 'missing.gif'),
        extent: 100,
        fallback: const Text('FB', key: _fbKey),
      )));

      expect(find.byKey(_fbKey), findsOneWidget);
      expect(find.byType(AnimatedThumb), findsNothing);
    });
  });
}
