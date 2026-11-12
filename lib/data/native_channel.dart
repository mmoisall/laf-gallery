import 'package:flutter/services.dart';

/// `laf/io` 채널의 단일 소유자.
///
/// 여러 화면이 같은 채널에 대해 [MethodChannel.setMethodCallHandler]를
/// 각자 걸고 지우면 서로의 수신을 덮어쓴다(예: 리더가 dispose하며 핸들러를
/// null로 만들어 바로가기 콜백이 유실됨). 이 클래스가 핸들러를 한 번만
/// 설치하고, 수신 메서드를 리스너 목록으로 라우팅한다.
class NativeChannel {
  static const MethodChannel channel = MethodChannel('laf/io');

  static final List<void Function(String direction)> _volumeListeners =
      <void Function(String direction)>[];
  static final List<void Function(Object? payload)> _pinnedListeners =
      <void Function(Object? payload)>[];

  static bool _installed = false;

  /// 볼륨키 콜백 구독(여러 개 등록 가능).
  static void addVolumeListener(void Function(String direction) cb) {
    if (!_volumeListeners.contains(cb)) _volumeListeners.add(cb);
    ensureInstalled();
  }

  static void removeVolumeListener(void Function(String direction) cb) {
    _volumeListeners.remove(cb);
  }

  /// 네이티브가 보낸 pinnedOpen 요청(경로 문자열 또는 {path, mode})을 받는
  /// 콜백 등록(ExternalOpen이 사용).
  static void addPinnedListener(void Function(Object? payload) cb) {
    if (!_pinnedListeners.contains(cb)) _pinnedListeners.add(cb);
    ensureInstalled();
  }

  static void removePinnedListener(void Function(Object? payload) cb) {
    _pinnedListeners.remove(cb);
  }

  /// 채널 핸들러를 (다시) 설치한다. 최초 호출 시에만 실제 설치.
  static void ensureInstalled() {
    if (_installed) return;
    _installed = true;
    channel.setMethodCallHandler(_onCall);
    // 콜드 스타트 중 Dart 수신자가 생기기 전에 도착한 바로가기 요청을 플러시.
    channel.invokeMethod<void>('attachPinnedOpens').catchError((Object _) {});
  }

  static Future<void> _onCall(MethodCall call) async {
    switch (call.method) {
      case 'onVolumeKey':
        final String? dir = call.arguments as String?;
        if (dir == null) break;
        for (final void Function(String) cb
            in List<void Function(String)>.of(_volumeListeners)) {
          cb(dir);
        }
        break;
      case 'pinnedOpen':
        final Object? args = call.arguments;
        if (args is! String && args is! Map) break;
        for (final void Function(Object?) cb
            in List<void Function(Object?)>.of(_pinnedListeners)) {
          cb(args);
        }
        break;
    }
  }

  /// 테스트용: 설치 해제 + 리스너 초기화.
  static void dispose() {
    channel.setMethodCallHandler(null);
    _installed = false;
    _volumeListeners.clear();
    _pinnedListeners.clear();
  }
}
