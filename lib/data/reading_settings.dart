import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show FlutterView, PlatformDispatcher, Size;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 리딩모드 방식: 스크롤 / 넘김.
enum ReadingFlow { scroll, paged }

/// 읽기방향: 좌우 / 상하.
enum ReadingAxis { horizontal, vertical }

/// 페이지 배열: 끄기 / 1p / 2p / 자동.
enum ReadingPages { off, one, two, auto }

/// 콘텐츠 맞춤 방식.
enum ReadingFit {
  /// 화면 안에 전부 담기(잘리지 않음).
  contain,

  /// 좌우에 맞춰 늘리기(가로 꽉).
  fitWidth,

  /// 상하에 맞춰 늘리기(세로 꽉).
  fitHeight,

  /// 커스텀 배율.
  custom,
}

/// 리딩모드 표시 설정 한 벌.
@immutable
class ReadingSettings {
  /// 스크롤 / 넘김.
  final ReadingFlow flow;

  /// 좌우 / 상하.
  final ReadingAxis axis;

  /// 끄기 / 1p / 2p / 자동.
  final ReadingPages pages;

  /// 페이지 간격 px (0..48).
  final double gap;

  /// 콘텐츠 맞춤 방식.
  final ReadingFit fit;

  /// [ReadingFit.custom]일 때 '남길 여백 비율'(0..1).
  ///
  /// 스크롤 방향과 직각인 쪽(좌우 스크롤이면 상하, 상하 스크롤이면 좌우)의
  /// 여백을 얼마나 남길지 정한다. 1이면 [ReadingFit.contain] 그대로(자르지
  /// 않음), 0이면 직각 방향을 꽉 채우고 남는 부분을 잘라낸다.
  /// 스크롤 방향(주 방향)은 어떤 값에서도 자르지 않는다.
  final double customScale;

  /// 텍스트 뷰어 글자 배율 (0.6..3.0).
  final double textScale;

  const ReadingSettings({
    this.flow = ReadingFlow.paged,
    this.axis = ReadingAxis.horizontal,
    this.pages = ReadingPages.one,
    this.gap = 0,
    this.fit = ReadingFit.contain,
    this.customScale = 1.0,
    this.textScale = 1.0,
  });

  static const double minGap = 0;
  static const double maxGap = 48;
  static const double minTextScale = 0.6;
  static const double maxTextScale = 3.0;
  static const double minCustomScale = 0.0;
  static const double maxCustomScale = 1.0;

  ReadingSettings copyWith({
    ReadingFlow? flow,
    ReadingAxis? axis,
    ReadingPages? pages,
    double? gap,
    ReadingFit? fit,
    double? customScale,
    double? textScale,
  }) {
    return ReadingSettings(
      flow: flow ?? this.flow,
      axis: axis ?? this.axis,
      pages: pages ?? this.pages,
      gap: _clampGap(gap ?? this.gap),
      fit: fit ?? this.fit,
      customScale: _clampCustomScale(customScale ?? this.customScale),
      textScale: _clampTextScale(textScale ?? this.textScale),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'flow': flow.name,
        'axis': axis.name,
        'pages': pages.name,
        'gap': gap,
        'fit': fit.name,
        'customScale': customScale,
        'textScale': textScale,
      };

  static ReadingSettings fromJson(Map<String, Object?> j) {
    final ReadingFit fit =
        _enumByName(ReadingFit.values, j['fit'], ReadingFit.contain);
    return ReadingSettings(
      flow: _enumByName(ReadingFlow.values, j['flow'], ReadingFlow.paged),
      axis: _enumByName(ReadingAxis.values, j['axis'], ReadingAxis.horizontal),
      pages: _enumByName(ReadingPages.values, j['pages'], ReadingPages.one),
      gap: _clampGap(_asDouble(j['gap'], 0)),
      // 예전 저장값(여백 제거 crop=true)은 좌우 맞춤으로 옮겨 준다.
      fit: fit == ReadingFit.contain && j['crop'] == true
          ? ReadingFit.fitWidth
          : fit,
      customScale: _clampCustomScale(_asDouble(j['customScale'], 1.0)),
      textScale: _clampTextScale(_asDouble(j['textScale'], 1.0)),
    );
  }

  static double _clampCustomScale(double v) {
    if (v.isNaN) return 1;
    return v.clamp(minCustomScale, maxCustomScale).toDouble();
  }

  static double _clampGap(double v) {
    if (v.isNaN) return 0;
    return v.clamp(minGap, maxGap).toDouble();
  }

  static double _clampTextScale(double v) {
    if (v.isNaN) return 1.0;
    return v.clamp(minTextScale, maxTextScale).toDouble();
  }

  static double _asDouble(Object? raw, double fallback) {
    if (raw is num) return raw.toDouble();
    if (raw is String) return double.tryParse(raw) ?? fallback;
    return fallback;
  }

  static T _enumByName<T extends Enum>(List<T> values, Object? raw, T fallback) {
    if (raw is String) {
      for (final T v in values) {
        if (v.name == raw) return v;
      }
    }
    if (raw is int && raw >= 0 && raw < values.length) return values[raw];
    return fallback;
  }

  @override
  bool operator ==(Object other) {
    return other is ReadingSettings &&
        other.flow == flow &&
        other.axis == axis &&
        other.pages == pages &&
        other.gap == gap &&
        other.fit == fit &&
        other.customScale == customScale &&
        other.textScale == textScale;
  }

  @override
  int get hashCode =>
      Object.hash(flow, axis, pages, gap, fit, customScale, textScale);

  @override
  String toString() =>
      'ReadingSettings(${flow.name}/${axis.name}/${pages.name}, '
      'gap=$gap, fit=${fit.name}@$customScale, text=$textScale)';
}

/// 사용자/내장 리딩 프리셋.
@immutable
class ReadingPreset {
  final String name;
  final ReadingSettings settings;

