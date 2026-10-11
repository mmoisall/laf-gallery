import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'local_fs.dart';
import 'local_sort.dart';
import 'settings_store.dart';

/// 폴더 하나를 열 때 기억해 두는 목록 설정 한 벌.
///
/// 정렬(기준+방향)과 보기 방식(그리드/엇갈림, 흐름, 열 수)을 함께 담는다.
@immutable
class FolderPrefs {
  /// 정렬 기준.
  final LocalSortBy by;

  /// 오름차순이면 true.
  final bool asc;

  /// 보기 방식(그리드/엇갈림/자세히/간결).
  final EntryViewMode mode;

  /// 엇갈림 배치 방식.
  final StaggerKind kind;

  /// 열 수(2~8).
  final int cols;

  /// 마지막으로 쓴 시각(ms). LRU 정리에 쓴다.
  final int used;

  const FolderPrefs({
    this.by = LocalSortBy.name,
    this.asc = true,
    this.mode = EntryViewMode.grid,
    this.kind = StaggerKind.vertical,
    this.cols = 4,
    this.used = 0,
  });

  FolderPrefs copyWith({
    LocalSortBy? by,
    bool? asc,
    EntryViewMode? mode,
    StaggerKind? kind,
    int? cols,
    int? used,
  }) {
    return FolderPrefs(
      by: by ?? this.by,
      asc: asc ?? this.asc,
      mode: mode ?? this.mode,
      kind: kind ?? this.kind,
      cols: (cols ?? this.cols).clamp(2, 8),
      used: used ?? this.used,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'by': by.index,
    'asc': asc,
    'mode': mode.index,
    'kind': kind.index,
    'cols': cols,
    'used': used,
  };

  static FolderPrefs fromJson(Map<String, Object?> j) {
    return FolderPrefs(
      by: _enumAt(LocalSortBy.values, j['by'], LocalSortBy.name),
      asc: j['asc'] is bool ? j['asc'] as bool : true,
      mode: _enumAt(EntryViewMode.values, j['mode'], EntryViewMode.grid),
      kind: _enumAt(StaggerKind.values, j['kind'], StaggerKind.vertical),
      cols: _asInt(j['cols'], 4).clamp(2, 8),
      used: _asInt(j['used'], 0),
    );
  }

  static T _enumAt<T extends Enum>(List<T> values, Object? raw, T fallback) {
    if (raw is int && raw >= 0 && raw < values.length) return values[raw];
    return fallback;
  }

  static int _asInt(Object? raw, int fallback) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    if (raw is String) return int.tryParse(raw) ?? fallback;
    return fallback;
  }

  @override
  bool operator ==(Object other) {
    return other is FolderPrefs &&
        other.by == by &&
        other.asc == asc &&
        other.mode == mode &&
        other.kind == kind &&
        other.cols == cols &&
        other.used == used;
  }

  @override
  int get hashCode => Object.hash(by, asc, mode, kind, cols, used);

  @override
  String toString() =>
      'FolderPrefs(${by.name}${asc ? '↑' : '↓'}, ${mode.name}/'
      '${kind.name}, cols=$cols, used=$used)';
}

/// 경로를 저장 키에 쓸 수 있게 정리한다(대소문자는 보존).
///
/// - 구분자를 `/`로 통일
/// - `scheme://`의 이중 슬래시는 보존하고 나머지 중복 슬래시는 하나로
/// - 후행 슬래시 제거(루트 `/`는 유지)
String normalizeFolderPath(String path) {
  if (path.isEmpty) return path;
  String p = path.replaceAll('\\', '/');
  String prefix = '';
  // content:// 처럼 스킴 뒤 이중 슬래시는 그대로 둔다.
  final int scheme = p.indexOf('://');
  if (scheme >= 0) {
    prefix = p.substring(0, scheme + 3);
    p = p.substring(scheme + 3);
  }
  p = p.replaceAll(RegExp(r'/{2,}'), '/');
  while (p.length > 1 && p.endsWith('/')) {
    p = p.substring(0, p.length - 1);
  }
  return prefix + p;
}

/// 폴더를 소스별로 구분하는 저장 키를 만든다.
///
/// `"<sourceKind>:<normalizedPath>"` 형태(예: `direct:/storage/DCIM/Trip`,
/// `saf:content://...`, `net:<serverId>:/share/dir`).
String folderScopeKey(LocalFsSource? src, String path, {String? serverId}) {
  final String kind = src?.kind ?? 'direct';
  String norm = normalizeFolderPath(path);
  if (kind == 'net' && serverId != null && serverId.isNotEmpty) {
    if (!norm.startsWith('/')) norm = '/$norm';
    norm = '$serverId:$norm';
  }
  return '$kind:$norm';
}

/// 폴더별 목록 설정 저장소.
///
/// SharedPreferences에 JSON 한 덩어리(`folderPrefs`)로 넣는다. 개수가
/// 상한([SettingsStore.folderPrefsLimit])을 넘으면 가장 오래 쓴 것부터 지운다.
/// [init] 전에도 [instance]는 메모리 기본값으로 동작한다(저장만 되지 않음).
class FolderPrefsStore {
  FolderPrefsStore._();

  static const String kPrefsKey = 'folderPrefs';

