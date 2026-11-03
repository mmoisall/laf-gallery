import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 즐겨찾기 항목의 종류.
enum FavoriteKind {
  /// 폴더·책 파일 자체를 등록한 '바로가기'.
  shortcut,

  /// 책 파일 안의 페이지, 폴더 안의 미디어를 가리키는 '북마크'.
  bookmark,
}

/// 북마크의 고유 id(같은 대상의 여러 위치를 구분한다).
String favoriteBookmarkId(String path, int index) => '$path#$index';

/// 즐겨찾기한 파일/폴더 한 건.
class FavoriteEntry {
  /// 고유 id. 바로가기는 [path], 북마크는 [favoriteBookmarkId] 값.
  final String id;

  /// 목록에 보여 줄 이름.
  final String name;

  /// 바로가기가 폴더인가(북마크는 false).
  final bool isFolder;

  /// 담고 있는 폴더 경로(표시와 '갤모드로 그 위치 열기'에 쓴다).
  final String location;

  /// 바로가기인지 북마크인지.
  final FavoriteKind kind;

  /// 열 대상(책 파일·미디어 파일·폴더 경로).
  final String path;

  /// 북마크 위치: 책은 페이지(0부터), 폴더는 미디어 순번(0부터). 바로가기는 0.
  final int index;

  /// 담긴 그룹 id(없으면 null = 기본 그룹).
  final String? groupId;

  const FavoriteEntry({
    required this.id,
    required this.name,
    required this.isFolder,
    this.location = '',
    this.kind = FavoriteKind.shortcut,
    this.path = '',
    this.index = 0,
    this.groupId,
  });

  /// 바로가기 한 건.
  factory FavoriteEntry.shortcut({
    required String path,
    required String name,
    required bool isFolder,
    String location = '',
  }) =>
      FavoriteEntry(
        id: path,
        name: name,
        isFolder: isFolder,
        location: location,
        kind: FavoriteKind.shortcut,
        path: path,
      );

  /// 북마크 한 건(책 페이지 / 폴더 안 미디어).
  factory FavoriteEntry.bookmark({
    required String path,
    required String name,
    required int index,
    String location = '',
    bool isFolder = false,
    String? groupId,
  }) =>
      FavoriteEntry(
        id: favoriteBookmarkId(path, index),
        name: name,
        isFolder: isFolder,
        location: location,
        kind: FavoriteKind.bookmark,
        path: path,
        index: index,
        groupId: groupId,
      );

  /// 그룹만 바꾼 사본.
  FavoriteEntry copyWithGroup(String? groupId) => FavoriteEntry(
        id: id,
        name: name,
        isFolder: isFolder,
        location: location,
        kind: kind,
        path: path,
        index: index,
        groupId: groupId,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'folder': isFolder,
        'loc': location,
        'kind': kind == FavoriteKind.bookmark ? 'b' : 's',
        'path': path,
        'idx': index,
        if (groupId != null) 'g': groupId,
      };

  static FavoriteEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final Object? id = raw['id'];
    if (id is! String || id.isEmpty) return null;
    final bool bookmark = raw['kind'] == 'b';
    return FavoriteEntry(
      id: id,
      name: raw['name'] as String? ?? id,
      isFolder: raw['folder'] as bool? ?? false,
      location: raw['loc'] as String? ?? '',
      // 예전 저장값에는 kind/path가 없다 -> 바로가기로 본다.
      kind: bookmark ? FavoriteKind.bookmark : FavoriteKind.shortcut,
      path: raw['path'] as String? ?? id,
      index: raw['idx'] as int? ?? 0,
      groupId: raw['g'] as String?,
    );
  }
}

/// 즐겨찾기 북마크 그룹.
class FavoriteGroup {
  final String id;
  final String name;

  const FavoriteGroup({required this.id, required this.name});

  Map<String, Object?> toJson() => <String, Object?>{'id': id, 'n': name};

  static FavoriteGroup? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final Object? id = raw['id'];
    if (id is! String || id.isEmpty) return null;
    return FavoriteGroup(id: id, name: raw['n'] as String? ?? id);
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

  /// [init]을 마쳤는지. 위젯을 그리는 중에 안전하게 확인할 때 쓴다.
  static bool get isReady => _instance != null;

  List<FavoriteEntry> _entries = <FavoriteEntry>[];