  /// 앱이 기본 제공하는 프리셋이면 true(삭제 불가).
  final bool builtIn;

  const ReadingPreset(this.name, this.settings, {this.builtIn = false});
}

/// 리딩모드 설정 저장소.
///
/// 모든 저장 키는 `reading.` 접두어를 쓴다. [init] 전에도 [instance]는
/// 메모리 기본값으로 동작한다(저장만 되지 않음).
class ReadingSettingsStore {
  static const String kPrefix = 'reading.';
  static const String kGlobalKey = 'reading.global';
  static const String kContentKey = 'reading.content';
  static const String kPresetsKey = 'reading.presets';

  /// 내장 프리셋 이름.
  static const String comicPresetName = '만화';
  static const String webtoonPresetName = '웹툰';
  static const String scanPresetName = '스캔본';

  static ReadingSettingsStore? _instance;

  static ReadingSettingsStore get instance =>
      _instance ??= ReadingSettingsStore._();

  SharedPreferences? _prefs;
  ReadingSettings _global = const ReadingSettings();
  Map<String, ReadingSettings> _byContent = <String, ReadingSettings>{};
  Map<String, ReadingSettings> _userPresets = <String, ReadingSettings>{};

  ReadingSettingsStore._();

  /// 테스트용 패드 감지 대체 훅. 실제 앱에서는 건드리지 않는다.
  @visibleForTesting
  static bool Function()? tabletProbeOverride;

  /// 화면 최단변이 600dp 이상이면 패드로 본다.
  static bool isTabletDevice() {
    final bool Function()? probe = tabletProbeOverride;
    if (probe != null) return probe();
    return _defaultTabletProbe();
  }

  static bool _defaultTabletProbe() {
    try {
      final FlutterView? view = PlatformDispatcher.instance.implicitView;
      if (view == null) return false;
      final Size size = view.physicalSize / view.devicePixelRatio;
      return math.min(size.width, size.height) >= 600;
    } catch (_) {
      return false;
    }
  }

  /// SharedPreferences에서 값을 읽어 [instance]를 새로 만든다.
  static Future<void> init() async {
    final SharedPreferences p = await SharedPreferences.getInstance();
    final ReadingSettingsStore s = ReadingSettingsStore._();
    s._prefs = p;

    final String? globalRaw = p.getString(kGlobalKey);
    s._global = s._decodeSettings(globalRaw);

    final String? contentRaw = p.getString(kContentKey);
    if (contentRaw != null) {
      final Object? decoded = _tryDecode(contentRaw);
      if (decoded is Map) {
        decoded.forEach((Object? k, Object? v) {
          if (k is String && v is Map) {
            final ReadingSettings? parsed =
                s._decodeSettingsFromMap(v.cast<String, Object?>());
            if (parsed != null) s._byContent[k] = parsed;
          }
        });
      }
    }

    final String? presetsRaw = p.getString(kPresetsKey);
    if (presetsRaw != null) {
      final Object? decoded = _tryDecode(presetsRaw);
      if (decoded is List) {
        for (final Object? entry in decoded) {
          if (entry is Map) {
            final Object? name = entry['name'];
            final Object? settings = entry['settings'];
            if (name is String && name.isNotEmpty && settings is Map) {
              final ReadingSettings? parsed =
                  s._decodeSettingsFromMap(settings.cast<String, Object?>());
              if (parsed != null) s._userPresets[name] = parsed;
            }
          }
        }
      }
    }

    _instance = s;
  }

