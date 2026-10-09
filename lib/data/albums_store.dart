import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_text.dart';
import 'file_kinds.dart';

/// 앨범 UI가 다루는 컬렉션 종류.
///
/// - [photo]: 기기 사진 폴더(MediaStore 앨범).
/// - [book]: 아카이브(zip · 7z · cbz …)가 든 폴더.
///
/// 두 종류는 같은 앨범/그룹/숨김 구조를 공유하지만 저장 키가 분리된다.
enum CollectionKind { photo, book }

/// 종류별 표시 이름(화면 제목 등).
String collectionTitle(CollectionKind kind) =>
    kind == CollectionKind.book ? tr('라이브러리') : tr('앨범');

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

/// 등록된 그룹. 폴더와 하위 그룹을 담을 수 있다(트리).
class AlbumGroup extends AlbumNode {
  @override
  final String id;
  @override
  final String name;

  /// 자식(폴더 또는 하위 그룹). 등록 순서를 유지한다.
  final List<AlbumNode> children;

  AlbumGroup({
    required this.id,
    required this.name,
    List<AlbumNode>? children,
  }) : children = children ?? <AlbumNode>[];
}

/// 트리 안에서 노드 하나의 위치(부모와 인덱스).
class _Loc {
  final AlbumNode node;

  /// 부모 그룹. 루트면 null.
  final AlbumGroup? parent;
  final int index;

  const _Loc({required this.node, required this.parent, required this.index});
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

  static int _groupSeq = 0;

  /// 그룹 id를 새로 만든다(같은 밀리초에 겹쳐도 유일하도록 일련번호를 붙인다).
  static String newGroupId() =>
      'g:${DateTime.now().millisecondsSinceEpoch}:${_groupSeq++}';

  // --- 조회(트리 재귀) -----------------------------------------------------

  /// 트리 어디에 있든 [albumId] 폴더를 찾는다.
  AlbumFolder? _findFolder(String albumId) {
    AlbumFolder? walk(List<AlbumNode> nodes) {
      for (final AlbumNode n in nodes) {
        if (n is AlbumFolder && n.albumId == albumId) return n;
        if (n is AlbumGroup) {
          final AlbumFolder? r = walk(n.children);
          if (r != null) return r;
        }
      }
      return null;
    }

    return walk(_items);
  }

  /// [albumId]가 트리 어디에든 등록돼 있는지.
  bool isRegistered(String albumId) => _findFolder(albumId) != null;

  /// 등록된 항목 [id]가 '책 파일'인지(확장자로 판별).
  ///
  /// 예전에 등록한 값은 폴더 경로라 확장자가 없으므로 false가 되고, 그대로
  /// 폴더로 동작한다(하위 호환). 파일이면 갤모드 대신 책 미리보기로 연다.
  bool isFileEntry(String id) => isBookName(id);

  /// 그룹 id로 그룹을 찾는다(트리 전체 재귀).
  AlbumGroup? groupById(String id) {
    AlbumGroup? walk(List<AlbumNode> nodes) {
      for (final AlbumNode n in nodes) {
        if (n is! AlbumGroup) continue;
        if (n.id == id) return n;
        final AlbumGroup? r = walk(n.children);
        if (r != null) return r;
      }
      return null;
    }

    return walk(_items);
  }

  /// 노드 id로 폴더/그룹을 찾는다(트리 전체 재귀).
  AlbumNode? nodeById(String id) {
    AlbumNode? walk(List<AlbumNode> nodes) {
      for (final AlbumNode n in nodes) {
        if (n.id == id) return n;
        if (n is AlbumGroup) {
          final AlbumNode? r = walk(n.children);
          if (r != null) return r;
        }
      }
      return null;
    }

    return walk(_items);
  }

  /// 그룹의 자식 목록(등록 순서). 없으면 빈 목록.
  List<AlbumNode> childrenOfGroup(String id) {
    final AlbumGroup? g = groupById(id);
    return g == null ? const <AlbumNode>[] : List<AlbumNode>.of(g.children);
  }

  /// 그룹의 깊이(루트 그룹 = 0). 없으면 -1.
  int depthOfGroup(String id) {
    int walk(List<AlbumNode> nodes, int depth) {
      for (final AlbumNode n in nodes) {
        if (n is! AlbumGroup) continue;
        if (n.id == id) return depth;
        final int r = walk(n.children, depth + 1);
        if (r >= 0) return r;
      }
      return -1;
    }

    return walk(_items, 0);
  }

  /// [g]의 하위 트리에 [id]가 있는지(자기 자신 포함).
  bool _subtreeContains(AlbumGroup g, String id) =>
      g.id == id ||
      g.children.any(
          (AlbumNode c) => c is AlbumGroup && _subtreeContains(c, id));

  _Loc? _locate(String id) {
    for (int i = 0; i < _items.length; i++) {
      final AlbumNode n = _items[i];
      if (n.id == id) return _Loc(node: n, parent: null, index: i);
      if (n is AlbumGroup) {
        final _Loc? r = _locateIn(n, id);
        if (r != null) return r;
      }
    }
    return null;
  }

  _Loc? _locateIn(AlbumGroup parent, String id) {
    for (int i = 0; i < parent.children.length; i++) {
      final AlbumNode n = parent.children[i];
      if (n.id == id) return _Loc(node: n, parent: parent, index: i);
      if (n is AlbumGroup) {
        final _Loc? r = _locateIn(n, id);
        if (r != null) return r;
      }
    }
    return null;
  }

