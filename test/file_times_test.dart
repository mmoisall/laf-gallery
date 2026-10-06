import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/file_times.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final MethodChannel channel = MethodChannel('laf/io');
  final TestDefaultBinaryMessenger messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('정상 응답을 매핑한다', () async {
    late MethodCall seen;
    messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
      seen = call;
      return <Map<String, Object?>>[
        <String, Object?>{
          'path': '/a.jpg',
          'modifiedMs': 100,
          'createdMs': 50,
          'sizeBytes': 10,
        },
        <String, Object?>{
          'path': '/b.jpg',
          'modifiedMs': 200,
          'createdMs': 60,
          'sizeBytes': 20,
        },
      ];
    });

    final List<FileTimes> times = await readFileTimes(<String>['/a.jpg', '/b.jpg']);

    expect(seen.method, 'statTimes');
    expect(seen.arguments, <String, Object?>{
      'paths': <String>['/a.jpg', '/b.jpg'],
    });
    expect(times.length, 2);
    expect(times[0].modifiedMs, 100);
    expect(times[0].createdMs, 50);
    expect(times[1].modifiedMs, 200);
    expect(times[1].createdMs, 60);
  });

  test('일부 항목이 null이고 개수가 입력과 같다', () async {
    messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
      return <Map<String, Object?>>[
        <String, Object?>{'path': '/ok.jpg', 'modifiedMs': 7, 'createdMs': null},
        <String, Object?>{'path': '/bad.jpg', 'modifiedMs': null, 'createdMs': null},
      ];
    });

    final List<FileTimes> times =
        await readFileTimes(<String>['/ok.jpg', '/bad.jpg', '/missing.jpg']);

    expect(times.length, 3); // 네이티브가 덜 돌려줘도 개수를 맞춘다.
    expect(times[0].modifiedMs, 7);
    expect(times[0].createdMs, isNull);
    expect(times[1].modifiedMs, isNull);
    expect(times[2].modifiedMs, isNull);
    expect(times[2].createdMs, isNull);
  });

  test('채널 미설정 시 전부 null + 무예외', () async {
    final List<FileTimes> times =
        await readFileTimes(<String>['/x', '/y', '/z']);

    expect(times.length, 3);
    for (final FileTimes t in times) {
      expect(t.modifiedMs, isNull);
      expect(t.createdMs, isNull);
    }
  });

  test('빈 입력은 빈 결과', () async {
    expect(await readFileTimes(const <String>[]), isEmpty);
  });
}
