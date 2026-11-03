import 'dart:io';

import 'package:permission_handler/permission_handler.dart';

import 'platform_kind.dart';

/// 안드로이드 기본 저장소 경로(`/storage`).
const String kStorageRoot = '/storage';

/// 이동식(USB·SD) 저장소 경로 목록.
///
/// 안드로이드는 볼륨마다 `/storage/<볼륨id>`로 붙는다. 내부 저장소는
/// `/storage/emulated`(+`self`)이므로 제외하고, 실제로 읽을 수 있는 폴더만
/// 남긴다. iOS에는 전체 파일 접근 개념이 없어 항상 빈 목록이다.
///
/// [root]/[entries]는 테스트용 주입이다(기본은 실제 `/storage`).
Future<List<String>> usbStoragePaths({
  String root = kStorageRoot,
  List<String>? entries,
}) async {
  if (isIOS) return const <String>[];
  List<String> names = entries ?? const <String>[];
  if (entries == null) {
    try {
      final Directory dir = Directory(root);
      if (!dir.existsSync()) return const <String>[];
      names = <String>[];
      await for (final FileSystemEntity e in dir.list(followLinks: false)) {
        final String name = e.path.split(Platform.pathSeparator).last;
        if (name.isNotEmpty) names.add(name);
      }
    } catch (_) {
      return const <String>[];
    }
  }
  final List<String> out = <String>[];
  for (final String name in names) {
    if (name.isEmpty || name.startsWith('.')) continue;
    final String lower = name.toLowerCase();
    if (lower == 'emulated' || lower == 'self') continue;
    final String path = '$root/$name';
    try {
      final Directory dir = Directory(path);
      if (!dir.existsSync()) continue;
      // 권한이 없으면 목록 조회에서 던진다(그때는 제외).
      dir.listSync(followLinks: false);
    } catch (_) {
      continue;
    }
    out.add(path);
  }
  out.sort();
  return out;
}

/// 이동식 저장소를 읽을 권한(전체 파일 접근)을 확보한다.
Future<bool> ensureStorageAccess() => DirectFsSourceAccess.request();

/// 권한 요청만 분리해 둔 얇은 래퍼(테스트에서 대체 가능).
class DirectFsSourceAccess {
  DirectFsSourceAccess._();

  static Future<bool> Function()? overrideRequest;

  static Future<bool> request() async {
    final Future<bool> Function()? override = overrideRequest;
    if (override != null) return override();
    if (isIOS) return true;
    PermissionStatus status = await Permission.manageExternalStorage.status;
    if (!status.isGranted) {
      status = await Permission.manageExternalStorage.request();
    }
    if (status.isGranted) return true;
    // 안드로이드 10 이하에서는 저장소 권한으로 충분하다.
    PermissionStatus legacy = await Permission.storage.status;
    if (!legacy.isGranted) legacy = await Permission.storage.request();
    return legacy.isGranted;
  }
}
