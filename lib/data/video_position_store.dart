import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

/// 동영상별 마지막 재생 위치를 기억한다.
///
/// SharedPreferences 키는 `videoPos:<path>`, 값은 밀리초(ms) 정수다.
/// 경로가 바뀌면(캐시 재생성 등) 이어보기가 되지 않는 것은 의도된 동작이다.
class VideoPositionStore {
  VideoPositionStore({Future<SharedPreferences> Function()? prefs})
    : _prefs = prefs ?? SharedPreferences.getInstance;

  /// 앱 전역에서 쓰는 인스턴스.
  static final VideoPositionStore instance = VideoPositionStore();

  static const String keyPrefix = 'videoPos:';

  /// 이 위치보다 짧으면 이어보기로 치지 않는다(처음부터).
  static const Duration minResume = Duration(seconds: 5);

  /// 길이의 이 비율 이상이면 끝까지 본 것으로 보고 처음부터 재생한다.
  static const double endFraction = 0.95;

  final Future<SharedPreferences> Function() _prefs;

  /// 경로 하나의 prefs 키.
  static String keyFor(String path) => '$keyPrefix$path';

  /// 저장된 위치(없으면 null).
  Future<Duration?> load(String path) async {
    if (path.isEmpty) return null;
    final SharedPreferences p = await _prefs();
    final int? ms = p.getInt(keyFor(path));
    if (ms == null || ms <= 0) return null;
    return Duration(milliseconds: ms);
  }

  /// 위치를 저장한다(0 이하는 저장하지 않는다).
  Future<void> save(String path, Duration position) async {
    if (path.isEmpty || position.inMilliseconds <= 0) return;
    final SharedPreferences p = await _prefs();
    await p.setInt(keyFor(path), position.inMilliseconds);
  }

  /// 저장된 위치를 지운다.
  Future<void> clear(String path) async {
    if (path.isEmpty) return;
    final SharedPreferences p = await _prefs();
    await p.remove(keyFor(path));
  }

  /// 저장 위치를 실제로 seek할 값으로 바꾼다.
  ///
  /// 5초 미만은 처음부터 보고, 길이의 95% 이상은 끝까지 본 것으로 본다.
  /// [duration]을 아직 모르면 복원하지 않는다.
  static Duration? resumePosition(Duration? saved, Duration duration) {
    if (saved == null || saved.inMilliseconds <= 0) return null;
    if (duration.inMilliseconds <= 0) return null;
    if (saved < minResume) return null;
    if (saved.inMilliseconds >= duration.inMilliseconds * endFraction) {
      return null;
    }
    return saved;
  }
}
