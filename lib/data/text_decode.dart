import 'dart:convert';

import 'package:flutter/services.dart';

const MethodChannel _kIoChannel = MethodChannel('laf/io');

/// Best-effort text decoding for arbitrary byte blobs.
///
/// Decision order (see [decode]):
/// 1. BOM sniffing: UTF-8 / UTF-16LE / UTF-16BE.
/// 2. Strict UTF-8.
/// 3. Platform channel `laf/io.decodeText` with charset `EUC-KR`.
/// 4. `latin1` (ISO-8859-1) as a lossless byte-preserving fallback.
///
/// Nothing here ever throws: whatever could be decoded is returned.
class TextDecode {
  TextDecode._();

  static String _lastEncoding = 'utf-8';

  /// Encoding name used by the most recent [decode] call on this isolate.
  ///
  /// One of `'utf-8'`, `'utf-16le'`, `'utf-16be'`, `'euc-kr'` or `'latin1'`.
  static String get lastEncoding => _lastEncoding;

  /// Decodes [bytes] into a [String], never throwing.
  static Future<String> decode(Uint8List bytes) async {
    if (bytes.isEmpty) {
      _lastEncoding = 'utf-8';
      return '';
    }

    // 1. Byte order marks.
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      _lastEncoding = 'utf-8';
      return utf8.decode(bytes.sublist(3), allowMalformed: true);
    }
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      _lastEncoding = 'utf-16le';
      return _decodeUtf16(bytes, 2, littleEndian: true);
    }
    if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      _lastEncoding = 'utf-16be';
      return _decodeUtf16(bytes, 2, littleEndian: false);
    }

    // 2. Strict UTF-8.
    try {
      final String text = const Utf8Decoder(allowMalformed: false).convert(bytes);
      _lastEncoding = 'utf-8';
      return text;
    } on FormatException {
      // Not valid UTF-8; try the platform decoder next.
    }

    // 3. Platform channel (EUC-KR / CP949). Unavailable on desktop tests and
    // any embedder without the plugin: treat every failure as "no opinion".
    try {
      final String? text = await _kIoChannel.invokeMethod<String>(
        'decodeText',
        <String, dynamic>{'bytes': bytes, 'charset': 'EUC-KR'},
      );
      if (text != null) {
        _lastEncoding = 'euc-kr';
        return text;
      }
    } catch (_) {
      // MissingPluginException / PlatformException / anything else.
    }

    // 4. Latin-1: every byte maps to one code point, so it cannot fail.
    _lastEncoding = 'latin1';
    return latin1.decode(bytes);
  }

  static String _decodeUtf16(
    Uint8List bytes,
    int start, {
    required bool littleEndian,
  }) {
    final int available = bytes.length - start;
    final int count = available <= 0 ? 0 : available ~/ 2;
    final List<int> units = List<int>.filled(count, 0);
    for (int i = 0; i < count; i++) {
      final int low = bytes[start + i * 2];
      final int high = bytes[start + i * 2 + 1];
      units[i] = littleEndian ? (low | (high << 8)) : ((low << 8) | high);
    }
    // String.fromCharCodes keeps surrogate pairs intact (UTF-16 code units).
    return String.fromCharCodes(units);
  }
}
