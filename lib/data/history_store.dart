import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'file_kinds.dart';

/// 기록된 대상의 종류.
enum HistoryKind { folder, book, image, video, text, other }

/// 파일 종류를 기록 종류로 옮긴다.
HistoryKind historyKindOf(FileKind kind) => switch (kind) {
      FileKind.folder => HistoryKind.folder,
      FileKind.book => HistoryKind.book,
      FileKind.image => HistoryKind.image,
      FileKind.video => HistoryKind.video,
      FileKind.text => HistoryKind.text,
      FileKind.other => HistoryKind.other,
    };

/// 최근 열람한 파일/폴더 한 건.
class HistoryEntry {
  final String id;
  final String name;

  /// 기록 대상 종류.
  final HistoryKind kind;

  /// 파일이 있는 폴더(폴더면 빈 문자열일 수 있음).
  final String location;

  /// 전체 페이지/항목 수(0 = 모름).
  final int pageCount;

  /// 마지막으로 본 페이지(1부터; 0 = 모름). 폴더면 마지막으로 본 항목 번호.
  final int lastPage;

  /// 로컬 썸네일 파일 경로(없으면 null).
  final String? thumb;

  final DateTime viewedAt;

  const HistoryEntry({
    required this.id,
    required this.name,
    required this.kind,
    this.location = '',
    this.pageCount = 0,
    this.lastPage = 0,
    this.thumb,
    required this.viewedAt,
  });

  /// 폴더 기록인지(예전 `isFolder` 호환).
  bool get isFolder => kind == HistoryKind.folder;

  /// 0..1 진행도. 페이지 수를 모르면 0.
  double get progress =>
      pageCount > 0 ? (lastPage / pageCount).clamp(0.0, 1.0) : 0.0;

  HistoryEntry copyWith({
    String? name,
    HistoryKind? kind,
    String? location,
    int? pageCount,
    int? lastPage,
    String? thumb,
    DateTime? viewedAt,
  }) =>
      HistoryEntry(
        id: id,
        name: name ?? this.name,
        kind: kind ?? this.kind,
        location: location ?? this.location,
        pageCount: pageCount ?? this.pageCount,
        lastPage: lastPage ?? this.lastPage,
        thumb: thumb ?? this.thumb,
        viewedAt: viewedAt ?? this.viewedAt,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'k': kind.index,
        'loc': location,
        'pc': pageCount,
        'lp': lastPage,
        if (thumb != null) 'th': thumb,
        't': viewedAt.millisecondsSinceEpoch,
      };

  static HistoryEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final Object? id = raw['id'];
    if (id is! String || id.isEmpty) return null;
    final Object? kindRaw = raw['k'];
    final HistoryKind kind;
    if (kindRaw is num) {
      final int i = kindRaw.toInt();
      kind = i >= 0 && i < HistoryKind.values.length
          ? HistoryKind.values[i]
          : HistoryKind.other;
    } else {
      // 예전 저장값: 'folder' 불리언만 있었다.
      kind = (raw['folder'] as bool? ?? false)
          ? HistoryKind.folder
          : HistoryKind.other;
    }
    return HistoryEntry(
      id: id,
      name: raw['name'] as String? ?? id,
      kind: kind,
      location: raw['loc'] as String? ?? '',
      pageCount: (raw['pc'] as num?)?.toInt() ?? 0,
      lastPage: (raw['lp'] as num?)?.toInt() ?? 0,
      thumb: raw['th'] as String?,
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

  /// [id] 기록 한 건(없으면 null). 책 이어보기 선택지에 쓴다.
  HistoryEntry? byId(String id) {
    for (final HistoryEntry e in _entries) {
      if (e.id == id) return e;
    }
    return null;
  }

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
    s._entries = parsed.length > _maxEntries
        ? parsed.sublist(0, _maxEntries)
        : parsed;
    _instance = s;
  }

  /// 테스트에서 디스크 없이 인스턴스를 준비한다.
  @visibleForTesting
  static void resetForTest([
    List<HistoryEntry> entries = const <HistoryEntry>[],
  ]) {
    final HistoryStore s = HistoryStore._();
    s._entries = List<HistoryEntry>.of(entries);
    _instance = s;
  }

  /// 열람 기록을 남긴다. 같은 대상이 있으면 값과 시각을 갱신하고 맨 앞으로 올린다.
  ///
  /// [pageCount]·[lastPage]·[thumb]가 비면(0/ null) 기존 값을 유지한다.
  void record({
    required String id,
    required String name,
    required HistoryKind kind,
    String location = '',
    int pageCount = 0,
    int lastPage = 0,
    String? thumb,
  }) {
    if (id.isEmpty) return;
    final DateTime now = DateTime.now();
    final int at = _entries.indexWhere((HistoryEntry e) => e.id == id);
    if (at >= 0) {
      final HistoryEntry e = _entries.removeAt(at);
      _entries.insert(
        0,
        e.copyWith(
          name: name.isEmpty ? null : name,
          kind: kind,
          location: location,
          pageCount: pageCount > 0 ? pageCount : null,
          lastPage: lastPage > 0 ? lastPage : null,
          thumb: thumb ?? e.thumb,
          viewedAt: now,
        ),
      );
    } else {
      _entries.insert(
        0,
        HistoryEntry(
          id: id,
          name: name,
          kind: kind,
          location: location,
          pageCount: pageCount < 0 ? 0 : pageCount,
          lastPage: lastPage < 0 ? 0 : lastPage,
          thumb: thumb,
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

  /// 진행도/썸네일만 갱신한다(기록이 없으면 무시).
  void updateProgress({
    required String id,
    int? pageCount,
    int? lastPage,
    String? thumb,
  }) {
    final int at = _entries.indexWhere((HistoryEntry e) => e.id == id);
    if (at < 0) return;
    final HistoryEntry cur = _entries[at];
    final HistoryEntry next = cur.copyWith(
      pageCount: pageCount != null && pageCount > 0 ? pageCount : null,
      lastPage: lastPage != null && lastPage > 0 ? lastPage : null,
      thumb: thumb ?? cur.thumb,
    );
    if (next.pageCount == cur.pageCount &&
        next.lastPage == cur.lastPage &&
        next.thumb == cur.thumb) {
      return;
    }
    _entries[at] = next;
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