  // --- 변경 ----------------------------------------------------------------

  /// 루트에 폴더를 등록한다(이미 트리 어디든 등록돼 있으면 무시).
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

  /// 루트에 그룹을 추가한다(같은 id가 이미 트리 어디든 있으면 무시).
  Future<void> addGroup(AlbumGroup g) async {
    if (g.id.isEmpty || nodeById(g.id) != null) return;
    _items.add(g);
    await _persist();
    notifyListeners();
  }

  /// 새 그룹을 만든다. [parentId]가 null이면 루트, 아니면 그 그룹의 하위로.
  ///
  /// 새 그룹 id를 돌려준다(부모를 못 찾으면 null).
  Future<String?> createGroup({
    String? parentId,
    required String name,
  }) async {
    final String id = newGroupId();
    final AlbumGroup g = AlbumGroup(id: id, name: name);
    if (parentId == null) {
      _items.add(g);
    } else {
      final AlbumGroup? parent = groupById(parentId);
      if (parent == null) return null;
      parent.children.add(g);
    }
    await _persist();
    notifyListeners();
    return id;
  }

  /// [groupId] 그룹에 폴더/그룹을 넣는다.
  ///
  /// 같은 id가 이미 트리 어디든 있으면 무시한다(중복 방지).
  /// 자기 자신이나 자기 하위로 넣으려 하면 무시한다(순환 방지).
  Future<void> addToGroup(String groupId, AlbumNode child) async {
    final AlbumGroup? g = groupById(groupId);
    if (g == null || child.id.isEmpty) return;
    if (nodeById(child.id) != null) return;
    if (child is AlbumGroup && _subtreeContains(child, groupId)) return;
    g.children.add(child);
    await _persist();
    notifyListeners();
  }

  /// [id] 노드를 [parentGroupId] 아래로 옮긴다(null이면 루트).
  ///
  /// 자기 자신의 하위로 옮기려 하면 무시한다(순환 방지).
  Future<void> moveTo(String id, String? parentGroupId) async {
    if (id == parentGroupId) return;
    final _Loc? loc = _locate(id);
    if (loc == null) return;
    if (parentGroupId == null) {
      if (loc.parent == null) return; // 이미 루트.
      // 그룹 안에 있던 것은 그 그룹에서 빼고 루트로 올린다.
      loc.parent!.children.removeAt(loc.index);
      _items.add(loc.node);
    } else {
      final AlbumGroup? target = groupById(parentGroupId);
      if (target == null) return;
      if (loc.node is AlbumGroup &&
          _subtreeContains(loc.node as AlbumGroup, parentGroupId)) {
        return; // 자기 하위로는 못 옮긴다.
      }
      if (identical(loc.parent, target)) return; // 이미 그 그룹 안.
      if (loc.parent == null) {
        _items.removeAt(loc.index);
      } else {
        loc.parent!.children.removeAt(loc.index);
      }
      target.children.add(loc.node);
    }
    await _persist();
    notifyListeners();
  }

  /// 트리 어디에 있든 폴더/그룹을 삭제한다(하위 그룹은 함께 사라진다).
  Future<void> remove(String id) async {
    final _Loc? loc = _locate(id);
    if (loc == null) return;
    if (loc.parent == null) {
      _items.removeAt(loc.index);
    } else {
      loc.parent!.children.removeAt(loc.index);
    }
    await _persist();
    notifyListeners();
  }

  /// 폴더/그룹의 이름을 바꾼다(트리 어디에 있든).
  Future<void> rename(String id, String name) async {
    final _Loc? loc = _locate(id);
    if (loc == null || id.isEmpty) return;
    if (loc.node.name == name) return;
    final AlbumNode replacement = switch (loc.node) {
      AlbumFolder(:final String albumId) =>
        AlbumFolder(albumId: albumId, name: name),
      AlbumGroup(
        :final String id,
        :final List<AlbumNode> children
      ) =>
        AlbumGroup(id: id, name: name, children: children),
    };
    if (loc.parent == null) {
      _items[loc.index] = replacement;
    } else {
      loc.parent!.children[loc.index] = replacement;
    }
    await _persist();
    notifyListeners();
  }

  /// 그룹의 직계 자식 중 [albumId] 폴더를 뺀다.
  Future<void> removeFromGroup(String groupId, String albumId) async {
    final AlbumGroup? g = groupById(groupId);
    if (g == null) return;
    final int before = g.children.length;
    g.children
        .removeWhere((AlbumNode c) => c is AlbumFolder && c.albumId == albumId);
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

  // --- 저장 ---------------------------------------------------------------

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
    if (t == 'g') {
      final String? id = e['id'] as String?;
      if (id == null || id.isEmpty) return null;
      final List<AlbumNode> kids = <AlbumNode>[];
      final Object? ch = e['children'];
      if (ch is List) {
        for (final Object? c in ch) {
          final AlbumNode? n = _nodeFromJson(c);
          if (n != null) kids.add(n);
        }
      }
      return AlbumGroup(
        id: id,
        name: (e['name'] as String?) ?? '',
        children: kids,
      );
    }
    // 'f' 또는 예전 1단계 형식(t 없이 id/name만 있는 폴더).
    return _folderFromJson(e);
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
          :final List<AlbumNode> children
        ) =>
          <String, dynamic>{
            't': 'g',
            'id': id,
            'name': name,
            'children': <Object>[
              for (final AlbumNode c in children) _nodeJson(c),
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