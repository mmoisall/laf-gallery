import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/external_open.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final MethodChannel channel = ExternalOpen.channel;
  final List<MethodCall> calls = <MethodCall>[];

  late TestDefaultBinaryMessenger messenger;

  setUp(() {
    calls.clear();
    messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
      calls.add(call);
      switch (call.method) {
        case 'openWith':
          return true;
        case 'shareUri':
          return 'content://com.laf.laf_gallery.fileprovider/shared/x.pdf';
        case 'pinShortcut':
          return true;
        case 'canPinShortcut':
          return true;
        case 'attachPinnedOpens':
          return null;
        default:
          return null;
      }
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  MethodCall lastCall(String method) =>
      calls.lastWhere((MethodCall c) => c.method == method);

  test('openWith passes all optional arguments', () async {
    final bool ok = await ExternalOpen.openWith(
      '/tmp/a.pdf',
      mimeType: 'application/pdf',
      packageName: 'com.example.b',
    );
    expect(ok, isTrue);
    expect(lastCall('openWith').arguments, <String, dynamic>{
      'filePath': '/tmp/a.pdf',
      'mimeType': 'application/pdf',
      'packageName': 'com.example.b',
    });
  });

  test('openWith omits null optionals and defaults to false', () async {
    messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
      calls.add(call);
      return null;
    });
    final bool ok = await ExternalOpen.openWith('/tmp/a.pdf');
    expect(ok, isFalse);
    expect(lastCall('openWith').arguments,
        <String, dynamic>{'filePath': '/tmp/a.pdf'});
  });

  test('shareUri returns the FileProvider uri', () async {
    final String? uri =
        await ExternalOpen.shareUri('/tmp/x.pdf', mimeType: 'application/pdf');
    expect(uri, 'content://com.laf.laf_gallery.fileprovider/shared/x.pdf');
    expect(lastCall('shareUri').arguments, <String, dynamic>{
      'filePath': '/tmp/x.pdf',
      'mimeType': 'application/pdf',
    });
  });

  test('pinShortcut passes target/package/mime', () async {
    final bool ok = await ExternalOpen.pinShortcut(
      filePath: '/tmp/a.cbz',
      label: '내 만화',
      target: 'external',
      packageName: 'com.example.viewer',
      mimeType: 'application/x-cbz',
    );
    expect(ok, isTrue);
    expect(lastCall('pinShortcut').arguments, <String, dynamic>{
      'filePath': '/tmp/a.cbz',
      'label': '내 만화',
      'target': 'external',
      'mode': 'external',
      'packageName': 'com.example.viewer',
      'mimeType': 'application/x-cbz',
    });
  });

  test('pinShortcut stores an individual open mode', () async {
    final bool ok = await ExternalOpen.pinShortcut(
      filePath: '/tmp/a.cbz',
      label: '미리보기 만화',
      target: 'laf',
      mode: PinnedOpenMode.preview,
      mimeType: 'application/x-cbz',
    );
    expect(ok, isTrue);
    expect(lastCall('pinShortcut').arguments, <String, dynamic>{
      'filePath': '/tmp/a.cbz',
      'label': '미리보기 만화',
      'target': 'laf',
      'mode': 'preview',
      'mimeType': 'application/x-cbz',
    });
  });

  test('canPinShortcut returns native value', () async {
    expect(await ExternalOpen.canPinShortcut(), isTrue);
    expect(lastCall('canPinShortcut').arguments, isNull);
  });

  test('pinnedOpens emits mode-aware requests and attaches receiver',
      () async {
    final List<PinnedOpenRequest> got = <PinnedOpenRequest>[];
    final StreamSubscription<PinnedOpenRequest> sub =
        ExternalOpen.pinnedOpens.listen(got.add);

    // Receiver registration is async fire-and-forget.
    await Future<void>.delayed(Duration.zero);
    expect(calls.any((MethodCall c) => c.method == 'attachPinnedOpens'), isTrue);

    await messenger.handlePlatformMessage(
      'laf/io',
      const StandardMethodCodec()
          .encodeMethodCall(const MethodCall('pinnedOpen', '/tmp/cold.cbz')),
      (ByteData? _) {},
    );
    await messenger.handlePlatformMessage(
      'laf/io',
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('pinnedOpen', <String, Object?>{
          'path': '/tmp/preview.cbz',
          'mode': 'preview',
        }),
      ),
      (ByteData? _) {},
    );
    await Future<void>.delayed(Duration.zero);

    expect(got.map((PinnedOpenRequest r) => r.path).toList(), <String>[
      '/tmp/cold.cbz',
      '/tmp/preview.cbz',
    ]);
    expect(got.last.mode, PinnedOpenMode.preview);
    await sub.cancel();
  });
}
