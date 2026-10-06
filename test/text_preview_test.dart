import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/text_preview.dart';

const List<String> _requiredExtensions = <String>[
  '.txt', '.md', '.markdown', '.log', '.csv', '.tsv', '.json', '.yaml',
  '.yml', '.xml', '.html', '.css', '.js', '.ts', '.dart', '.py', '.java',
  '.kt', '.c', '.h', '.cpp', '.cs', '.go', '.rs', '.sh', '.bat', '.ps1',
  '.ini', '.cfg', '.conf', '.properties', '.srt', '.vtt', '.nfo', '.sql',
  '.gradle', '.toml',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;

  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('laf/io'), null);
    dir = await Directory.systemTemp.createTemp('laf_text_preview_test');
  });

  tearDown(() async {
    if (dir.existsSync()) await dir.delete(recursive: true);
  });

  test('missing file returns null', () async {
    expect(await TextPreview.load('${dir.path}/nope.txt'), isNull);
  });

  test('directory returns null', () async {
    expect(await TextPreview.load(dir.path), isNull);
  });

  test('empty file yields empty, untruncated preview', () async {
    final File file = File('${dir.path}/empty.txt');
    await file.create();
    final TextPreviewData? data = await TextPreview.load(file.path);
    expect(data, isNotNull);
    expect(data!.text, '');
    expect(data.truncated, isFalse);
    expect(data.lineCount, 0);
    expect(data.encoding, 'utf-8');
  });

  test('small file is read whole with line count', () async {
    final File file = File('${dir.path}/small.txt');
    await file.writeAsString('line1\nline2\nline3', encoding: utf8);
    final TextPreviewData data = (await TextPreview.load(file.path))!;
    expect(data.text, 'line1\nline2\nline3');
    expect(data.lineCount, 3);
    expect(data.truncated, isFalse);
    expect(data.encoding, 'utf-8');
  });

  test('decodes Korean UTF-8 preview', () async {
    final File file = File('${dir.path}/kr.txt');
    await file.writeAsString('안녕\n세계', encoding: utf8);
    final TextPreviewData data = (await TextPreview.load(file.path))!;
    expect(data.text, '안녕\n세계');
    expect(data.lineCount, 2);
    expect(data.encoding, 'utf-8');
  });

  test('large file truncates at a UTF-8-safe boundary', () async {
    const int maxBytes = 4096;
    final File file = File('${dir.path}/big.txt');
    final StringBuffer buffer = StringBuffer();
    // '가' is 3 UTF-8 bytes; pick a char count that does not divide evenly.
    for (int i = 0; i < 1400; i++) {
      buffer.write('가');
    }
    await file.writeAsString(buffer.toString(), encoding: utf8);
    expect(file.lengthSync(), greaterThan(maxBytes));

    final TextPreviewData data =
        (await TextPreview.load(file.path, maxBytes: maxBytes))!;
    expect(data.truncated, isTrue);
    expect(data.encoding, 'utf-8');

    final List<int> encoded = utf8.encode(data.text);
    expect(encoded.length, lessThanOrEqualTo(maxBytes));
    expect(encoded.length, 4095); // 1365 whole characters.
    expect(data.text, '가' * 1365);
    // Nothing was cut mid-character: re-decoding is lossless and clean.
    expect(utf8.decode(encoded), data.text);
    expect(data.text.contains('\uFFFD'), isFalse);
    expect(data.lineCount, 1);
  });

  test('truncation is also safe for UTF-8 BOM files', () async {
    const int maxBytes = 301;
    final File file = File('${dir.path}/bom.txt');
    final StringBuffer buffer = StringBuffer()..write('가' * 500);
    final List<int> payload = <int>[0xEF, 0xBB, 0xBF, ...utf8.encode('$buffer')];
    await file.writeAsBytes(payload, flush: true);

    final TextPreviewData data =
        (await TextPreview.load(file.path, maxBytes: maxBytes))!;
    expect(data.truncated, isTrue);
    expect(data.encoding, 'utf-8');
    expect(data.text, '가' * 99);
    expect(utf8.decode(utf8.encode(data.text)), data.text);
    expect(data.text.contains('\uFFFD'), isFalse);
  });

  test('CRLF and trailing whitespace are cleaned', () async {
    final File file = File('${dir.path}/crlf.txt');
    await file.writeAsString('a  \r\nb\t\r\n\r\n', encoding: utf8);
    final TextPreviewData data = (await TextPreview.load(file.path))!;
    expect(data.text, 'a\nb');
    expect(data.lineCount, 2);
  });

  test('readAll returns the whole file and empty on failure', () async {
    final File file = File('${dir.path}/read.txt');
    await file.writeAsString('안녕\nworld', encoding: utf8);
    expect(await TextPreview.readAll(file.path), '안녕\nworld');
    expect(await TextPreview.readAll('${dir.path}/missing.txt'), '');
    expect(await TextPreview.readAll(dir.path), '');
  });

  test('isTextName recognises extensions case-insensitively', () {
    expect(TextPreview.isTextName('a.txt'), isTrue);
    expect(TextPreview.isTextName('A.TXT'), isTrue);
    expect(TextPreview.isTextName('notes.Markdown'), isTrue);
    expect(TextPreview.isTextName('config.YAML'), isTrue);
    expect(TextPreview.isTextName('main.Dart'), isTrue);
    expect(TextPreview.isTextName('photo.png'), isFalse);
    expect(TextPreview.isTextName('video.mp4'), isFalse);
    expect(TextPreview.isTextName('noext'), isFalse);
    expect(TextPreview.isTextName('trailing.'), isFalse);
  });

  test('textExtensions covers the required set and is self-consistent', () {
    for (final String ext in _requiredExtensions) {
      expect(TextPreview.textExtensions, contains(ext));
      expect(TextPreview.isTextName('file$ext'), isTrue);
    }
    for (final String ext in TextPreview.textExtensions) {
      expect(ext.startsWith('.'), isTrue);
      expect(ext, ext.toLowerCase());
      expect(TextPreview.isTextName('file$ext'), isTrue);
    }
  });
}
