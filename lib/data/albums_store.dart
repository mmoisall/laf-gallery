import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 앨범 UI가 다루는 컬렉션 종류.
///
/// - [photo]: 기기 사진 폴더(MediaStore 앨범).
/// - [book]: 아카이브(zip · 7z · cbz …)가 든 폴더.
///
/// 두 종류는 같은 앨범/그룹/숨김 구조를 공유하지만 저장 키가 분리된다.
enum CollectionKind { photo, book }

/// 종류별 표시 이름(화면 제목 등).
String collectionTitle(CollectionKind kind) =>
    kind == CollectionKind.book ? '라이브러리' : '앨범';

/// 등록된 항목(폴더/그룹)의 공통 표현.
sealed class AlbumNode {
  const AlbumNode();

  String get id;
  String get name;
}

/// 등록된 폴더 한 건.
///
/// [albumId]는 사진이면 앨범 id, 라이브러리면 폴더의 절대 경로다.
/// [id]는 [albumId]와 같다.
class AlbumFolder extends AlbumNode {
  final String albumId;
  @override
  final String name;

  const AlbumFolder({required this.albumId, required this.name});

  @override
  String get id => albumId;
}

/// 등록된 그룹. 여러 폴더를 담는다.
class AlbumGroup extends AlbumNode {
  @override
  final String id;
  @override
  final String name;
  final List<AlbumFolder> children;

  AlbumGroup({
    required this.id,
    required this.name,
    List<AlbumFolder>? children,
  }) : children = children ?? <AlbumFolder>[];
}

/// 앨범(사진) / 라이브러리(책 폴더)의 등록 목록·숨김 상태를 보관한다.
///
/// SharedPreferences에 JSON 한 덩어리로 저장한다([CollectionKind]별 키 분리).
/// init 전에도 메모리 기본값으로 동작한다.
class AlbumsStore extends ChangeNotifier {
  /// 사진(앨범) 저장 키.
  static const String _keyPhoto = 'albums.v1';

  /// 책(라이브러리) 저장 키.
  static const String _keyBook = 'library.v1';

  final CollectionKind kind;
  final List<AlbumNode> _items = <AlbumNode>[];
  final Set<String> _hidden = <String>{};

  AlbumsStore._(this.kind);

  static final Map<CollectionKind, AlbumsStore> _instances =
      <CollectionKind, AlbumsStore>{};

  /// [kind] 종류의 인스턴스를 돌려준다. 없으면 메모리 기본값으로 만든다.
  static AlbumsStore forKind(CollectionKind kind) =>
      _instances.putIfAbsent(kind, () => AlbumsStore._(kind));

  /// 사진(앨범) 스토어(기존 호출부 호환).
  static AlbumsStore get instance => forKind(CollectionKind.photo);

  static String _prefsKey(CollectionKind kind) =>
      kind == CollectionKind.book ? _keyBook : _keyPhoto;

  /// 저장된 목록을 읽어 온다. 잘못된 JSON은 조용히 무시한다.
  static Future<void> init([CollectionKind kind = CollectionKind.photo]) async {
    final AlbumsStore s = forKind(kind);
    try {
      final SharedPreferences p = await SharedPreferences.getInstance();
      s._load(p.getString(_prefsKey(kind)));
    } catch (_) {
      // 저장소를 못 쓰는 환경 — 메모리 상태를 유지한다.
    }
  }

  /// 등록 순서를 유지한 루트 항목 목록.
  List<AlbumNode> get items => List<AlbumNode>.unmodifiable(_items);

  /// 등록 화면에서 감출 폴더 id 집합.
  Set<String> get hiddenAlbumIds => Set<String>.unmodifiable(_hidden);

  /// 그룹 id를 새로 만든다.
  static String newGroupId() => 'g:${DateTime.now().millisecondsSinceEpoch}';

  /// [albumId]가 루트 또는 그룹 안에 등록돼 있는지.
  bool isRegistered(String albumId) => _findFolder(albumId) != null;

  AlbumFolder? _findFolder(String albumId) {
    for (final AlbumNode n in _items) {
      if (n is AlbumFolder && n.albumId == albumId) return n;
      if (n is AlbumGroup) {
        for (final AlbumFolder f in n.children) {
          if (f.albumId == albumId) return f;
        }
      }
    }
    return null;
  }

  AlbumGroup? _group(String groupId) {
    for (final AlbumNode n in _items) {
      if (n is AlbumGroup && n.id == groupId) return n;
    }
    return null;
  }

  /// 루트에 폴더를 등록한다(이미 어디든 등록돼 있으면 무시).
  Future<void> addFolder(AlbumFolder f) async {
    if (f.albumId.isEmpty || isRegistered(f.albumId)) return;
    _items.add(f);
    await _persist();
    notifyListeners();
  }

  /// 여러 폴더를 한 번에 등록한다(중복은 건너뜀).
  Future<void> addFolders(Iterable<AlbumFolder> list) async {
    bool changed = false;
    for (final AlbumFolder f in list) {
      if (f.albumId.isEmpty || isRegistered(f.albumId)) continue;
      _items.add(f);
      changed = true;
    }
    if (!changed) return;
    await _persist();
    notifyListeners();
  }

  /// 그룹을 추가한다(같은 id가 이미 있으면 무시).
  Future<void> addGroup(AlbumGroup g) async {
    if (g.id.isEmpty) return;
    if (_items.any((AlbumNode n) => n.id == g.id)) return;
    _items.add(g);
    await _persist();
    notifyListeners();
  }

  /// 루트에서 폴더/그룹을 삭제한다.
  Future<void> remove(String id) async {
    final int before = _items.length;
    _items.removeWhere((AlbumNode n) => n.id == id);
    if (_items.length == before) return;
    await _persist();
    notifyListeners();
  }

