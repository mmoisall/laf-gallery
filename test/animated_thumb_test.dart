import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/widgets/animated_thumb.dart';

late ui.Image _sharedImage;

/// 테스트용 가짜 소스. 실제 코덱 대신 미리 만든 이미지를 복제해 돌려준다.
AnimatedThumbSource _fakeSource({
  int frameCount = 4,
  Duration frameDuration = const Duration(milliseconds: 40),
  int byteLength = 1024,
  Duration? totalDuration,
  VoidCallback? onDispose,
}) {
  return AnimatedThumbSource(
    frameCount: frameCount,
    totalDuration: totalDuration ?? frameDuration * frameCount,
    byteLength: byteLength,
    firstFrame: AnimatedThumbFrame(_sharedImage.clone(), frameDuration),
    nextFrame: () async =>
        AnimatedThumbFrame(_sharedImage.clone(), frameDuration),
    dispose: onDispose,
  );
}

Widget _host(Widget child) =>
    MaterialApp(home: Scaffold(body: Center(child: child)));

/// 1x1, 2프레임(검정/흰색) GIF89a 바이트.
Uint8List _animatedGifBytes() => Uint8List.fromList(<int>[
      0x47, 0x49, 0x46, 0x38, 0x39, 0x61, // GIF89a
      0x01, 0x00, // width 1
      0x01, 0x00, // height 1
      0x80, // GCT 있음, 2색
      0x00, 0x00, // 배경색, 종횡비
      0x00, 0x00, 0x00, // 색0 검정
      0xFF, 0xFF, 0xFF, // 색1 흰색
      0x21, 0xFF, 0x0B, // 애플리케이션 확장
      0x4E, 0x45, 0x54, 0x53, 0x43, 0x41, 0x50, 0x45, 0x32, 0x2E, 0x30,
      0x03, 0x01, 0x00, 0x00, 0x00, // 무한 반복
      // 프레임 0
      0x21, 0xF9, 0x04, 0x04, 0x0A, 0x00, 0x00, 0x00,
      0x2C, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00,
      0x02, 0x02, 0x44, 0x01, 0x00,
      // 프레임 1
      0x21, 0xF9, 0x04, 0x04, 0x0A, 0x00, 0x00, 0x00,
      0x2C, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00,
      0x02, 0x02, 0x4C, 0x01, 0x00,
      0x3B, // 트레일러
    ]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    _sharedImage = await createTestImage(width: 2, height: 2);
  });

  setUp(() {
    AnimatedThumbBudget.instance.debugReset();
    AnimatedThumb.debugDecoderOverride = null;
  });

  tearDown(() {
    AnimatedThumb.debugDecoderOverride = null;
    AnimatedThumbBudget.instance.debugReset();
  });

  group('AnimatedThumbPolicy.planFor', () {
    test('프레임이 1장이면 정지', () {
      expect(
        AnimatedThumbPolicy.planFor(
          byteLength: 100,
          frameCount: 1,
          totalDuration: const Duration(seconds: 1),
        ),
        AnimatedThumbPlan.staticOnly,
      );
    });

    test('4MB를 넘으면 정지', () {
      expect(
        AnimatedThumbPolicy.planFor(
          byteLength: AnimatedThumbPolicy.maxAutoPlayBytes + 1,
          frameCount: 10,
          totalDuration: const Duration(seconds: 1),
        ),
        AnimatedThumbPlan.staticOnly,
      );
    });

    test('4MB 이하면 전체 재생', () {
      expect(
        AnimatedThumbPolicy.planFor(
          byteLength: AnimatedThumbPolicy.maxAutoPlayBytes,
          frameCount: 10,
          totalDuration: const Duration(seconds: 1),
        ),
        AnimatedThumbPlan.playFull,
      );
    });

    test('120프레임을 넘으면 부분 재생', () {
      expect(
        AnimatedThumbPolicy.planFor(
          byteLength: 1000,
          frameCount: AnimatedThumbPolicy.maxFullFrames + 1,
          totalDuration: const Duration(seconds: 1),
        ),
        AnimatedThumbPlan.playPartial,
      );
    });

    test('8초를 넘으면 부분 재생', () {
      expect(
        AnimatedThumbPolicy.planFor(
          byteLength: 1000,
          frameCount: 10,
          totalDuration:
              AnimatedThumbPolicy.maxFullDuration + const Duration(milliseconds: 1),
        ),
        AnimatedThumbPlan.playPartial,
      );
    });

    test('경계값은 전체 재생', () {
      expect(
        AnimatedThumbPolicy.planFor(
          byteLength: 1000,
          frameCount: AnimatedThumbPolicy.maxFullFrames,
          totalDuration: AnimatedThumbPolicy.maxFullDuration,
        ),
        AnimatedThumbPlan.playFull,
      );
    });
  });

  testWidgets('shedding이면 재생을 시작하지 않는다', (WidgetTester tester) async {
    final AnimatedThumbBudget budget = AnimatedThumbBudget.instance;
    budget.sheddingOverride = true;
    AnimatedThumb.debugDecoderOverride = (String path, int? w) async =>
        _fakeSource();

    await tester.pumpWidget(_host(const AnimatedThumb(path: '/tmp/a.gif')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(budget.activeCount, 0);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('maxConcurrent가 0이면 모두 정지', (WidgetTester tester) async {
    final AnimatedThumbBudget budget = AnimatedThumbBudget.instance;
    budget.sheddingOverride = false;
    budget.maxConcurrent = 0;
    AnimatedThumb.debugDecoderOverride = (String path, int? w) async =>
        _fakeSource();

    await tester.pumpWidget(_host(
      const Row(
        children: <Widget>[
          AnimatedThumb(path: '/tmp/a.gif'),
          AnimatedThumb(path: '/tmp/b.gif'),
        ],
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(budget.activeCount, 0);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('maxConcurrent=1이면 둘 중 하나만 활성', (WidgetTester tester) async {
    final AnimatedThumbBudget budget = AnimatedThumbBudget.instance;
    budget.sheddingOverride = false;
    budget.maxConcurrent = 1;
    AnimatedThumb.debugDecoderOverride = (String path, int? w) async =>
        _fakeSource();

    await tester.pumpWidget(_host(
      const Row(
        children: <Widget>[
          AnimatedThumb(path: '/tmp/a.gif'),
          AnimatedThumb(path: '/tmp/b.gif'),
        ],
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(budget.activeCount, 1);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('앞 타일이 사라지면 대기하던 타일이 이어받는다', (WidgetTester tester) async {
    final AnimatedThumbBudget budget = AnimatedThumbBudget.instance;
    budget.sheddingOverride = false;
    budget.maxConcurrent = 1;
    AnimatedThumb.debugDecoderOverride = (String path, int? w) async =>
        _fakeSource();

    await tester.pumpWidget(_host(
      const Column(
        children: <Widget>[
          AnimatedThumb(path: '/tmp/a.gif'),
          AnimatedThumb(path: '/tmp/b.gif'),
        ],
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(budget.activeCount, 1);

    await tester.pumpWidget(_host(const AnimatedThumb(path: '/tmp/b.gif')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(budget.activeCount, 1);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('실제 GIF 파일의 첫장을 그린다', (WidgetTester tester) async {
    final Directory dir = Directory.systemTemp.createTempSync('laf_thumb');
    final File file = File('${dir.path}${Platform.pathSeparator}anim.gif');
    file.writeAsBytesSync(_animatedGifBytes());

    final AnimatedThumbBudget budget = AnimatedThumbBudget.instance;
    // 재생 타이머가 실제 시계와 섞이지 않도록 정지 상태에서 첫장만 확인한다.
    budget.sheddingOverride = true;
    AnimatedThumb.debugDecoderOverride = null;

    await tester.runAsync(() async {
      await tester.pumpWidget(_host(AnimatedThumb(path: file.path)));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();

    final Finder finder = find.byType(RawImage);
    expect(finder, findsOneWidget);
    final RawImage raw = tester.widget<RawImage>(finder);
    expect(raw.image, isNotNull);
    expect(raw.image!.width, greaterThan(0));

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    dir.deleteSync(recursive: true);
  });
}
