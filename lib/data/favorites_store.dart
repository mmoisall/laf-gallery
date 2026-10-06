import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 즐겨찾기한 파일/폴더 한 건.
class FavoriteEntry {
  final String id;
  final String name;
  final bool isFolder;
  final String location;

  const FavoriteEntry({
    required this.id,
    required this.name,
    required this.isFolder,
    this.location = '',
  });

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'folder': isFolder,
        'loc': location,
      };

  static FavoriteEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final Object? id = raw['id'];
    if (id is! String || id.isEmpty) return null;
    return FavoriteEntry(
      id: id,
      name: raw['name'] as String? ?? id,
      isFolder: raw['folder'] as bool? ?? false,
      location: raw['loc'] as String? ?? '',
    );
  }
}

/// 즐겨찾기 목록을 보관한다.
class FavoritesStore extends ChangeNotifier {
  FavoritesStore._();

  static FavoritesStore? _instance;

  static FavoritesStore get instance {
    final FavoritesStore? i = _instance;
    if (i == null) {
      throw StateError('FavoritesStore.init() must be awaited before use');
    }
    return i;
  }

  List<FavoriteEntry> _entries = <FavoriteEntry>[];

  List<FavoriteEntry> get entries => List<FavoriteEntry>.unmodifiable(_entries);

  bool contains(String id) => _entries.any((FavoriteEntry e) => e.id == id);

  static Future<void> init() async {
    final SharedPreferences p = await SharedPreferences.getInstance();
    final FavoritesStore s = FavoritesStore._();
    final List<String> raw = p.getStringList('favEntries') ?? <String>[];
    final List<FavoriteEntry> parsed = <FavoriteEntry>[];
    for (final String line in raw) {
      try {
        final FavoriteEntry? e =
            FavoriteEntry.fromJson(jsonDecode(line) as Object?);
        if (e != null) parsed.add(e);
      } catch (_) {
        // 손상된 항목은 건너뛴다.
      }
    }
    s._entries = parsed;
    _instance = s;
  }

  void add(FavoriteEntry entry) {
    if (entry.id.isEmpty || contains(entry.id)) return;
    _entries = <FavoriteEntry>[entry, ..._entries];
    _persist();
    notifyListeners();
  }

  void remove(String id) {
    final int before = _entries.length;
    _entries.removeWhere((FavoriteEntry e) => e.id == id);
    if (_entries.length == before) return;
    _persist();
    notifyListeners();
  }

  /// 있으면 제거, 없으면 추가. 추가되었으면 true.
  bool toggle(FavoriteEntry entry) {
    if (contains(entry.id)) {
      remove(entry.id);
      return false;
    }
    add(entry);
    return true;
  }

  void _persist() {
    final List<String> raw =
        _entries.map((FavoriteEntry e) => jsonEncode(e.toJson())).toList();
    SharedPreferences.getInstance()
        .then((SharedPreferences p) => p.setStringList('favEntries', raw));
  }
}