  /// 폴더/그룹의 이름을 바꾼다(그룹 안 폴더 포함).
  Future<void> rename(String id, String name) async {
    for (int i = 0; i < _items.length; i++) {
      final AlbumNode n = _items[i];
      if (n.id == id) {
        final AlbumNode replacement;
        if (n is AlbumFolder) {
          replacement = AlbumFolder(albumId: n.albumId, name: name);
        } else if (n is AlbumGroup) {
          replacement = AlbumGroup(id: n.id, name: name, children: n.children);
        } else {
          continue;
        }
        _items[i] = replacement;
        await _persist();
        notifyListeners();
        return;
      }
      if (n is AlbumGroup) {
        final int ci = n.children.indexWhere((AlbumFolder f) => f.albumId == id);
        if (ci >= 0) {
          n.children[ci] = AlbumFolder(albumId: id, name: name);
          await _persist();
          notifyListeners();
          return;
        }
      }
    }
  }

  /// 그룹에 폴더를 넣는다(루트에 있던 같은 폴더는 옮긴다).
  Future<void> addToGroup(String groupId, AlbumFolder f) async {
    final AlbumGroup? g = _group(groupId);
    if (g == null || f.albumId.isEmpty) return;
    if (g.children.any((AlbumFolder c) => c.albumId == f.albumId)) return;
    _items.removeWhere(
        (AlbumNode n) => n is AlbumFolder && n.albumId == f.albumId);
    g.children.add(f);
    await _persist();
    notifyListeners();
  }

  /// 그룹에서 폴더를 뺀다.
  Future<void> removeFromGroup(String groupId, String albumId) async {
    final AlbumGroup? g = _group(groupId);
    if (g == null) return;
    final int before = g.children.length;
    g.children.removeWhere((AlbumFolder c) => c.albumId == albumId);
    if (g.children.length == before) return;
    await _persist();
    notifyListeners();
  }

  /// 폴더를 등록 화면에서 숨기거나 되돌린다.
  Future<void> setHidden(String albumId, bool hidden) async {
    if (albumId.isEmpty) return;
    final bool changed = hidden ? _hidden.add(albumId) : _hidden.remove(albumId);
    if (!changed) return;
    await _persist();
    notifyListeners();
  }

  /// 테스트용: 저장소를 읽지 않고 상태를 직접 지정한다.
  @visibleForTesting
  void loadForTest(String? raw) => _load(raw);

  /// 테스트용: 인스턴스를 메모리 값으로 초기화한다.
  @visibleForTesting
  static void resetForTest(
    List<AlbumNode> items,
    Set<String> hidden, {
    CollectionKind kind = CollectionKind.photo,
  }) {
    final AlbumsStore s = forKind(kind);
    s._items
      ..clear()
      ..addAll(items);
    s._hidden
      ..clear()
      ..addAll(hidden);
  }

  void _load(String? raw) {
    _items.clear();
    _hidden.clear();
    if (raw == null || raw.isEmpty) return;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final Object? items = decoded['items'];
      if (items is List) {
        for (final Object? e in items) {
          final AlbumNode? n = _nodeFromJson(e);
          if (n != null) _items.add(n);
        }
      }
      final Object? hidden = decoded['hidden'];
      if (hidden is List) {
        for (final Object? id in hidden) {
          if (id is String && id.isNotEmpty) _hidden.add(id);
        }
      }
    } catch (_) {
      // 잘못된 JSON — 빈 상태로 둔다.
      _items.clear();
      _hidden.clear();
    }
  }

  static AlbumNode? _nodeFromJson(Object? e) {
    if (e is! Map) return null;
    final String? t = e['t'] as String?;
    if (t == 'f') {
      final AlbumFolder? f = _folderFromJson(e);
      return f;
    }
    if (t == 'g') {
      final String? id = e['id'] as String?;
      if (id == null || id.isEmpty) return null;
      final List<AlbumFolder> kids = <AlbumFolder>[];
      final Object? ch = e['children'];
      if (ch is List) {
        for (final Object? c in ch) {
          final AlbumFolder? f = _folderFromJson(c);
          if (f != null) kids.add(f);
        }
      }
      return AlbumGroup(id: id, name: (e['name'] as String?) ?? '', children: kids);
    }
    return null;
  }

  static AlbumFolder? _folderFromJson(Object? e) {
    if (e is! Map) return null;
    final String? id = e['id'] as String?;
    if (id == null || id.isEmpty) return null;
    return AlbumFolder(albumId: id, name: (e['name'] as String?) ?? '');
  }

  Map<String, dynamic> _toJson() => <String, dynamic>{
        'items': <Object>[
          for (final AlbumNode n in _items) _nodeJson(n),
        ],
        'hidden': _hidden.toList(),
      };

  static Map<String, dynamic> _nodeJson(AlbumNode n) => switch (n) {
        AlbumFolder(:final String albumId, :final String name) =>
          <String, dynamic>{'t': 'f', 'id': albumId, 'name': name},
        AlbumGroup(
          :final String id,
          :final String name,
          :final List<AlbumFolder> children
        ) =>
          <String, dynamic>{
            't': 'g',
            'id': id,
            'name': name,
            'children': <Object>[
              for (final AlbumFolder c in children)
                <String, dynamic>{'id': c.albumId, 'name': c.name},
            ],
          },
      };

  Future<void> _persist() async {
    try {
      final SharedPreferences p = await SharedPreferences.getInstance();
      await p.setString(_prefsKey(kind), jsonEncode(_toJson()));
    } catch (_) {
      // 저장 실패는 무시(메모리 상태는 유지).
    }
  }
}
