import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/text_decode.dart';

Uint8List _utf16(String text, {required bool littleEndian}) {
  final List<int> out = <int>[
    if (littleEndian) ...<int>[0xFF, 0xFE] else ...<int>[0xFE, 0xFF],
  ];
  for (final int unit in text.codeUnits) {
    if (littleEndian) {
      out..add(unit & 0xFF)..add((unit >> 8) & 0xFF);
    } else {
      out..add((unit >> 8) & 0xFF)..add(unit & 0xFF);
    }
  }
  return Uint8List.fromList(out);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel('laf/io');
  TestDefaultBinaryMessenger messenger() =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    // No plugin in the test host: force the "channel unavailable" path.
    messenger().setMockMethodCallHandler(channel, null);
  });

  test('decodes UTF-8 with BOM', () async {
    final Uint8List bytes = Uint8List.fromList(
      <int>[0xEF, 0xBB, 0xBF, ...utf8.encode('hello 한글')],
    );
    expect(await TextDecode.decode(bytes), 'hello 한글');
    expect(TextDecode.lastEncoding, 'utf-8');
  });

  test('decodes UTF-16LE with BOM', () async {
    final String text = '한글 hello';
    expect(await TextDecode.decode(_utf16(text, littleEndian: true)), text);
    expect(TextDecode.lastEncoding, 'utf-16le');
  });

  test('decodes UTF-16BE with BOM', () async {
    final String text = '한글 hello';
    expect(await TextDecode.decode(_utf16(text, littleEndian: false)), text);
    expect(TextDecode.lastEncoding, 'utf-16be');
  });

  test('decodes plain UTF-8 with Korean', () async {
    final Uint8List bytes = Uint8List.fromList(utf8.encode('안녕하세요 world'));
    expect(await TextDecode.decode(bytes), '안녕하세요 world');
    expect(TextDecode.lastEncoding, 'utf-8');
  });

  test('empty input decodes to empty string', () async {
    expect(await TextDecode.decode(Uint8List(0)), '');
    expect(TextDecode.lastEncoding, 'utf-8');
  });

  test('invalid UTF-8 with channel unavailable falls back without throwing',
      () async {
    // 0xB0 0xA1 / 0xB0 0xA2 are EUC-KR '가' '나', not valid UTF-8.
    final Uint8List bytes =
        Uint8List.fromList(<int>[0xB0, 0xA1, 0xB0, 0xA2, 0xFF, 0xFE, 0x41]);
    final String text = await TextDecode.decode(bytes);
    expect(text, isNotEmpty);
    expect(TextDecode.lastEncoding, 'latin1');
    // Latin-1 is byte preserving.
    expect(text.codeUnits, bytes.toList());
  });

  test('channel exception also falls back to latin1', () async {
    messenger().setMockMethodCallHandler(channel, (MethodCall call) async {
      throw PlatformException(code: 'unavailable');
    });
    final Uint8List bytes = Uint8List.fromList(<int>[0xC0, 0xD1, 0x20, 0xB1]);
    final String text = await TextDecode.decode(bytes);
    expect(text, isNotEmpty);
    expect(TextDecode.lastEncoding, 'latin1');
  });

  test('channel is consulted with EUC-KR and its result is used', () async {
    MethodCall? seen;
    messenger().setMockMethodCallHandler(channel, (MethodCall call) async {
      seen = call;
      return '한글';
    });
    final Uint8List bytes = Uint8List.fromList(<int>[0xB0, 0xA1, 0xB0, 0xA2]);
    expect(await TextDecode.decode(bytes), '한글');
    expect(TextDecode.lastEncoding, 'euc-kr');
    expect(seen!.method, 'decodeText');
    final Map<Object?, Object?> args = seen!.arguments as Map<Object?, Object?>;
    expect(args['charset'], 'EUC-KR');
    expect(args['bytes'], bytes);
  });

  test('valid UTF-8 never hits the channel', () async {
    bool called = false;
    messenger().setMockMethodCallHandler(channel, (MethodCall call) async {
      called = true;
      return 'nope';
    });
    expect(await TextDecode.decode(Uint8List.fromList(utf8.encode('plain'))),
        'plain');
    expect(called, isFalse);
    expect(TextDecode.lastEncoding, 'utf-8');
  });
}
