import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

/// 항목별 그림 비율(높이/너비) 캐시.
///
/// 비율을 매번 다시 재면 리딩모드에 들어올 때마다 항목 높이가 늦게 확정되어
/// 화면이 밀린다. 한 번 잰 값은 id로 저장해 두고 다음에는 바로 쓴다.
class AspectStore {
  AspectStore._();

  static final AspectStore instance = AspectStore._();

  static const String _key = 'aspects';

  /// 너무 커지지 않게 상한을 둔다(넘으면 오래된 것부터 버린다).
  static const int _cap = 6000;

  final Map<String, double> _aspects = <String, double>{};

  bool _saving = false;
  bool _dirty = false;
  bool _ready = false;

  bool get isReady => _ready;

  static Future<void> init() async {
    final AspectStore s = instance;
    s._ready = false;
    s._aspects.clear();
    try {
      final SharedPreferences p = await SharedPreferences.getInstance();
      final List<String> raw = p.getStringList(_key) ?? const <String>[];
      for (final String line in raw) {
        final int i = line.lastIndexOf('\t');
        if (i <= 0) continue;
        final double? v = double.tryParse(line.substring(i + 1));
        if (v == null || !v.isFinite || v <= 0) continue;
        s._aspects[line.substring(0, i)] = v;
      }
    } catch (_) {
      // 저장값을 못 읽으면 빈 캐시로 시작한다.
    }
    s._ready = true;
  }

  /// 저장해 둔 비율(없으면 null).
  double? get(String id) {
    if (id.isEmpty) return null;
    final double? v = _aspects[id];
    return v != null && v.isFinite && v > 0 ? v : null;
  }

  /// 비율을 기억한다(잠깐 모아서 저장).
  void put(String id, double aspect) {
    if (id.isEmpty || !aspect.isFinite || aspect <= 0) return;
    final double v = aspect.clamp(0.05, 20.0);
    if (_aspects[id] == v) return;
    _aspects[id] = v;
    while (_aspects.length > _cap) {
      _aspects.remove(_aspects.keys.first);
    }
    // 타이머 대신 마이크로태스크로 모아서 저장한다(위젯 테스트에서 타이머가
    // 남아 실패하는 일을 막는다).
    if (_saving) {
      _dirty = true;
      return;
    }
    _saving = true;
    scheduleMicrotask(() async {
      await _save();
      _saving = false;
      if (_dirty) {
        _dirty = false;
        _scheduleSave();
      }
    });
  }

  void _scheduleSave() {
    if (_saving) {
      _dirty = true;
      return;
    }
    _saving = true;
    scheduleMicrotask(() async {
      await _save();
      _saving = false;
      if (_dirty) {
        _dirty = false;
        _scheduleSave();
      }
    });
  }

  /// 지금 바로 저장한다(테스트/종료 직전).
  Future<void> flush() async {
    _dirty = false;
    await _save();
  }

  Future<void> _save() async {
    final List<String> raw = <String>[
      for (final MapEntry<String, double> e in _aspects.entries)
        '${e.key}\t${e.value}',
    ];
    try {
      final SharedPreferences p = await SharedPreferences.getInstance();
      await p.setStringList(_key, raw);
    } catch (_) {
      // 저장 실패는 무시한다(다음에 다시 시도).
    }
  }
}