  List<FavoriteGroup> _groups = <FavoriteGroup>[];

  /// 사용자가 만든 북마크 그룹(추가 순).
  List<FavoriteGroup> get groups => List<FavoriteGroup>.unmodifiable(_groups);

  List<FavoriteEntry> get entries => List<FavoriteEntry>.unmodifiable(_entries);

  bool contains(String id) => _entries.any((FavoriteEntry e) => e.id == id);

  /// 바로가기(폴더·책 파일 자체)가 등록돼 있는가.
  bool hasShortcut(String path) => contains(path);

  /// 그 대상에 등록된 북마크들(위치 오름차순).
  List<FavoriteEntry> bookmarksOf(String path) {
    final List<FavoriteEntry> out = _entries
        .where((FavoriteEntry e) =>
            e.kind == FavoriteKind.bookmark && e.path == path)
        .toList();
    out.sort((FavoriteEntry a, FavoriteEntry b) => a.index.compareTo(b.index));
    return out;
  }

  bool hasBookmark(String path, int index) =>
      contains(favoriteBookmarkId(path, index));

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
    final List<String> rawGroups = p.getStringList('favGroups') ?? <String>[];
    final List<FavoriteGroup> groups = <FavoriteGroup>[];
    for (final String line in rawGroups) {
      try {
        final FavoriteGroup? g = FavoriteGroup.fromJson(jsonDecode(line) as Object?);
        if (g != null) groups.add(g);
      } catch (_) {
        // 손상된 그룹은 건너뛴다.
      }
    }
    s._groups = groups;
    _instance = s;
  }

  /// 새 그룹을 만든다. 빈 이름이면 무시.
  void addGroup(String name) {
    final String n = name.trim();
    if (n.isEmpty) return;
    _groups = <FavoriteGroup>[
      ..._groups,
      FavoriteGroup(id: 'g${DateTime.now().microsecondsSinceEpoch}', name: n),
    ];
    _persist();
    notifyListeners();
  }

  void renameGroup(String id, String name) {
    final String n = name.trim();
    if (n.isEmpty) return;
    for (int i = 0; i < _groups.length; i++) {
      if (_groups[i].id == id) {
        _groups[i] = FavoriteGroup(id: id, name: n);
        _persist();
        notifyListeners();
        return;
      }
    }
  }

  /// 그룹을 지운다. 담겨 있던 북마크는 기본 그룹으로 돌아간다.
  void removeGroup(String id) {
    final int before = _groups.length;
    _groups = <FavoriteGroup>[
      for (final FavoriteGroup g in _groups)
        if (g.id != id) g,
    ];
    if (_groups.length == before) return;
    for (int i = 0; i < _entries.length; i++) {
      if (_entries[i].groupId == id) {
        _entries[i] = _entries[i].copyWithGroup(null);
      }
    }
    _persist();
    notifyListeners();
  }

  /// 북마크를 그룹에 넣는다(null = 기본 그룹).
  void setEntryGroup(String entryId, String? groupId) {
    bool changed = false;
    for (int i = 0; i < _entries.length; i++) {
      if (_entries[i].id == entryId && _entries[i].groupId != groupId) {
        _entries[i] = _entries[i].copyWithGroup(groupId);
        changed = true;
      }
    }
    if (!changed) return;
    _persist();
    notifyListeners();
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

  /// 바로가기를 켜고 끈다. 켜졌으면 true.
  bool toggleShortcut({
    required String path,
    required String name,
    required bool isFolder,
    String location = '',
  }) =>
      toggle(FavoriteEntry.shortcut(
        path: path,
        name: name,
        isFolder: isFolder,
        location: location,
      ));

  /// 북마크를 켜고 끈다. 켜졌으면 true.
  bool toggleBookmark({
    required String path,
    required String name,
    required int index,
    String location = '',
  }) =>
      toggle(FavoriteEntry.bookmark(
        path: path,
        name: name,
        index: index,
        location: location,
      ));

  void _persist() {
    final List<String> raw =
        _entries.map((FavoriteEntry e) => jsonEncode(e.toJson())).toList();
    SharedPreferences.getInstance()
        .then((SharedPreferences p) {
      p.setStringList('favEntries', raw);
      p.setStringList('favGroups',
          _groups.map((FavoriteGroup g) => jsonEncode(g.toJson())).toList());
    });
  }
}
