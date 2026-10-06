import 'dart:io';
import 'dart:typed_data';

import 'text_decode.dart';

/// A decoded, display-ready slice of a text file.
class TextPreviewData {
  /// Preview text, already cleaned (CRLF normalised, per-line trailing
  /// whitespace stripped, trailing blank lines removed).
  final String text;

  /// Encoding actually used by the decoder, e.g. `'utf-8'` or `'euc-kr'`.
  final String encoding;

  /// True when the file was larger than the preview limit.
  final bool truncated;

  /// Number of lines present in [text].
  final int lineCount;

  const TextPreviewData({
    required this.text,
    required this.encoding,
    required this.truncated,
    required this.lineCount,
  });
}

/// Thin text-file helper: preview loading, whole-file reading and text-file
/// name recognition.
class TextPreview {
  TextPreview._();

  /// Default preview read limit (64 KiB).
  static const int defaultMaxBytes = 64 * 1024;

  /// Extensions the app treats as text (lowercase, with dot).
  static const Set<String> textExtensions = <String>{
    '.txt', '.text', '.md', '.markdown', '.log', '.csv', '.tsv',
    '.json', '.jsonc', '.yaml', '.yml', '.xml', '.html', '.htm', '.xhtml',
    '.css', '.scss', '.less', '.js', '.jsx', '.mjs', '.ts', '.tsx',
    '.dart', '.py', '.java', '.kt', '.kts', '.c', '.h', '.cpp', '.cc',
    '.cxx', '.hpp', '.cs', '.go', '.rs', '.sh', '.bash', '.zsh', '.bat',
    '.cmd', '.ps1', '.ini', '.cfg', '.conf', '.properties', '.srt', '.vtt',
    '.nfo', '.sql', '.gradle', '.toml', '.env', '.diff', '.patch', '.rst',
    '.tex', '.lua', '.rb', '.php', '.pl', '.r', '.swift', '.vue',
  };

  /// Whether [name] carries one of [textExtensions] (case-insensitive).
  static bool isTextName(String name) {
    final int dot = name.lastIndexOf('.');
    if (dot < 0 || dot == name.length - 1) return false;
    return textExtensions.contains(name.substring(dot).toLowerCase());
  }

  /// Reads a preview of [filePath].
  ///
  /// Files up to [maxBytes] are read whole; larger files yield only the first
  /// [maxBytes] bytes, cut on a character boundary so no multi-byte character
  /// is broken in half. Returns `null` when the file is missing or unreadable;
  /// an empty file yields an empty [TextPreviewData].
  static Future<TextPreviewData?> load(
    String filePath, {
    int maxBytes = defaultMaxBytes,
  }) async {
    RandomAccessFile? raf;
    try {
      final File file = File(filePath);
      if (!await file.exists()) return null;
      raf = await file.open();
      final int length = await raf.length();
      final bool truncated = length > maxBytes;
      final int take = truncated ? maxBytes : length;
      Uint8List bytes = await raf.read(take);
      if (truncated) bytes = _safeCut(bytes);

      final String raw = await TextDecode.decode(bytes);
      final String text = _clean(raw);
      final int lineCount =
          text.isEmpty ? 0 : '\n'.allMatches(text).length + 1;
      return TextPreviewData(
        text: text,
        encoding: TextDecode.lastEncoding,
        truncated: truncated,
        lineCount: lineCount,
      );
    } catch (_) {
      return null;
    } finally {
      try {
        await raf?.close();
      } catch (_) {
        // Ignore close failures.
      }
    }
  }

  /// Whole-file decode for the reading-mode text viewer. Never throws;
  /// returns `''` on any failure.
  static Future<String> readAll(String filePath) async {
    try {
      final Uint8List bytes = await File(filePath).readAsBytes();
      return await TextDecode.decode(bytes);
    } catch (_) {
      return '';
    }
  }

  /// Drops a trailing fragment that would split a character.
  ///
  /// UTF-16 payloads (identified by their BOM) are kept at an even byte count;
  /// everything else has an incomplete trailing UTF-8 sequence removed.
  static Uint8List _safeCut(Uint8List bytes) {
    if (bytes.length >= 2 &&
        ((bytes[0] == 0xFF && bytes[1] == 0xFE) ||
            (bytes[0] == 0xFE && bytes[1] == 0xFF))) {
      if (bytes.length.isOdd) {
        return Uint8List.sublistView(bytes, 0, bytes.length - 1);
      }
      return bytes;
    }
    return _trimIncompleteUtf8(bytes);
  }

  /// Removes a trailing incomplete UTF-8 sequence, if any.
  static Uint8List _trimIncompleteUtf8(Uint8List bytes) {
    int i = bytes.length - 1;
    int trailing = 0;
    while (i >= 0 && (bytes[i] & 0xC0) == 0x80 && trailing < 3) {
      i--;
      trailing++;
    }
    if (i < 0) return bytes; // Only continuation bytes: leave untouched.
    final int lead = bytes[i];
    if (lead < 0x80) return bytes; // Pure ASCII tail: complete.
    final int needed;
    if ((lead & 0xE0) == 0xC0) {
      needed = 1;
    } else if ((lead & 0xF0) == 0xE0) {
      needed = 2;
    } else if ((lead & 0xF8) == 0xF0) {
      needed = 3;
    } else {
      return Uint8List.sublistView(bytes, 0, i); // Invalid lead byte.
    }
    if (trailing >= needed) return bytes;
    return Uint8List.sublistView(bytes, 0, i);
  }

  /// Normalises line endings, strips trailing blanks and trailing whitespace.
  static String _clean(String text) {
    if (text.isEmpty) return '';
    final String normalised =
        text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final String trimmedLines = normalised
        .split('\n')
        .map((String line) => line.replaceAll(RegExp(r'[ \t]+$'), ''))
        .join('\n');
    return trimmedLines.replaceFirst(RegExp(r'\n+$'), '');
  }
}
