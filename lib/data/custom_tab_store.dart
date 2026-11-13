import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Custom 탭에 놓을 수 있는 항목 종류.
enum CustomTabKind { favorites, history, albums, library, network, shortcut }

/// Custom 탭에 사용자가 놓은 카드 한 장.
@immutable
class CustomTabItem {
  final String id;
  final CustomTabKind kind;
  final String title;
  final String subtitle;
  final String path;
  final bool isFolder;

  const CustomTabItem({
    required this.id,
    required this.kind,
    required this.title,
    this.subtitle = '',
    this.path = '',
    this.isFolder = false,
  });

  factory CustomTabItem.builtin(CustomTabKind kind) {
    final (String title, String subtitle) = switch (kind) {
      CustomTabKind.favorites => ('즐겨찾기', '모아 둔 항목'),
      CustomTabKind.history => ('히스토리', '최근에 본 항목'),
      CustomTabKind.albums => ('앨범', '등록한 사진 폴더'),
      CustomTabKind.library => ('라이브러리', '등록한 책 폴더'),
      CustomTabKind.network => ('네트워크', 'SMB · FTP · WebDAV'),
      CustomTabKind.shortcut => ('바로가기', ''),
    };
    return CustomTabItem(
      id: kind.name,
      kind: kind,
      title: title,
      subtitle: subtitle,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'kind': kind.name,
    'title': title,
    'subtitle': subtitle,
    'path': path,
    'isFolder': isFolder,
  };

  static CustomTabItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final String id = raw['id'] as String? ?? '';
    final String kindName = raw['kind'] as String? ?? '';
    if (id.isEmpty) return null;
    CustomTabKind? kind;
    for (final CustomTabKind k in CustomTabKind.values) {
      if (k.name == kindName) kind = k;
    }
    if (kind == null) return null;
    final String title = raw['title'] as String? ?? '';
    if (title.isEmpty) return null;
    return CustomTabItem(
      id: id,
      kind: kind,
      title: title,
      subtitle: raw['subtitle'] as String? ?? '',
      path: raw['path'] as String? ?? '',
      isFolder: raw['isFolder'] as bool? ?? false,
    );
  }
}

/// Custom 탭의 사용자 구성. 순서 그대로 저장한다.
class CustomTabStore extends ChangeNotifier {
  CustomTabStore._();

  static const String _prefsKey = 'customTabItems';
  static CustomTabStore? _instance;

  static CustomTabStore get instance {
    final CustomTabStore? i = _instance;
    if (i == null) {
      throw StateError('CustomTabStore.init() must be awaited before use');
    }
    return i;
  }

  static CustomTabStore? get instanceOrNull => _instance;

  List<CustomTabItem> _items = <CustomTabItem>[];

  List<CustomTabItem> get items => List<CustomTabItem>.unmodifiable(_items);
  bool get isEmpty => _items.isEmpty;

  static Future<void> init() async {
    final SharedPreferences p = await SharedPreferences.getInstance();
    final CustomTabStore s = CustomTabStore._();
    final List<CustomTabItem> parsed = <CustomTabItem>[];
    final String? raw = p.getString(_prefsKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final Object? json = jsonDecode(raw);
        if (json is List) {
          for (final Object? e in json) {
            final CustomTabItem? item = CustomTabItem.fromJson(e);
            if (item != null &&
                !parsed.any((CustomTabItem x) => x.id == item.id)) {
              parsed.add(item);
            }
          }
        }
      } catch (_) {
        // 깨진 저장값은 빈 구성으로 시작한다.
      }
    }
    s._items = parsed;
    _instance = s;
  }

  bool contains(String id) => _items.any((CustomTabItem e) => e.id == id);

  bool add(CustomTabItem item) {
    if (contains(item.id)) return false;
    _items.add(item);
    _persist();
    notifyListeners();
    return true;
  }

  void remove(String id) {
    final int i = _items.indexWhere((CustomTabItem e) => e.id == id);
    if (i < 0) return;
    _items.removeAt(i);
    _persist();
    notifyListeners();
  }

  void reorder(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _items.length) return;
    if (newIndex > oldIndex) newIndex--;
    newIndex = newIndex.clamp(0, _items.length - 1);
    if (oldIndex == newIndex) return;
    final CustomTabItem item = _items.removeAt(oldIndex);
    _items.insert(newIndex, item);
    _persist();
    notifyListeners();
  }

  void reset() {
    if (_items.isEmpty) return;
    _items = <CustomTabItem>[];
    _persist();
    notifyListeners();
  }

  void _persist() {
    SharedPreferences.getInstance().then((SharedPreferences p) {
      p.setString(
        _prefsKey,
        jsonEncode(<Map<String, Object?>>[
          for (final CustomTabItem item in _items) item.toJson(),
        ]),
      );
    });
  }
}