  ReadingSettings _decodeSettings(String? raw) {
    if (raw == null || raw.isEmpty) return const ReadingSettings();
    final Object? decoded = _tryDecode(raw);
    if (decoded is Map) {
      return ReadingSettings.fromJson(decoded.cast<String, Object?>());
    }
    return const ReadingSettings();
  }

  ReadingSettings? _decodeSettingsFromMap(Map<String, Object?> m) {
    try {
      return ReadingSettings.fromJson(m);
    } catch (_) {
      return null;
    }
  }

  static Object? _tryDecode(String raw) {
    try {
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }

  /// 전역 기본값.
  ReadingSettings get global => _global;

  /// [key] 콘텐츠 전용 값(없으면 전역).
  ReadingSettings forContent(String key) => _byContent[key] ?? _global;

  /// [key]에 사용자가 저장한 콘텐츠 전용 값이 있는지.
  bool hasContent(String key) => _byContent.containsKey(key);

  Future<void> saveGlobal(ReadingSettings s) async {
    _global = s;
    final SharedPreferences? p = await _prefsOrNull();
    if (p != null) await p.setString(kGlobalKey, jsonEncode(s.toJson()));
  }

  Future<void> saveForContent(String key, ReadingSettings s) async {
    _byContent = <String, ReadingSettings>{..._byContent, key: s};
    final SharedPreferences? p = await _prefsOrNull();
    if (p != null) {
      final Map<String, Object?> out = <String, Object?>{};
      _byContent.forEach((String k, ReadingSettings v) {
        out[k] = v.toJson();
      });
      await p.setString(kContentKey, jsonEncode(out));
    }
  }

  /// [init]을 거치지 않았어도 저장이 되도록 그때 prefs를 확보한다.
  Future<SharedPreferences?> _prefsOrNull() async {
    final SharedPreferences? cached = _prefs;
    if (cached != null) return cached;
    try {
      return _prefs = await SharedPreferences.getInstance();
    } catch (_) {
      return null;
    }
  }

  /// 내장 3종 + 사용자 프리셋.
  ///
  /// 패드 기기에서는 내장 [comicPresetName]의 기본 [ReadingPages]를
  /// [ReadingPages.two]로 바꿔 보여 준다(사용자가 저장한 값은 그대로 둔다).
  List<ReadingPreset> get presets {
    final bool tablet = isTabletDevice();
    final List<ReadingPreset> builtIn = <ReadingPreset>[
      ReadingPreset(
        comicPresetName,
        const ReadingSettings(
          flow: ReadingFlow.paged,
          axis: ReadingAxis.horizontal,
          pages: ReadingPages.one,
        ).copyWith(pages: tablet ? ReadingPages.two : ReadingPages.one),
        builtIn: true,
      ),
      const ReadingPreset(
        webtoonPresetName,
        ReadingSettings(
          flow: ReadingFlow.scroll,
          axis: ReadingAxis.vertical,
          pages: ReadingPages.off,
          gap: 0,
        ),
        builtIn: true,
      ),
      const ReadingPreset(
        scanPresetName,
        ReadingSettings(
          flow: ReadingFlow.paged,
          axis: ReadingAxis.horizontal,
          pages: ReadingPages.two,
          fit: ReadingFit.fitWidth,
        ),
        builtIn: true,
      ),
    ];
    final Set<String> builtInNames =
        builtIn.map((ReadingPreset p) => p.name).toSet();
    final List<ReadingPreset> out = <ReadingPreset>[...builtIn];
    _userPresets.forEach((String name, ReadingSettings s) {
      if (builtInNames.contains(name)) return;
      out.add(ReadingPreset(name, s));
    });
    return List<ReadingPreset>.unmodifiable(out);
  }

  Future<void> savePreset(String name, ReadingSettings s) async {
    final String trimmed = name.trim();
    if (trimmed.isEmpty) return;
    _userPresets = <String, ReadingSettings>{..._userPresets, trimmed: s};
    await _persistPresets();
  }

  Future<void> deletePreset(String name) async {
    if (!_userPresets.containsKey(name)) return;
    _userPresets = <String, ReadingSettings>{..._userPresets}..remove(name);
    await _persistPresets();
  }

  Future<void> _persistPresets() async {
    final SharedPreferences? p = await _prefsOrNull();
    if (p == null) return;
    final List<Map<String, Object?>> list = <Map<String, Object?>>[
      for (final MapEntry<String, ReadingSettings> e in _userPresets.entries)
        <String, Object?>{'name': e.key, 'settings': e.value.toJson()},
    ];
    await p.setString(kPresetsKey, jsonEncode(list));
  }
}