  /// 상한 클램프 범위(설정값과 같다).
  static const int minLimit = 50;
  static const int maxLimit = 2000;
  static const int defaultLimit = 300;

  static FolderPrefsStore? _instance;

  static FolderPrefsStore get instance => _instance ??= FolderPrefsStore._();

  SharedPreferences? _prefs;
  final Map<String, FolderPrefs> _byScope = <String, FolderPrefs>{};
  bool _saving = false;
  bool _dirty = false;

  /// SharedPreferences에서 값을 읽어 [instance]를 새로 만든다.
  static Future<void> init() async {
    final FolderPrefsStore s = FolderPrefsStore._();
    try {
      final SharedPreferences p = await SharedPreferences.getInstance();
      s._prefs = p;
      s._decode(p.getString(kPrefsKey));
    } catch (_) {
      // 저장소를 못 쓰면 메모리로만 동작한다.
    }
    _instance = s;
  }

  void _decode(String? raw) {
    _byScope.clear();
    if (raw == null || raw.isEmpty) return;
    final Object? decoded = _tryDecode(raw);
    if (decoded is! Map) return;
    decoded.forEach((Object? k, Object? v) {
      if (k is String && k.isNotEmpty && v is Map) {
        _byScope[k] = FolderPrefs.fromJson(v.cast<String, Object?>());
      }
    });
  }

  static Object? _tryDecode(String raw) {
    try {
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }

  /// 저장된 폴더 수.
  int get count => _byScope.length;

  /// [scopeKey] 폴더의 기록(LRU 시각을 갱신한다). 없으면 null.
  FolderPrefs? get(String scopeKey) {
    final FolderPrefs? p = _byScope[scopeKey];
    if (p == null) return null;
    final FolderPrefs touched = p.copyWith(used: _nowMs());
    _byScope[scopeKey] = touched;
    _scheduleSave();
    return touched;
  }

  /// [scopeKey] 폴더의 기록을 쓴다(상한을 넘으면 오래된 것부터 지운다).
  void put(String scopeKey, FolderPrefs prefs) {
    if (scopeKey.isEmpty) return;
    _byScope[scopeKey] = prefs.copyWith(used: _nowMs());
    _evict();
    _scheduleSave();
  }

  /// [scopeKey] 폴더의 기록을 지운다.
  void remove(String scopeKey) {
    if (_byScope.remove(scopeKey) == null) return;
    _scheduleSave();
  }

  /// 전역 기본 정렬을 지정한다([SettingsStore]에 저장).
  void setGlobalSort(LocalSortBy by, bool asc) {
    try {
      SettingsStore.instance.setGallerySort(by, asc);
    } catch (_) {
      // 설정 저장소가 아직 없으면 무시한다.
    }
  }

  /// 전역 기본 정렬 기준.
  LocalSortBy get globalSortBy {
    try {
      return SettingsStore.instance.gallerySortBy;
    } catch (_) {
      return LocalSortBy.name;
    }
  }

  /// 전역 기본 정렬 방향(오름차순이면 true).
  bool get globalSortAsc {
    try {
      return SettingsStore.instance.gallerySortAsc;
    } catch (_) {
      return true;
    }
  }

  /// 지금 설정된 상한으로 바로 정리한다(설정에서 상한을 바꿀 때 호출).
  void applyLimit() {
    _evict();
    _scheduleSave();
  }

  /// 기록을 전부 지운다(설정에서 호출).
  Future<void> clearAll() async {
    _byScope.clear();
    _dirty = true;
    await flush();
  }

  /// 지금 바로 저장한다(테스트/종료 직전).
  Future<void> flush() async {
    _dirty = true;
    await _save();
  }

  /// 상한을 넘으면 가장 오래 쓴 기록부터 지운다.
  void _evict() {
    final int limit = _limit;
    while (_byScope.length > limit && _byScope.isNotEmpty) {
      String? oldestKey;
      int oldest = 1 << 62;
      _byScope.forEach((String k, FolderPrefs v) {
        if (v.used < oldest) {
          oldest = v.used;
          oldestKey = k;
        }
      });
      _byScope.remove(oldestKey ?? _byScope.keys.first);
    }
  }

  int get _limit {
    int limit = defaultLimit;
    try {
      limit = SettingsStore.instance.folderPrefsLimit;
    } catch (_) {
      // 설정 저장소가 없으면 기본값.
    }
    return limit.clamp(minLimit, maxLimit);
  }

  int _nowMs() => DateTime.now().millisecondsSinceEpoch;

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
    final SharedPreferences? p = await _prefsOrNull();
    if (p == null) return;
    final Map<String, Object?> out = <String, Object?>{};
    _byScope.forEach((String k, FolderPrefs v) {
      out[k] = v.toJson();
    });
    try {
      await p.setString(kPrefsKey, jsonEncode(out));
    } catch (_) {
      // 저장 실패는 무시한다(다음에 다시 시도).
    }
  }

  Future<SharedPreferences?> _prefsOrNull() async {
    final SharedPreferences? cached = _prefs;
    if (cached != null) return cached;
    try {
      return _prefs = await SharedPreferences.getInstance();
    } catch (_) {
      return null;
    }
  }
}
