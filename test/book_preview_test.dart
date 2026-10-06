import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/external_open.dart';
import 'package:laf_gallery/screens/book_preview_screen.dart';

/// 1x1 투명 PNG (책 첫장 픽스처).
final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg==',
);

/// 이름 있는 항목들을 담은 zip 바이트.
Uint8List _buildZip(Map<String, List<int>> files) {
  final Archive archive = Archive();
  files.forEach((String name, List<int> data) {
    archive.addFile(ArchiveFile.bytes(name, data));
  });
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

/// 화면이 넉넉히 보이도록 큰 표면에 위젯을 올린다.
Future<void> _pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(1000, 2000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: child));
}

/// 실제 파일 IO(FutureBuilder)가 끝날 때까지 프레임을 돌린다.
Future<void> _settleIO(WidgetTester tester) async {
  for (int i = 0; i < 25; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty) return;
  }
}

/// 버튼을 누르고 (플랫폼 채널 future 포함) 스낵바 등장까지 프레임을 돌린다.
Future<void> _tap(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pump();
  // 채널 핸들러가 없는 환경에서는 응답이 실제 이벤트 루프로 전달되므로
  // 한 번 실시간 대기를 넣어 준다.
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 30)),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 800));
}

/// 스낵바 수명(4초)을 넘겨 타이머를 정리한다.
Future<void> _drainSnackBars(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('laf_book_preview');
    // 채널이 없는(=핸들러 없는) 테스트 환경을 보장한다.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ExternalOpen.channel, null);
  });

  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  String p(String name) => '${dir.path}${Platform.pathSeparator}$name';

  testWidgets('텍스트 파일: 내용 일부와 두 버튼이 보인다', (WidgetTester tester) async {
    final File file = File(p('sample.txt'));
    file.writeAsStringSync(
      List<String>.generate(30, (int i) => 'line ${i.toString().padLeft(2, '0')}')
          .join('\n'),
    );
    await _pump(
      tester,
      BookPreviewScreen(
        path: file.path,
        name: 'sample.txt',
        sizeBytes: file.lengthSync(),
        mtimeMs: file.lastModifiedSync().millisecondsSinceEpoch,
      ),
    );
    await _settleIO(tester);

    expect(find.textContaining('line 00'), findsOneWidget);
    expect(find.textContaining('line 19'), findsOneWidget);
    expect(find.textContaining('line 20'), findsNothing);
    expect(find.text('리딩모드로 열기'), findsOneWidget);
    expect(find.text('연결프로그램'), findsOneWidget);
    expect(find.text('갤러리모드로 열기'), findsNothing);
    expect(find.textContaining('일부만'), findsNothing);
  });

  testWidgets('책파일: 갤러리/리딩 콜백이 탭하면 호출된다', (WidgetTester tester) async {
    final File book = File(p('book.cbz'));
    book.writeAsBytesSync(_buildZip(<String, List<int>>{'p1.png': _png}));

    int gallery = 0;
    int reading = 0;
    await _pump(
      tester,
      BookPreviewScreen(
        path: book.path,
        name: 'book.cbz',
        sizeBytes: book.lengthSync(),
        mtimeMs: book.lastModifiedSync().millisecondsSinceEpoch,
        onOpenGallery: (BuildContext context) async {
          gallery++;
        },
        onOpenReading: (BuildContext context) async {
          reading++;
        },
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('갤러리모드로 열기'), findsOneWidget);
    expect(find.text('리딩모드로 열기'), findsOneWidget);
    expect(find.text('연결프로그램'), findsOneWidget);
    expect(find.text('바로가기'), findsOneWidget);

    await tester.tap(find.text('갤러리모드로 열기'));
    await tester.pump();
    expect(gallery, 1);

    await tester.tap(find.text('리딩모드로 열기'));
    await tester.pump();
    expect(reading, 1);
  });

  testWidgets('콜백이 null이면 안내만 하고 예외가 나지 않는다', (WidgetTester tester) async {
    await _pump(
      tester,
      const BookPreviewScreen(path: 'C:/nope/book.cbz', name: 'book.cbz'),
    );
    await tester.pump();
    await tester.pump();

    await _tap(tester, '갤러리모드로 열기');
    expect(tester.takeException(), isNull);
    expect(find.text('갤러리모드로 열기 기능이 아직 연결되어 있지 않습니다.'), findsOneWidget);
    await _drainSnackBars(tester);

    await _tap(tester, '리딩모드로 열기');
    expect(tester.takeException(), isNull);
    expect(find.text('리딩모드로 열기 기능이 아직 연결되어 있지 않습니다.'), findsOneWidget);
    await _drainSnackBars(tester);
  });

  testWidgets('채널이 없어도 연결프로그램은 크래시하지 않는다', (WidgetTester tester) async {
    await _pump(
      tester,
      const BookPreviewScreen(path: 'C:/nope/book.cbz', name: 'book.cbz'),
    );
    await tester.pump();
    await tester.pump();

    await _tap(tester, '연결프로그램');

    expect(tester.takeException(), isNull);
    expect(find.text('이 파일을 열 수 있는 앱을 찾지 못했습니다.'), findsOneWidget);
    await _drainSnackBars(tester);
  });

  testWidgets('채널이 없어도 바로가기는 크래시하지 않는다', (WidgetTester tester) async {
    await _pump(
      tester,
      const BookPreviewScreen(path: 'C:/nope/book.cbz', name: 'book.cbz'),
    );
    await tester.pump();
    await tester.pump();

    await _tap(tester, '바로가기');

    expect(tester.takeException(), isNull);
    expect(find.text('이 기기에서는 홈 화면 바로가기를 지원하지 않습니다.'), findsOneWidget);
    await _drainSnackBars(tester);
  });
}
