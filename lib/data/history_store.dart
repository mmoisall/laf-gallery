import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 최근 열람한 파일/폴더 한 건.
class HistoryEntry {
  final String id;
  final String name;
  final bool isFolder;
  final String location;
  final double progress;
  final DateTime viewedAt;

  const HistoryEntry({
    required this.id,
    required this.name,
    required this.isFolder,
    required this.location,
    required this.progress,
    required this.viewedAt,
  });

  HistoryEntry copyWith({double? progress, DateTime? viewedAt}) => HistoryEntry(
        id: id,
        name: name,
        isFolder: isFolder,
        location: location,
        progress: progress ?? this.progress,
        viewedAt: viewedAt ?? this.viewedAt,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'folder': isFolder,
        'loc': location,
        'p': progress,
        't': viewedAt.millisecondsSinceEpoch,
      };

  static HistoryEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final Object? id = raw['id'];
    if (id is! String || id.isEmpty) return null;
    return HistoryEntry(
      id: id,
      name: raw['name'] as String? ?? id,
      isFolder: raw['folder'] as bool? ?? false,
      location: raw['loc'] as String? ?? '',
      progress: (raw['p'] as num?)?.toDouble() ?? 0,
      viewedAt: DateTime.fromMillisecondsSinceEpoch(
        (raw['t'] as num?)?.toInt() ?? 0,
      ),
    );
  }
}

/// 최근 열람 기록(파일/폴더)과 읽기 진행도를 보관한다.
class HistoryStore extends ChangeNotifier {
  HistoryStore._();

  static const int _maxEntries = 200;
  static HistoryStore? _instance;

  static HistoryStore get instance {
    final HistoryStore? i = _instance;
    if (i == null) {
      throw StateError('HistoryStore.init() must be awaited before use');
    }
    return i;
  }

  List<HistoryEntry> _entries = <HistoryEntry>[];

  /// 최신순 정렬된 기록.
  List<HistoryEntry> get entries => List<HistoryEntry>.unmodifiable(_entries);

  static Future<void> init() async {
    final SharedPreferences p = await SharedPreferences.getInstance();
    final HistoryStore s = HistoryStore._();
    final List<String> raw = p.getStringList('historyEntries') ?? <String>[];
    final List<HistoryEntry> parsed = <HistoryEntry>[];
    for (final String line in raw) {
      try {
        final HistoryEntry? e =
            HistoryEntry.fromJson(jsonDecode(line) as Object?);
        if (e != null) parsed.add(e);
      } catch (_) {
        // 손상된 항목은 건너뛴다.
      }
    }
    parsed.sort((HistoryEntry a, HistoryEntry b) =>
        b.viewedAt.compareTo(a.viewedAt));
    s._entries = parsed;
    _instance = s;
  }

  /// 열람 기록을 남긴다. 같은 대상이 있으면 시각만 갱신하고 맨 앞으로 올린다.
  void record({
    required String id,
    required String name,
    required bool isFolder,
    String location = '',
    double progress = 0,
  }) {
    if (id.isEmpty) return;
    final DateTime now = DateTime.now();
    final int at = _entries.indexWhere((HistoryEntry e) => e.id == id);
    if (at >= 0) {
      final HistoryEntry e = _entries.removeAt(at);
      _entries.insert(0, e.copyWith(progress: progress, viewedAt: now));
    } else {
      _entries.insert(
        0,
        HistoryEntry(
          id: id,
          name: name,
          isFolder: isFolder,
          location: location,
          progress: progress,
          viewedAt: now,
        ),
      );
      if (_entries.length > _maxEntries) {
        _entries = _entries.sublist(0, _maxEntries);
      }
    }
    _persist();
    notifyListeners();
  }

  /// 읽기 진행도만 갱신한다(기록이 없으면 무시).
  void updateProgress(String id, double progress) {
    final int at = _entries.indexWhere((HistoryEntry e) => e.id == id);
    if (at < 0) return;
    final double clamped = progress.clamp(0.0, 1.0);
    if ((_entries[at].progress - clamped).abs() < 0.005) return;
    _entries[at] = _entries[at].copyWith(progress: clamped);
    _persist();
    notifyListeners();
  }

  void remove(String id) {
    final int before = _entries.length;
    _entries.removeWhere((HistoryEntry e) => e.id == id);
    if (_entries.length == before) return;
    _persist();
    notifyListeners();
  }

  void clear() {
    if (_entries.isEmpty) return;
    _entries = <HistoryEntry>[];
    _persist();
    notifyListeners();
  }

  void _persist() {
    final List<String> raw = _entries
        .map((HistoryEntry e) => jsonEncode(e.toJson()))
        .toList();
    SharedPreferences.getInstance()
        .then((SharedPreferences p) => p.setStringList('historyEntries', raw));
  }
}
