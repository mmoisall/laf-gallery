import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/seven_zip_comic_source.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final List<MethodCall> calls = <MethodCall>[];
  final Map<String, Uint8List> entries = <String, Uint8List>{
    'p2.png': Uint8List.fromList(<int>[2]),
    'p10.png': Uint8List.fromList(<int>[10]),
    'cover.jpg': Uint8List.fromList(<int>[0]),
    'readme.txt': Uint8List.fromList(<int>[9, 9]),
  };

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SevenZipComicSource.channel,
            (MethodCall call) async {
      calls.add(call);
      switch (call.method) {
        case 'list':
          return entries.keys.toList();
        case 'read':
          final Map<Object?, Object?> args =
              call.arguments as Map<Object?, Object?>;
          return entries[args['name']];
        default:
          return null;
      }
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SevenZipComicSource.channel, null);
  });

  test('이미지 항목만 골라 자연 정렬한다', () async {
    final SevenZipComicSource src = await SevenZipComicSource.open('x.7z');
    expect(src.title, 'x.7z');
    expect(src.pageCount, 3);
    expect(<String>[for (int i = 0; i < src.pageCount; i++) src.pageName(i)],
        <String>['cover.jpg', 'p2.png', 'p10.png']);
  });

  test('페이지 바이트를 한 장씩 읽고 캐시한다', () async {
    final SevenZipComicSource src = await SevenZipComicSource.open('x.7z');
    expect((await src.pageBytes(1)), <int>[2]);
    expect((await src.pageBytes(1)), <int>[2]);
    // 두 번째 호출은 캐시에서 오므로 read 호출은 한 번뿐이다.
    expect(calls.where((MethodCall c) => c.method == 'read').length, 1);
    expect((await src.pageBytes(2)), <int>[10]);
    await src.dispose();
  });

  test('이미지가 없으면 예외', () async {
    entries.clear();
    entries['readme.txt'] = Uint8List.fromList(<int>[1]);
    await expectLater(SevenZipComicSource.open('y.7z'),
        throwsA(isA<FormatException>()));
  });
}
