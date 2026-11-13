import 'dart:typed_data';

import 'native_channel.dart';

/// APK 파일에서 런처 아이콘 PNG 바이트를 읽어 온다.
///
/// APK는 이미지가 아니라 ZIP이므로 갤러리의 썸네일 경로로 디코드하면 안 된다.
/// 네이티브 `PackageManager`가 manifest/리소스만 읽어 아이콘을 꺼내고,
/// Dart 쪽에서는 앱 수명 동안 결과를 캐시한다(큰 APK 재파싱 방지).
class ApkIcon {
  ApkIcon._();

  static final Map<String, Future<Uint8List?>> _cache =
      <String, Future<Uint8List?>>{};

  static Future<Uint8List?> load(String path) {
    if (path.isEmpty) return Future<Uint8List?>.value();
    return _cache.putIfAbsent(path, () async {
      try {
        final Uint8List? bytes = await NativeChannel.channel
            .invokeMethod<Uint8List>('apkIcon', <String, Object?>{
              'path': path,
            });
        return bytes == null || bytes.isEmpty ? null : bytes;
      } catch (_) {
        // 채널 미지원(테스트/비Android), 깨진 APK, 권한 문제 등.
        return null;
      }
    });
  }

  /// 테스트/설정 초기화용.
  static void clear() => _cache.clear();
}
