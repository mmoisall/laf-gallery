import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/apk_icon.dart';
import 'package:laf_gallery/data/native_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final TestDefaultBinaryMessenger messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    ApkIcon.clear();
    messenger.setMockMethodCallHandler(NativeChannel.channel, null);
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(NativeChannel.channel, null);
    ApkIcon.clear();
  });

  test('APK 아이콘 바이트를 받아 캐시한다', () async {
    int calls = 0;
    final Uint8List icon = Uint8List.fromList(<int>[137, 80, 78, 71]);
    messenger.setMockMethodCallHandler(NativeChannel.channel, (
      MethodCall call,
    ) async {
      expect(call.method, 'apkIcon');
      expect(call.arguments, <String, Object?>{'path': '/tmp/app.apk'});
      calls++;
      return icon;
    });

    expect(await ApkIcon.load('/tmp/app.apk'), equals(icon));
    expect(await ApkIcon.load('/tmp/app.apk'), equals(icon));
    expect(calls, 1);
  });

  test('빈 결과/채널 오류는 null이고 재시도하지 않는다', () async {
    int calls = 0;
    messenger.setMockMethodCallHandler(NativeChannel.channel, (
      MethodCall call,
    ) async {
      calls++;
      throw PlatformException(code: 'read');
    });

    expect(await ApkIcon.load('/tmp/broken.apk'), isNull);
    expect(await ApkIcon.load('/tmp/broken.apk'), isNull);
    expect(calls, 1);
  });
}
