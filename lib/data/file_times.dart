import 'package:flutter/services.dart';

/// 파일 시각 정보(생성/수정). 없는 값은 null.
class FileTimes {
  final int? modifiedMs;
  final int? createdMs;

  const FileTimes({this.modifiedMs, this.createdMs});

  @override
  String toString() => 'FileTimes(modifiedMs: $modifiedMs, createdMs: $createdMs)';
}

const MethodChannel _channel = MethodChannel('laf/io');

/// 여러 경로의 시각 정보를 한 번에 얻는다(실패한 항목은 null 값).
/// 네이티브가 없으면(테스트/미지원) 전부 null 값을 돌려준다.
Future<List<FileTimes>> readFileTimes(List<String> paths) async {
  if (paths.isEmpty) return const <FileTimes>[];
  try {
    final List<dynamic>? raw = await _channel.invokeMethod<List<dynamic>>(
      'statTimes',
      <String, Object?>{'paths': paths},
    );
    final List<FileTimes> out = <FileTimes>[];
    for (final dynamic entry in raw ?? const <dynamic>[]) {
      final Map<dynamic, dynamic>? map = entry is Map ? entry : null;
      out.add(FileTimes(
        modifiedMs: _asInt(map?['modifiedMs']),
        createdMs: _asInt(map?['createdMs']),
      ));
    }
    // 결과 개수를 입력과 같게 맞춘다.
    while (out.length < paths.length) {
      out.add(const FileTimes());
    }
    if (out.length > paths.length) {
      out.removeRange(paths.length, out.length);
    }
    return out;
  } catch (_) {
    // 채널 미설정(테스트/미지원) 등 -> 전부 null.
    return List<FileTimes>.filled(paths.length, const FileTimes());
  }
}

int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return null;
}

/// 자세히 목록에 붙일 '수정/생성' 한 줄. 값이 없으면 빈 문자열.
String formatTimesLine({int? modifiedMs, int? createdMs}) {
  final String m = formatTimeOrEmpty(modifiedMs);
  final String c = formatTimeOrEmpty(createdMs);
  if (m.isEmpty && c.isEmpty) return '';
  final StringBuffer out = StringBuffer();
  if (m.isNotEmpty) out.write('수정 $m');
  if (c.isNotEmpty) {
    if (out.isNotEmpty) out.write('  ·  ');
    out.write('생성 $c');
  }
  return out.toString();
}

/// ms -> 'YYYY-MM-DD HH:MM'(로컬). 값이 없으면 빈 문자열.
String formatTimeOrEmpty(int? ms) {
  if (ms == null || ms <= 0) return '';
  final DateTime d = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
  String p2(int v) => v < 10 ? '0$v' : '$v';
  return '${d.year}-${p2(d.month)}-${p2(d.day)} ${p2(d.hour)}:${p2(d.minute)}';
}
