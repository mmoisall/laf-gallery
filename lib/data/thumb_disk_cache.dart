import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 내려받은 파일(네트워크·SAF 썸네일/원본)을 디스크에 캐시한다.
///
/// 키 = 원격 id + 크기 + 수정시각. 한 번 받은 파일은 다시 받지 않는다.
/// 용량/개수 상한을 넘으면 가장 오래 쓴 것부터 지운다(LRU).
class ThumbDiskCache {
  ThumbDiskCache._();

  static final ThumbDiskCache instance = ThumbDiskCache._();

  /// 캐시 상한(테스트에서 줄일 수 있게 인스턴스 값으로 둔다).
  int maxBytes = 200 * 1024 * 1024;
  int maxEntries = 2000;

  static const String _indexKey = 'thumbCacheIndex';

  Directory? _dir;
  bool _ready = false;
  bool _saving = false;
  bool _dirty = false;

  /// 캐시 키 -> 파일 경로.
  final Map<String, String> _paths = <String, String>{};

  /// 캐시 키 -> 파일 크기(바이트).
  final Map<String, int> _sizes = <String, int>{};

  /// 캐시 키 -> 마지막 사용 순번(LRU). 벽시계는 같은 ms에 겹칠 수 있어 순번을 쓴다.
  final Map<String, int> _used = <String, int>{};

  int _tick = 0;

  bool get isReady => _ready;

  int get totalBytes => _sizes.values.fold<int>(0, (int a, int b) => a + b);

  int get count => _paths.length;

  /// 테스트용: 캐시 폴더를 직접 지정한다(지정하면 플러그인을 쓰지 않는다).
  static Directory? debugDirOverride;

  static Future<void> init() async {
    final ThumbDiskCache c = instance;
    c._ready = false;
    c._paths.clear();
    c._sizes.clear();
    c._used.clear();
    try {
      final Directory override =
          debugDirOverride ??
          Directory(
            '${(await getApplicationCacheDirectory()).path}'
            '${Platform.pathSeparator}thumbs',
          );
      final Directory dir = override;
      if (!dir.existsSync()) dir.createSync(recursive: true);
      c._dir = dir;
      final SharedPreferences p = await SharedPreferences.getInstance();
      for (final String line
          in p.getStringList(_indexKey) ?? const <String>[]) {
        final List<String> parts = line.split('\t');
        if (parts.length < 4) continue;
        final String key = parts[0];
        final String path = parts[1];
        final int size = int.tryParse(parts[2]) ?? 0;
        final int used = int.tryParse(parts[3]) ?? 0;
        if (key.isEmpty || path.isEmpty) continue;
        c._paths[key] = path;
        c._sizes[key] = size;
        c._used[key] = used;
      }
      // 1.126.0~1.126.2가 MediaStore 원본을 캐시로 옮겨 버린 경우 복구한다.
      await c._restoreMovedOriginals();
    } catch (_) {
      // 캐시를 못 만들면 캐시 없이 동작한다.
      c._dir = null;
    }
    c._ready = true;
  }

  /// 캐시 키(원격 id + 크기 + 수정시각).
  static String keyOf(String id, {int? sizeBytes, int? mtimeMs}) =>
      '$id|${sizeBytes ?? ''}|${mtimeMs ?? ''}';

  /// 캐시된 로컬 경로(없으면 null). 있으면 LRU 시각을 갱신한다.
  String? pathOf(String id, {int? sizeBytes, int? mtimeMs}) {
    if (!_ready || _dir == null || id.isEmpty) return null;
    final String key = keyOf(id, sizeBytes: sizeBytes, mtimeMs: mtimeMs);
    final String? path = _paths[key];
    if (path == null) return null;
    // 파일이 사라졌으면(OS 정리 등) 항목을 버린다.
    if (!File(path).existsSync()) {
      _drop(key);
      _scheduleSave();
      return null;
    }
    _used[key] = ++_tick;
    _dirty = true;
    _scheduleSave();
    return path;
  }

  /// 받아 둔 파일을 캐시에 넣고 캐시 경로를 돌려준다(실패하면 원래 경로).
  ///
  /// 원본은 **복사만** 한다. 원본을 옮기거나 지우면 사용자 파일이 사라질 수 있다
  /// (MediaStore 경로를 잘못 넘긴 경우 실제 사진 삭제로 이어짐).
  Future<String> put(
    String id,
    String filePath, {
    int? sizeBytes,
    int? mtimeMs,
  }) async {
    final Directory? dir = _dir;
    if (!_ready || dir == null || id.isEmpty) return filePath;
    final File src = File(filePath);
    if (!src.existsSync()) return filePath;
    final String key = keyOf(id, sizeBytes: sizeBytes, mtimeMs: mtimeMs);
    final String? old = _paths[key];
    if (old != null && File(old).existsSync()) {
      _used[key] = ++_tick;
      return old;
    }
    try {
      final int size = src.lengthSync();
      final String ext = _extOf(filePath);
      final String name = 'c${DateTime.now().microsecondsSinceEpoch}$ext';
      final String dest = '${dir.path}${Platform.pathSeparator}$name';
      await src.copy(dest);
      _paths[key] = dest;
      _sizes[key] = size;
      _used[key] = ++_tick;
      _evict();
      _scheduleSave();
      return dest;
    } catch (_) {
      return filePath;
    }
  }

