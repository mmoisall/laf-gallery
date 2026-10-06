import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class RecentEntry {
  final String path;
  final String title;
  final String kind;
  int pageCount;
  int lastPage;
  int updatedAt;

  RecentEntry({
    required this.path,
    required this.title,
    required this.kind,
    required this.pageCount,
    this.lastPage = 0,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'path': path,
        'title': title,
        'kind': kind,
        'pageCount': pageCount,
        'lastPage': lastPage,
        'updatedAt': updatedAt,
      };

  factory RecentEntry.fromJson(Map<String, dynamic> j) => RecentEntry(
        path: j['path'] as String,
        title: j['title'] as String,
        kind: (j['kind'] as String?) ?? '',
        pageCount: (j['pageCount'] as num?)?.toInt() ?? 0,
        lastPage: (j['lastPage'] as num?)?.toInt() ?? 0,
        updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
      );
}

/// Lightweight local persistence for recently opened files, per-file reading
/// position, and page bookmarks. Stored as a single JSON blob in
/// [SharedPreferences].
class LibraryStore {
  static const String _key = 'laf_library_v1';
  static LibraryStore? _instance;

  static LibraryStore get instance {
    final LibraryStore? i = _instance;
    if (i == null) {
      throw StateError('LibraryStore.init() must be awaited before use');
    }
    return i;
  }

  final Map<String, RecentEntry> _recent;
  final Map<String, List<int>> _bookmarks;

  LibraryStore._(this._recent, this._bookmarks);

  static Future<void> init() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? raw = prefs.getString(_key);
    final Map<String, RecentEntry> recent = <String, RecentEntry>{};
    final Map<String, List<int>> bookmarks = <String, List<int>>{};
    if (raw != null && raw.isNotEmpty) {
      try {
        final Map<String, dynamic> data =
            jsonDecode(raw) as Map<String, dynamic>;
        final Map<String, dynamic> r =
            (data['recent'] as Map<String, dynamic>?) ?? <String, dynamic>{};
        for (final MapEntry<String, dynamic> e in r.entries) {
          recent[e.key] =
              RecentEntry.fromJson(e.value as Map<String, dynamic>);
        }
        final Map<String, dynamic> b =
            (data['bookmarks'] as Map<String, dynamic>?) ?? <String, dynamic>{};
        for (final MapEntry<String, dynamic> e in b.entries) {
          bookmarks[e.key] =
              (e.value as List<dynamic>).map((dynamic v) => v as int).toList();
        }
      } catch (_) {
        // Corrupt store: start fresh.
      }
    }
    _instance = LibraryStore._(recent, bookmarks);
  }

  List<RecentEntry> get recent {
    final List<RecentEntry> list = _recent.values.toList()
      ..sort((RecentEntry a, RecentEntry b) =>
          b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  void touch({
    required String path,
    required String title,
    required String kind,
    required int pageCount,
    int? lastPage,
  }) {
    final RecentEntry entry = _recent[path] ??
        RecentEntry(
          path: path,
          title: title,
          kind: kind,
          pageCount: pageCount,
          updatedAt: 0,
        );
    entry.pageCount = pageCount;
    if (lastPage != null) entry.lastPage = lastPage;
    entry.updatedAt = DateTime.now().millisecondsSinceEpoch;
    _recent[path] = entry;
    _persist();
  }

  int lastPage(String path) => _recent[path]?.lastPage ?? 0;

  void setLastPage(String path, int page) {
    final RecentEntry? e = _recent[path];
    if (e == null) return;
    if (e.lastPage == page) return;
    e.lastPage = page;
    e.updatedAt = DateTime.now().millisecondsSinceEpoch;
    _persist();
  }

  Set<int> bookmarks(String path) =>
      (_bookmarks[path] ?? const <int>[]).toSet();

  bool isBookmarked(String path, int page) =>
      (_bookmarks[path] ?? const <int>[]).contains(page);

  void toggleBookmark(String path, int page) {
    final List<int> list = _bookmarks.putIfAbsent(path, () => <int>[]);
    if (list.contains(page)) {
      list.remove(page);
    } else {
      list.add(page);
      list.sort();
    }
    _persist();
  }

  void _persist() {
    final Map<String, dynamic> data = <String, dynamic>{
      'recent': _recent.map(
        (String k, RecentEntry v) => MapEntry<String, dynamic>(k, v.toJson()),
      ),
      'bookmarks': _bookmarks,
    };
    SharedPreferences.getInstance()
        .then((SharedPreferences p) => p.setString(_key, jsonEncode(data)));
  }
}