  /// 이전 버전이 캐시로 옮겨 버린 원본을 제자리로 복사한다.
  ///
  /// 키 형식은 `<원본 경로>|<크기>|<수정시각>`이다. 원본 경로가 절대 경로이고
  /// 원본이 없으며 캐시 사본이 온전할 때만 복구한다. SAF/네트워크 키
  /// (`content://`, `smb://` 등)는 대상이 아니며, 앱 내부 `/data/`도 건드리지 않는다.
  Future<void> _restoreMovedOriginals() async {
    bool changed = false;
    for (final String key in List<String>.of(_paths.keys)) {
      final int last = key.lastIndexOf('|');
      if (last <= 0) continue;
      final int prev = key.lastIndexOf('|', last - 1);
      if (prev <= 0) continue;
      final String original = key.substring(0, prev);
      final int? size = int.tryParse(key.substring(prev + 1, last));
      final bool publicAndroidPath =
          original.startsWith('/storage/') || original.startsWith('/sdcard/');
      // Windows 경로는 이 복구 로직의 단위 테스트용이다.
      final bool testWindowsPath =
          Platform.isWindows && RegExp(r'^[A-Za-z]:[\\/]').hasMatch(original);
      if (!publicAndroidPath && !testWindowsPath) continue;
      final String cached = _paths[key] ?? '';
      if (cached.isEmpty) continue;
      final File src = File(cached);
      final File dst = File(original);
      if (!src.existsSync() || dst.existsSync()) continue;
      try {
        // 썸네일이 아니라 원본 전체가 캐시된 경우에만 복구한다.
        if (size != null && size > 0 && src.lengthSync() != size) continue;
        await dst.parent.create(recursive: true);
        await src.copy(original);
        try {
          await src.delete();
        } catch (_) {}
        _drop(key);
        changed = true;
      } catch (_) {
        // 권한/용량 문제로 복구하지 못하면 캐시를 그대로 둔다.
      }
    }
    if (changed) {
      _dirty = true;
      await _save();
    }
  }

  /// 만들어 둔 바이트를 캐시에 넣는다(썸네일 생성 결과 등).
  Future<String?> putBytes(
    String key,
    Uint8List bytes, {
    String extension = '',
  }) async {
    final Directory? dir = _dir;
    if (!_ready || dir == null || key.isEmpty || bytes.isEmpty) return null;
    final String? old = _paths[key];
    if (old != null && File(old).existsSync()) {
      _used[key] = ++_tick;
      return old;
    }
    try {
      final String dest =
          '${dir.path}${Platform.pathSeparator}'
          'c${DateTime.now().microsecondsSinceEpoch}$extension';
      final File f = File(dest);
      await f.writeAsBytes(bytes, flush: true);
      _paths[key] = dest;
      _sizes[key] = bytes.length;
      _used[key] = ++_tick;
      _evict();
      _scheduleSave();
      return dest;
    } catch (_) {
      return null;
    }
  }

  /// 상한을 바꾸고 바로 정리한다(설정에서 호출).
  void setLimit(int megabytes) {
    final int mb = megabytes < 1 ? 1 : megabytes;
    maxBytes = mb * 1024 * 1024;
    _evict();
    _scheduleSave();
  }

  /// 설정값(네트워크 캐시 상한)을 적용한다.
  void applyLimitFromSettings(int megabytes) => setLimit(megabytes);

  /// 캐시 전체를 비운다(설정에서 호출).
  Future<void> clear() async {
    final Directory? dir = _dir;
    for (final String path in _paths.values) {
      try {
        final File f = File(path);
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
    _paths.clear();
    _sizes.clear();
    _used.clear();
    _dirty = true;
    await flush();
    if (dir != null && dir.existsSync()) {
      try {
        for (final FileSystemEntity e in dir.listSync()) {
          if (e is File) e.deleteSync();
        }
      } catch (_) {}
    }
  }

  /// 지금 바로 인덱스를 저장한다(테스트/종료 직전).
  Future<void> flush() async {
    _dirty = true;
    await _save();
  }

  void _drop(String key) {
    _paths.remove(key);
    _sizes.remove(key);
    _used.remove(key);
  }

  /// 상한을 넘으면 오래된 것부터 지운다.
  void _evict() {
    while ((totalBytes > maxBytes || count > maxEntries) && _paths.isNotEmpty) {
      String? oldest;
      int oldestAt = 1 << 62;
      for (final MapEntry<String, int> e in _used.entries) {
        if (e.value < oldestAt) {
          oldestAt = e.value;
          oldest = e.key;
        }
      }
      final String key = oldest ?? _paths.keys.first;
      final String? path = _paths[key];
      _drop(key);
      if (path != null) {
        try {
          final File f = File(path);
          if (f.existsSync()) f.deleteSync();
        } catch (_) {}
      }
    }
  }

  String _extOf(String path) {
    final int dot = path.lastIndexOf('.');
    final int sep = path.lastIndexOf(RegExp(r'[/\\]'));
    if (dot <= sep || dot < 0) return '';
    final String ext = path.substring(dot);
    return ext.length <= 8 ? ext : '';
  }

  void _scheduleSave() {
    _dirty = true;
    if (_saving) return;
    _saving = true;
    scheduleMicrotask(() async {
      await _save();
      _saving = false;
    });
  }

  Future<void> _save() async {
    if (!_dirty) return;
    _dirty = false;
    final List<String> raw = <String>[
      for (final MapEntry<String, String> e in _paths.entries)
        '${e.key}\t${e.value}\t${_sizes[e.key] ?? 0}\t${_used[e.key] ?? 0}',
    ];
    try {
      final SharedPreferences p = await SharedPreferences.getInstance();
      await p.setStringList(_indexKey, raw);
    } catch (_) {
      // 저장 실패는 무시한다(다음에 다시 시도).
    }
  }
}
