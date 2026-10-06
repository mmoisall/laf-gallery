import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb, setEquals;
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/archive_utils.dart';
import '../data/photos_repository.dart';
import '../data/settings_store.dart';
import '../widgets.dart';
import '../widgets/hold_drag_handle.dart';
import '../widgets/label_contrast_scope.dart';
import '../widgets/shell_insets.dart';
import '../widgets/tab_stack.dart';
import 'reading_mode_screen.dart';
import 'settings_screen.dart';

const double _kScopeBannerH = 40;

/// 스크러버 손잡이를 잡으려면 이만큼 눌러야 한다(스치는 터치로 점프 방지).
const Duration _kScrubberHold = Duration(milliseconds: 300);

/// 스크러버 영역(손잡이·라벨)의 부드러운 그림자.
const List<BoxShadow> _kScrubberShadow = <BoxShadow>[
  BoxShadow(
    color: Color(0x59000000),
    blurRadius: 18,
    spreadRadius: -4,
    offset: Offset(0, 6),
  ),
  BoxShadow(
    color: Color(0x2E000000),
    blurRadius: 6,
    spreadRadius: -1,
    offset: Offset(0, 2),
  ),
];

/// 스크러버 라벨 칩의 그림자.
const List<BoxShadow> _kScrubberChipShadow = <BoxShadow>[
  BoxShadow(
    color: Color(0x4D000000),
    blurRadius: 10,
    spreadRadius: -2,
    offset: Offset(0, 3),
  ),
];

/// 스크러버 레일 위치(세로 스크롤=오른쪽, 가로 스크롤=아래).
///
/// 상·하단 영역이 스크롤로 접혀도 화면에서의 위치와 길이가 변하지 않도록
/// 앱바·탭바·하단바가 보이는 상태의 좌표를 기준으로 고정한다.
Widget _scrubberHost({
  required Axis axis,
  required BuildContext context,
  required bool chromeVisible,
  required Widget child,
}) {
  if (axis != Axis.vertical) {
    return Positioned(
      left: 0,
      right: 0,
      height: 200,
      bottom: 0,
      child: child,
    );
  }
  final MediaQueryData mq = MediaQuery.of(context);
  const double reservedBottom = 80;
  final double reservedTop =
      mq.padding.top + kToolbarHeight + kTextTabBarHeight;
  final double extent = (mq.size.height - reservedTop - reservedBottom)
      .clamp(120.0, mq.size.height)
      .toDouble();
  return Positioned(
    // 크롬이 접히면 body가 위로 올라가므로 그만큼 내려 화면 위치를 유지한다.
    top: chromeVisible ? 0 : reservedTop,
    right: 0,
    width: 200,
    height: extent,
    child: child,
  );
}

class GalleryScreen extends StatefulWidget {
  /// 스크롤 방향에 따라 상단 앱바를 감추는 공용 컨트롤러.
  final ScrollChromeController chrome;

  /// 주어지면 이 앨범 id들만 불러온다(전역 설정은 건드리지 않는다).
  final List<String>? albumIds;

  /// 주어지면 앱바 제목으로 쓴다.
  final String? title;

  const GalleryScreen({
    super.key,
    required this.chrome,
    this.albumIds,
    this.title,
  });

  @override
  State<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends State<GalleryScreen> {
  static const int _pageSize = 200;
  /// 첫 화면을 그리기 전에 미리 읽는 페이지 수.
  static const int _firstPaintPages = 2;

  final PhotosRepository _repo = PhotosRepository();
  final ScrollController _scroll = ScrollController();

  /// 주입된 앨범 id(없으면 전역 설정값). 전역 설정은 주입 시 건드리지 않는다.
  Set<String> get _activeAlbumIds {
    final List<String>? injected = widget.albumIds;
    if (injected != null) return injected.toSet();
    return SettingsStore.instance.galleryAlbumIds;
  }

  bool _loading = true;
  bool _denied = false;
  bool _limited = false;
  bool _unsupported = false;
  bool _loadingMore = false;
  bool _hasMore = true;
  PhotoCursor? _cursor;
  int _loadDone = 0;
  int _loadTotal = 0;
  String _loadPhase = '준비 중…';
  final ValueNotifier<bool> _labelsVisible = ValueNotifier<bool>(false);
  Timer? _labelHideTimer;
  DateTime _lastDaysRebuild = DateTime.fromMillisecondsSinceEpoch(0);
  String? _error;
  List<AssetEntity> _assets = <AssetEntity>[];
  List<PhotoDay> _days = <PhotoDay>[];
  PhotoSort _lastSort = SettingsStore.instance.photoSort;
  GalleryLayout _lastLayout = SettingsStore.instance.galleryLayout;
  GalleryAxis _lastAxis = SettingsStore.instance.galleryAxis;
  int _lastLanes = SettingsStore.instance.galleryColumns;
  Set<String> _lastAlbumIds = <String>{...SettingsStore.instance.galleryAlbumIds};
  bool _selecting = false;
  final Set<String> _selected = <String>{};
  /// 확대 후 해당 사진이 보이도록 스크롤할 대상(한 번 처리하면 비운다).
  String? _pendingFocusAssetId;
  List<AssetEntity>? _focusedAssets;
  List<PhotoDay>? _focusedDays;
  String? _focusedTitle;
  double _pinchAccumulator = 1;
  bool _searching = false;
  String _query = '';
  DateTimeRange? _dateRange;
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    _labelHideTimer?.cancel();
    _labelsVisible.dispose();
    widget.chrome.removeListener(_onChrome);
    SettingsStore.instance.removeListener(_onSettings);
    _scroll.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    SettingsStore.instance.addListener(_onSettings);
    widget.chrome.addListener(_onChrome);
    _init();
  }

  /// 스크러버 위치가 크롬(앱바/하단바) 상태를 따라가도록 다시 그린다.
  void _onChrome() {
    if (mounted) setState(() {});
  }

  void _onSettings() {
    final bool sortChanged = SettingsStore.instance.photoSort != _lastSort;
    final bool scopeChanged = widget.albumIds == null &&
        !setEquals(SettingsStore.instance.galleryAlbumIds, _lastAlbumIds);
    final bool columnsChanged =
        SettingsStore.instance.galleryColumns != _lastLanes;
    final bool geometryChanged =
        SettingsStore.instance.galleryLayout != _lastLayout ||
            SettingsStore.instance.galleryAxis != _lastAxis ||
            columnsChanged;
    final double oldFraction = _scroll.hasClients &&
            safeMaxScrollExtent(_scroll) > 0
        ? (_scroll.offset / safeMaxScrollExtent(_scroll)).clamp(0.0, 1.0)
        : 0.0;
    _lastLayout = SettingsStore.instance.galleryLayout;
    _lastAxis = SettingsStore.instance.galleryAxis;
    _lastLanes = SettingsStore.instance.galleryColumns;
    _lastAlbumIds = <String>{...SettingsStore.instance.galleryAlbumIds};
    if (sortChanged || scopeChanged) {
      _lastSort = SettingsStore.instance.photoSort;
      _focusedAssets = null;
      _focusedDays = null;
      _focusedTitle = null;
      _init();
    } else if (mounted) {
      setState(() {
        // 그룹 단위(일/월/년)는 밀도에 따라 달라지므로 열이 바뀌면 다시 묶는다.
        if (columnsChanged) _regroup();
      });
      if (geometryChanged) {
        WidgetsBinding.instance.addPostFrameCallback((Duration _) {
          if (!_scroll.hasClients) return;
          final double max = safeMaxScrollExtent(_scroll);
          _scroll.jumpTo((oldFraction * max).clamp(0.0, max));
        });
      }
    }
  }

  /// 열 수(밀도)에 맞춰 날짜/월/년 그룹으로 묶는다.
  List<PhotoDay> _grouped(List<AssetEntity> assets) => groupAssets(
        assets,
        columns: SettingsStore.instance.galleryColumns,
        sort: SettingsStore.instance.photoSort,
      );

  void _regroup() {
    _days = _grouped(_assets);
    final List<AssetEntity>? focused = _focusedAssets;
    _focusedDays = focused == null ? null : _grouped(focused);
  }

  Future<void> _init() async {
    if (kIsWeb) {
      setState(() {
        _loading = false;
        _unsupported = true;
      });
      return;
    }
    setState(() {
      _loading = true;
      _unsupported = false;
      _error = null;
      _loadPhase = '권한 확인 중…';
      _loadDone = 0;
      _loadTotal = 0;
    });
    try {
      final PermissionState ps = await _repo.requestPermission();
      if (!ps.isAuth) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _denied = true;
          _limited = ps == PermissionState.limited;
        });
        return;
      }
      if (mounted) setState(() => _loadPhase = '앨범 목록 불러오는 중…');
      await _repo.loadPaths();
      await _loadAllAssets();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _denied = false;
        _limited = ps == PermissionState.limited;
      });
      // 첫 화면을 그린 뒤 나머지는 백그라운드로 이어서 읽는다.
      unawaited(_continueLoad());
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<void> _loadAllAssets() async {
    final List<String> ids = _activeAlbumIds.toList();
    _assets = <AssetEntity>[];
    _days = <PhotoDay>[];
    _hasMore = true;
    if (mounted) {
      setState(() {
        _loadPhase = ids.isEmpty
            ? '전체 사진 불러오는 중…'
            : '선택한 폴더 ${ids.length}개 불러오는 중…';
        _loadDone = 0;
        _loadTotal = 0;
      });
    }
    final PhotoCursor cursor = await _repo.openCursor(ids, pageSize: _pageSize);
    _cursor = cursor;
    _loadTotal = cursor.total;
    // 1) 화면에 보이는 만큼만 먼저 읽는다(첫 페이지 그리기).
    for (int i = 0; i < _firstPaintPages && !cursor.done; i++) {
      await _loadMore(notify: false);
    }
    _hasMore = !cursor.done;
    _days = _grouped(_assets);
    _lastDaysRebuild = DateTime.now();
  }

  /// 나머지는 백그라운드로 이어서 읽는다(진행률·미로딩 회색칸 갱신).
  Future<void> _continueLoad() async {
    final PhotoCursor? cursor = _cursor;
    if (cursor == null) return;
    while (mounted && !cursor.done) {
      await _loadMore();
    }
    if (mounted) setState(() {});
  }

  void _onPinchScale(double scaleFactor) {
    _pinchAccumulator *= scaleFactor;
    final List<int> options = SettingsStore.galleryColumnOptions;
    final int index = options.indexOf(SettingsStore.instance.galleryColumns);
    final int current = index < 0 ? 3 : index;
    if (_pinchAccumulator < 0.82) {
      _pinchAccumulator /= 0.82;
      // 줌아웃: 더 좁게. 최대(마지막 값)에서는 더 줄이지 않는다.
      if (current < options.length - 1) {
        final double fraction = _currentScrollFraction;
        SettingsStore.instance.setGalleryColumns(options[current + 1]);
        _rebaseScrollAfterLayout(fraction);
      }
    } else if (_pinchAccumulator > 1.22) {
      _pinchAccumulator /= 1.22;
      // 줌인: 더 넓게.
      if (current > 0) {
        final double fraction = _currentScrollFraction;
        SettingsStore.instance.setGalleryColumns(options[current - 1]);
        _rebaseScrollAfterLayout(fraction);
      }
    }
  }

  double get _currentScrollFraction =>
      _scroll.hasClients && safeMaxScrollExtent(_scroll) > 0
          ? (_scroll.offset / safeMaxScrollExtent(_scroll)).clamp(0.0, 1.0)
          : 0.0;

  void _rebaseScrollAfterLayout(double fraction) {
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      if (!_scroll.hasClients) return;
      final double max = safeMaxScrollExtent(_scroll);
      _scroll.jumpTo((max * fraction).clamp(0.0, max));
    });
  }

  /// 밀집 열(12·24)에서 사진을 탭했을 때: 설정에 따라 확대하거나 바로 연다.
  void _onAssetTap(AssetEntity asset, int index, List<AssetEntity> scope) {
    final int lanes = SettingsStore.instance.galleryColumns;
    if (lanes >= 12 &&
        SettingsStore.instance.denseTapAction == DenseTapAction.zoomIn) {
      _zoomToColumns(lanes >= 24 ? 12 : 7, asset.id);
      return;
    }
    _openReading(scope, index);
  }

  /// 리딩모드로 연다(기기 사진·동영상은 경로를 그때그때 푼다).
  void _openReading(List<AssetEntity> scope, int index, {String? title}) {
    if (scope.isEmpty) return;
    // 정렬/그룹 때문에 넘어온 index가 어긋나도, 누른 항목을 id로 다시 찾는다.
    final AssetEntity tapped = scope[index.clamp(0, scope.length - 1)];
    final int byId = scope.indexWhere((AssetEntity a) => a.id == tapped.id);
    final int start = byId >= 0 ? byId : index.clamp(0, scope.length - 1);
    final List<ReadingItem> items = <ReadingItem>[
      for (final AssetEntity a in scope)
        ReadingItem.lazy(
          a.title ?? (a.type == AssetType.video ? '동영상' : '사진'),
          a.type == AssetType.video
              ? ReadingItemKind.video
              : ReadingItemKind.image,
          () async => (await a.file)?.path,
          id: a.id,
        ),
    ];
    final Widget screen = ReadingModeScreen(
      items: items,
      start: start.clamp(0, items.length - 1),
      // id로 시작 항목을 확정한다(정렬/그룹 때문에 위치가 어긋나도 안전).
      startId: tapped.id,
      title: title ?? _scopeTitle,
    );
    final TabStack? stack = TabStackScope.maybeOf(context);
    if (stack != null) {
      stack.push(screen);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => screen),
    );
  }

  /// 열 수를 [target]으로 바꾸고 해당 사진이 보이도록 스크롤한다.
  void _zoomToColumns(int target, String assetId) {
    _pendingFocusAssetId = assetId;
    SettingsStore.instance.setGalleryColumns(target);
    if (SettingsStore.instance.galleryColumns == target) {
      setState(() {});
    }
  }

  /// 타임라인이 대상 사진 위치로 이동을 마치면 호출된다.
  void _clearFocus() {
    if (_pendingFocusAssetId == null) return;
    _pendingFocusAssetId = null;
  }

  void _exitFocusedGroup() {
    setState(() {
      _focusedAssets = null;
      _focusedDays = null;
      _focusedTitle = null;
    });
  }

  /// Loads a single album and shows it on top of the current scope; the app bar
  /// back arrow returns to the scope view.
  Future<void> _openAlbum(AssetPathEntity path) async {
    setState(() {
      _loading = true;
      _error = null;
      _loadPhase = '${path.name} 불러오는 중…';
      _loadDone = 0;
      _loadTotal = 0;
    });
    try {
      final List<AssetEntity> assets = await _repo.loadAlbumAssets(
        path.id,
        pageSize: _pageSize,
        onProgress: (int done, int total) {
          if (!mounted) return;
          setState(() {
            _loadDone = done;
            _loadTotal = total;
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _focusedAssets = assets;
        _focusedDays = _grouped(assets);
        _focusedTitle = path.name;
        _loading = false;
        _loadTotal = _cursor == null
            ? 0
            : (_cursor!.done ? _assets.length : _cursor!.total);
        _loadDone = _cursor?.processed ?? 0;
      });
      _rebaseScrollAfterLayout(0);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<void> _showAlbumPicker() async {
    if (widget.albumIds != null) return;
    if (_repo.albums.isEmpty) {
      _toast(context, '앨범 목록을 아직 불러오지 못했습니다');
      return;
    }
    final _AlbumPickerResult? result =
        await showModalBottomSheet<_AlbumPickerResult>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext ctx) => _AlbumPickerSheet(
        repo: _repo,
        initial: SettingsStore.instance.galleryAlbumIds,
      ),
    );
    if (result == null || !mounted) return;
    final AssetPathEntity? open = result.openPath;
    if (open != null) {
      await _openAlbum(open);
      return;
    }
    SettingsStore.instance.setGalleryAlbumIds(result.ids);
  }

  bool get _scopeActive =>
      _focusedTitle == null &&
      widget.albumIds == null &&
      SettingsStore.instance.galleryAlbumIds.isNotEmpty;

  /// 상단 제목: 열어둔 폴더 > 선택한 폴더들 > 전체.
  String get _scopeTitle {
    final Set<String> ids = _activeAlbumIds;
    if (ids.isEmpty) return '전체 사진';
    final List<String> names = _repo.albums
        .where((AssetPathEntity p) => ids.contains(p.id))
        .map((AssetPathEntity p) => p.name)
        .toList()
      ..sort();
    if (names.isEmpty) return '선택 폴더 ${ids.length}개';
    if (names.length == 1) return names.first;
    if (names.length == 2) return '${names[0]}, ${names[1]}';
    return '${names.first} 외 ${names.length - 1}개';
  }

  Widget _loadingView() {
    final int total = _loadTotal;
    final int done = _loadDone;
    final double? value =
        total > 0 ? (done / total).clamp(0.0, 1.0).toDouble() : null;
    final int percent = value == null ? 0 : (value * 100).floor();
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SizedBox(
              width: 68,
              height: 68,
              child: CircularProgressIndicator(value: value, strokeWidth: 5),
            ),
            const SizedBox(height: 18),
            Text(
              _loadPhase,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              total > 0
                  ? '$percent%  ·  $done / $total'
                  : '항목 수 확인 중…',
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            if (total > 0)
              LinearProgressIndicator(value: value, minHeight: 6),
            const SizedBox(height: 18),
            Text(
              '사진이 많으면 오래 걸립니다.\n폴더를 선택하면 그 폴더만 불러옵니다.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            if (widget.albumIds == null)
              OutlinedButton.icon(
                onPressed: _repo.albums.isEmpty ? null : _showAlbumPicker,
                icon: const Icon(Icons.folder_open_outlined, size: 18),
                label: const Text('불러올 폴더 선택'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _scopeBanner(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Set<String> ids = SettingsStore.instance.galleryAlbumIds;
    return SizedBox(
      height: _kScopeBannerH,
      child: Material(
        color: scheme.secondaryContainer,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 4, 0),
          child: Row(
            children: <Widget>[
              Icon(Icons.folder_open_outlined,
                  size: 18, color: scheme.onSecondaryContainer),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '폴더 ${ids.length}개만 불러옴 · $_scopeTitle',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      TextStyle(fontSize: 13, color: scheme.onSecondaryContainer),
                ),
              ),
              TextButton(
                onPressed: _showAlbumPicker,
                child: const Text('변경'),
              ),
              TextButton(
                onPressed: () =>
                    SettingsStore.instance.setGalleryAlbumIds(const <String>[]),
                child: const Text('전체'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _loadMore({bool notify = true}) async {
    if (_loadingMore) return;
    final PhotoCursor? cursor = _cursor;
    if (cursor == null || cursor.done) {
      _hasMore = false;
      return;
    }
    _loadingMore = true;
    try {
      final List<AssetEntity> chunk = await cursor.next();
      if (SettingsStore.instance.photoSort == PhotoSort.nameAsc) {
        chunk.sort((AssetEntity a, AssetEntity b) =>
            naturalCompare(a.title ?? a.id, b.title ?? b.id));
        _assets = _mergeSorted(_assets, chunk);
      } else {
        _assets = <AssetEntity>[..._assets, ...chunk];
      }
      _hasMore = !cursor.done;
      if (mounted) {
        setState(() {
          _loadDone = cursor.processed;
          _loadTotal = cursor.done ? _assets.length : cursor.total;
          if (notify) {
            final DateTime now = DateTime.now();
            if (cursor.done ||
                now.difference(_lastDaysRebuild) >
                    const Duration(milliseconds: 250)) {
              _lastDaysRebuild = now;
              _days = _grouped(_assets);
            }
          }
        });
      }
    } catch (_) {
      _hasMore = false;
    } finally {
      _loadingMore = false;
    }
  }

  /// 이름순 정렬을 유지한 채 청크를 합친다(매 페이지 전체 재정렬 회피).
  List<AssetEntity> _mergeSorted(List<AssetEntity> a, List<AssetEntity> b) {
    if (a.isEmpty) return b;
    if (b.isEmpty) return a;
    final List<AssetEntity> out = <AssetEntity>[];
    int i = 0;
    int j = 0;
    while (i < a.length && j < b.length) {
      final int c = naturalCompare(a[i].title ?? a[i].id, b[j].title ?? b[j].id);
      if (c <= 0) {
        out.add(a[i++]);
      } else {
        out.add(b[j++]);
      }
    }
    while (i < a.length) {
      out.add(a[i++]);
    }
    while (j < b.length) {
      out.add(b[j++]);
    }
    return out;
  }

  /// 아직 읽지 않은 사진 수(회색 빈칸 개수).
  int get _pendingCount {
    final int pending = _loadTotal - _assets.length;
    return pending < 0 ? 0 : pending;
  }

  /// 스크롤/터치 후 설정된 초 동안 사진 라벨을 보여준다.
  void _bumpLabels() {
    _labelHideTimer?.cancel();
    if (!_labelsVisible.value) _labelsVisible.value = true;
    final int seconds = SettingsStore.instance.photoLabelSeconds;
    if (seconds <= 0) {
      _labelsVisible.value = false;
      return;
    }
    _labelHideTimer = Timer(Duration(seconds: seconds), () {
      _labelsVisible.value = false;
    });
  }

  Future<void> _refresh() async {
    await _repo.loadPaths();
    await _loadAllAssets();
    if (mounted) setState(() {});
    unawaited(_continueLoad());
  }

  List<AssetEntity> _selectedEntities() =>
      _assets.where((AssetEntity e) => _selected.contains(e.id)).toList();

  void _enterSelect(AssetEntity a) {
    widget.chrome.show();
    setState(() {
      _selecting = true;
      _selected.add(a.id);
    });
  }

  void _toggleSelect(AssetEntity a) {
    setState(() {
      if (_selected.contains(a.id)) {
        _selected.remove(a.id);
        if (_selected.isEmpty) _selecting = false;
      } else {
        _selected.add(a.id);
      }
    });
  }

  void _exitSelect() {
    setState(() {
      _selecting = false;
      _selected.clear();
    });
  }

  Future<void> _actFavorite() async {
    final List<AssetEntity> list = _selectedEntities();
    if (list.isEmpty) return;
    final bool fav = !list.every((AssetEntity e) => e.isFavorite);
    try {
      for (final AssetEntity e in list) {
        await PhotoManager.editor.android.favoriteAsset(entity: e, favorite: fav);
      }
      if (mounted) _toast(context, fav ? '즐겨찾기 추가' : '즐겨찾기 해제');
    } catch (e) {
      if (mounted) _toast(context, '즐겨찾기 실패: $e');
    }
    _exitSelect();
  }

  Future<void> _actShare() async {
    final List<AssetEntity> list = _selectedEntities();
    if (list.isEmpty) return;
    final List<XFile> files = <XFile>[];
    for (final AssetEntity e in list) {
      try {
        final File? f = await e.file;
        if (f != null) files.add(XFile(f.path));
      } catch (_) {}
    }
    if (files.isEmpty) {
      if (mounted) _toast(context, '공유할 파일이 없습니다');
      return;
    }
    await SharePlus.instance.share(ShareParams(files: files));
    _exitSelect();
  }

  Future<void> _actDelete() async {
    final List<String> ids = _selected.toList();
    if (ids.isEmpty) return;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('삭제'),
        content: Text('선택한 ${ids.length}개 항목을 삭제할까요?'),
        actions: <Widget>[
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('취소')),
          FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('삭제')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await PhotoManager.editor.deleteWithIds(ids);
      if (mounted) _toast(context, '삭제되었습니다');
    } catch (e) {
      if (mounted) _toast(context, '삭제 실패: $e');
    }
    _exitSelect();
    await _init();
  }

  /// 스크롤 방향에 따라 접히고 펴지는 앱바. 검색·선택 중에는 항상 펴진다.
  /// 스크러버 조작은 드래그 알림이 아니라 컨트롤러 상태를 바꾸지 않는다.
  /// 갤러리모드 하단 툴바: 보기 방식 · 정렬 · 줌 · 검색.
  ///
  /// 선택/검색 중에는 앱바가 그 일을 맡으므로 툴바를 감춘다.
  Widget _galleryToolbar(BuildContext context) {
    if (_selecting || _searching) return const SizedBox.shrink();
    final SettingsStore s = SettingsStore.instance;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: widget.chrome,
      builder: (BuildContext context, Widget? child) => ClipRect(
        child: AnimatedSlide(
          offset: widget.chrome.visible ? Offset.zero : const Offset(0, 1),
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          child: child,
        ),
      ),
      child: Material(
        color: scheme.surface,
        elevation: 0,
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 52,
            child: Row(
              children: <Widget>[
                    _toolButton(
                      context,
                      icon: s.galleryLayout == GalleryLayout.grid
                          ? Icons.view_module_outlined
                          : Icons.view_agenda_outlined,
                      label: s.galleryLayout == GalleryLayout.grid
                          ? '격자'
                          : '엇갈림',
                      onTap: () => s.setGalleryLayout(
                        s.galleryLayout == GalleryLayout.grid
                            ? GalleryLayout.staggered
                            : GalleryLayout.grid,
                      ),
                    ),
                    _toolButton(
                      context,
                      icon: Icons.sort,
                      label: photoSortLabel(s.photoSort),
                      onTap: () => _showSortSheet(context),
                    ),
                    _toolButton(
                      context,
                      icon: Icons.zoom_out,
                      label: '작게',
                      onTap: () => _stepColumns(1),
                    ),
                    _toolButton(
                      context,
                      icon: Icons.zoom_in,
                      label: '크게',
                      onTap: () => _stepColumns(-1),
                    ),
                    _toolButton(
                      context,
                      icon: s.photoLabelsEnabled
                          ? Icons.label
                          : Icons.label_off_outlined,
                      label: '라벨',
                      onTap: () =>
                          s.setPhotoLabelsEnabled(!s.photoLabelsEnabled),
                    ),
                    _toolButton(
                      context,
                      icon: Icons.search,
                      label: '검색',
                      onTap: () {
                        widget.chrome.show();
                        setState(() => _searching = true);
                      },
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 위/아래 바가 덮는 만큼의 스크롤 여백(바가 숨겨도 값은 그대로).
  EdgeInsets _barPadding(BuildContext context) {
    final MediaQueryData mq = MediaQuery.of(context);
    final double top = ShellInsets.stripOf(context) +
        mq.padding.top +
        kToolbarHeight +
        (_scopeActive ? _kScopeBannerH : 0);
    final double bottom = mq.padding.bottom + 52;
    return EdgeInsets.only(top: top, bottom: bottom);
  }

  Widget _toolButton(
    BuildContext context, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(icon, size: 20, color: scheme.onSurfaceVariant),
            if (label.isNotEmpty)
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10,
                  color: scheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// 열 수를 한 단계 옮긴다(음수 = 사진 크게).
  void _stepColumns(int delta) {
    final List<int> options = SettingsStore.galleryColumnOptions;
    final int index = options.indexOf(SettingsStore.instance.galleryColumns);
    final int current = index < 0 ? 3 : index;
    final int next = (current + delta).clamp(0, options.length - 1);
    if (next == current) return;
    final double fraction = _currentScrollFraction;
    SettingsStore.instance.setGalleryColumns(options[next]);
    _rebaseScrollAfterLayout(fraction);
  }

  Future<void> _showSortSheet(BuildContext context) async {
    final PhotoSort? picked = await showModalBottomSheet<PhotoSort>(
      context: context,
      builder: (BuildContext context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final PhotoSort v in PhotoSort.values)
              ListTile(
                dense: true,
                title: Text(photoSortLabel(v)),
                trailing: SettingsStore.instance.photoSort == v
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.of(context).pop(v),
              ),
          ],
        ),
      ),
    );
    if (picked != null) SettingsStore.instance.setPhotoSort(picked);
  }

  PreferredSizeWidget _chromeBar(BuildContext context) {
    final PreferredSizeWidget bar = _selecting
        ? _selectionAppBar(context)
        : (_searching ? _searchAppBar(context) : _normalAppBar(context));
    final bool pinned = _selecting || _searching;
    final double strip = ShellInsets.stripOf(context);
    return PreferredSize(
      preferredSize: Size.fromHeight(bar.preferredSize.height + strip),
      child: ListenableBuilder(
        listenable: widget.chrome,
        builder: (BuildContext context, _) {
          final bool visible = pinned || widget.chrome.visible;
          return ClipRect(
            child: AnimatedSlide(
              offset: visible ? Offset.zero : const Offset(0, -1),
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOut,
              child: Padding(
                padding: EdgeInsets.only(top: strip),
                child: bar,
              ),
            ),
          );
        },
      ),
    );
  }

  PreferredSizeWidget _normalAppBar(BuildContext context) {
    return AppBar(
      leading: _focusedTitle != null
          ? IconButton(
              icon: const Icon(Icons.arrow_back),
              onPressed: _exitFocusedGroup,
            )
          : (widget.albumIds != null
              ? IconButton(
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => popTab(context),
                )
              : null),
      title: Text(
        _focusedTitle ?? widget.title ?? _scopeTitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      actions: <Widget>[
        if (widget.albumIds == null)
          IconButton(
            icon: const Icon(Icons.folder_open_outlined),
            tooltip: '불러올 폴더 선택',
            onPressed: _showAlbumPicker,
          ),
        IconButton(
          icon: const Icon(Icons.search),
          onPressed: () {
            widget.chrome.show();
            setState(() => _searching = true);
          },
        ),
        IconButton(
          icon: const Icon(Icons.refresh),
          onPressed: _init,
        ),
        IconButton(
          icon: const Icon(Icons.settings_outlined),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
          ),
        ),
      ],
      bottom: _scopeActive
          ? PreferredSize(
              preferredSize: const Size.fromHeight(_kScopeBannerH),
              child: _scopeBanner(context),
            )
          : null,
    );
  }

  PreferredSizeWidget _selectionAppBar(BuildContext context) {
    return AppBar(
      leading: IconButton(icon: const Icon(Icons.close), onPressed: _exitSelect),
      title: Text('${_selected.length}개 선택'),
      actions: <Widget>[
        IconButton(
          tooltip: '즐겨찾기',
          icon: const Icon(Icons.favorite_border),
          onPressed: _actFavorite,
        ),
        IconButton(
          tooltip: '공유',
          icon: const Icon(Icons.share_outlined),
          onPressed: _actShare,
        ),
        IconButton(
          tooltip: '삭제',
          icon: const Icon(Icons.delete_outline),
          onPressed: _actDelete,
        ),
      ],
    );
  }

  PreferredSizeWidget _searchAppBar(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return AppBar(
      leading: IconButton(
        icon: const Icon(Icons.arrow_back),
        onPressed: () => setState(() {
          _searching = false;
          _query = '';
          _searchCtrl.clear();
          _dateRange = null;
        }),
      ),
      title: TextField(
        controller: _searchCtrl,
        autofocus: true,
        style: TextStyle(color: scheme.onSurface),
        decoration: const InputDecoration(
          hintText: '파일명 검색',
          border: InputBorder.none,
        ),
        onChanged: (String v) => setState(() => _query = v),
      ),
      actions: <Widget>[
        IconButton(
          icon: const Icon(Icons.date_range),
          tooltip: '기간 검색',
          onPressed: _pickRange,
        ),
        if (_dateRange != null)
          IconButton(
            icon: const Icon(Icons.close),
            onPressed: () => setState(() => _dateRange = null),
          ),
      ],
    );
  }

  Future<void> _pickRange() async {
    final DateTime now = DateTime.now();
    final DateTimeRange? picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: _dateRange,
    );
    if (picked != null) setState(() => _dateRange = picked);
  }

  Widget _searchView() {
    final PhotoSort sort = SettingsStore.instance.photoSort;
    final int minLabelColumns = SettingsStore.instance.photoLabelMinColumns;
    final bool searchLabels = minLabelColumns == 0 ||
        SettingsStore.instance.galleryColumns < minLabelColumns;
    final String q = _query.trim().toLowerCase();
    final DateTimeRange? range = _dateRange;
    final List<AssetEntity> results = _assets.where((AssetEntity a) {
      final bool mq = q.isEmpty || (a.title ?? '').toLowerCase().contains(q);
      bool md = true;
      if (range != null) {
        final DateTime d = galleryDate(a, sort);
        md = !d.isBefore(
                DateTime(range.start.year, range.start.month, range.start.day)) &&
            !d.isAfter(DateTime(
                range.end.year, range.end.month, range.end.day, 23, 59, 59));
      }
      return mq && md;
    }).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text(
            '${results.length}개 결과'
            '${range != null ? ' · ${range.start.year}.${range.start.month}.${range.start.day}~${range.end.year}.${range.end.month}.${range.end.day}' : ''}',
            style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ),
        Expanded(
          child: results.isEmpty
              ? const Center(child: Text('결과가 없습니다'))
              : GridView.builder(
                  padding: EdgeInsets.zero,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: SettingsStore.instance.galleryColumns,
                    mainAxisSpacing: _kTileGap,
                    crossAxisSpacing: _kTileGap,
                  ),
                  itemCount: results.length,
                  itemBuilder: (BuildContext context, int i) => GestureDetector(
                    onTap: () => _openReading(results, i, title: '검색 결과'),
                    child: AssetThumb(
                      asset: results[i],
                      sort: sort,
                      showLabel: searchLabels,
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final PhotoSort sort = SettingsStore.instance.photoSort;
    final List<AssetEntity> shownAssets = _focusedAssets ?? _assets;
    final List<PhotoDay> shownDays = _focusedDays ?? _days;
    // 폴더를 열어 보는 중에는 바깥 범위의 미로딩 칸을 그리지 않는다.
    final int pending = _focusedAssets == null ? _pendingCount : 0;
    // 설정한 열 수 이상이면 라벨을 숨긴다(0 = 제한 없음).
    final int minLabelColumns = SettingsStore.instance.photoLabelMinColumns;
    final bool showLabels = minLabelColumns == 0 ||
        SettingsStore.instance.galleryColumns < minLabelColumns;
    return Scaffold(
      // 위/아래 바를 화면 위에 겹쳐 그린다 — 바가 숨을 때 본문이 밀리지 않게.
      extendBodyBehindAppBar: true,
      extendBody: true,
      appBar: _chromeBar(context),
      bottomNavigationBar: _galleryToolbar(context),
        body: _loading
            ? _loadingView()
            : _unsupported
                ? const _Message(
                    icon: Icons.devices_other,
                    title: '이 플랫폼에서는 기기 갤러리를 지원하지 않습니다',
                    subtitle: 'Android/iOS 실기기에서 사진 접근이 동작합니다.',
                  )
                : _error != null
                    ? _Message(
                        icon: Icons.error_outline,
                        title: '사진을 불러오지 못했습니다',
                        subtitle: _error!,
                      )
                    : _denied
                        ? _PermissionPrompt(
                            limited: _limited,
                            onRetry: _init,
                            onPickMore: () async {
                              await _repo.presentLimited();
                              await _refresh();
                            },
                          )
                        : _searching
                            ? _searchView()
                            : NotificationListener<ScrollNotification>(
                                onNotification:
                                    (ScrollNotification notification) {
                                  if (notification is ScrollStartNotification ||
                                      notification is ScrollUpdateNotification) {
                                    if (!_labelsVisible.value) {
                                      _labelsVisible.value = true;
                                    }
                                  } else if (notification
                                      is ScrollEndNotification) {
                                    _bumpLabels();
                                  }
                                  return false;
                                },
                                child: NotificationListener<
                                    ScrollMetricsNotification>(
                                  // 스크롤할 것이 없으면 바를 다시 보여준다.
                                  onNotification:
                                      (ScrollMetricsNotification n) {
                                    if (n.metrics.maxScrollExtent <= 0) {
                                      WidgetsBinding.instance
                                          .addPostFrameCallback((Duration _) {
                                        if (mounted) widget.chrome.show();
                                      });
                                    }
                                    return false;
                                  },
                                child: ValueListenableBuilder<bool>(
                                  valueListenable: _labelsVisible,
                                  builder: (BuildContext context,
                                      bool labelsOn, _) {
                                    return TwoFingerPinchHost(
                                      onScale: _onPinchScale,
                                      child: sort == PhotoSort.nameAsc
                                          ? _NameTimeline(
                                              assets: shownAssets,
                                              pending: pending,
                                              showLabels: showLabels && labelsOn,
                                              chrome: widget.chrome,
                                              focusAssetId: _pendingFocusAssetId,
                                              onFocusHandled: _clearFocus,
                                              controller: _scroll,
                                              selecting: _selecting,
                                              selectedIds: _selected,
                                              onToggle: _toggleSelect,
                                              onLongPress: _enterSelect,
                                              onRefresh: _refresh,
                                              onOpen: _onAssetTap,
                                              barPadding: _barPadding(context),
                                            )
                                          : _Timeline(
                                              days: shownDays,
                                              limited: _limited,
                                              pending: pending,
                                              showLabels: showLabels && labelsOn,
                                              chrome: widget.chrome,
                                              focusAssetId: _pendingFocusAssetId,
                                              onFocusHandled: _clearFocus,
                                              controller: _scroll,
                                              loadingMore: _loadingMore,
                                              hasMore: _hasMore,
                                              selecting: _selecting,
                                              selectedIds: _selected,
                                              onToggle: _toggleSelect,
                                              onLongPress: _enterSelect,
                                              onRefresh: _refresh,
                                              onOpen: _onAssetTap,
                                              onPickMore: () async {
                                                await _repo.presentLimited();
                                                await _refresh();
                                              },
                                              loadMore: _loadMore,
                                              barPadding: _barPadding(context),
                                            ),
                                    );
                                  },
                                ),
                                ),
                              ),
      );
  }
}

const double _kDayHeaderH = 44;
const double _kBannerH = 48;
const double _kHPad = 0;
const double _kTileGap = 3;

enum _IndexUnit { year, month, day }

typedef _ScrubberLabelBuilder = String Function(double fraction, int unit);
typedef _ScrubberUnitForSpan = int Function(double span, double center);
typedef _ScrubberSpanForUnit = double Function(int unit, double center);
typedef _ScrubberTicksBuilder = List<_ScrubberMark> Function(
    int unit, double from, double to);

class _ScrubberMark {
  final double fraction;
  final String label;

  const _ScrubberMark(this.fraction, this.label);
}

class _GalleryScrubber extends StatefulWidget {
  final Axis axis;
  final double position;
  final double minSpan;
  final List<String> unitLabels;
  final _ScrubberLabelBuilder labelFor;
  final _ScrubberUnitForSpan unitForSpan;
  final _ScrubberSpanForUnit spanForUnit;
  final _ScrubberTicksBuilder ticksFor;
  final ValueChanged<double> onJump;
  final ValueChanged<int> onStep;

  const _GalleryScrubber({
    required this.axis,
    required this.position,
    required this.minSpan,
    required this.unitLabels,
    required this.labelFor,
    required this.unitForSpan,
    required this.spanForUnit,
    required this.ticksFor,
    required this.onJump,
    required this.onStep,
  });

  @override
  State<_GalleryScrubber> createState() => _GalleryScrubberState();
}

class _GalleryScrubberState extends State<_GalleryScrubber> {
  final GlobalKey _stackKey = GlobalKey();
  bool _dragging = false;
  /// 드래그 이동량 스케일(단위 순환으로 바뀜). 화면에 보이는 창과는 별개다.
  double _dragSpan = 1;
  double _anchorValue = 0;
  double _anchorFraction = 0.5;
  double _dragY = 0;
  double _target = 0;
  int _unitOverride = -1;
  bool _railVisible = false;
  double _screenWidth = 0;
  Timer? _hideRailTimer;

  /// 화면에 보이는(뷰포트) 범위. 파란 범위 표시와 눈금 창에 쓴다.
  double get _viewSpan => widget.minSpan.clamp(0.0, 1.0);

  int _unitAt(double center) => _unitOverride >= 0
      ? _unitOverride
      : widget.unitForSpan(_viewSpan, center);

  @override
  void initState() {
    super.initState();
    // 기본 감도는 1:1(전체 범위)이고, 설정 비율이 여기에 곱해진다.
    _dragSpan = 1;
  }

  @override
  void didUpdateWidget(covariant _GalleryScrubber oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_dragging && oldWidget.position != widget.position) {
      _showRailSoon();
    }
  }

  @override
  void dispose() {
    _hideRailTimer?.cancel();
    super.dispose();
  }

  /// 스크롤/드래그 후 설정된 초 동안만 핸들을 보여준다(0초면 즉시 숨김).
  void _showRailSoon() {
    _hideRailTimer?.cancel();
    final int seconds = SettingsStore.instance.scrubberHandleSeconds;
    if (seconds <= 0) {
      if (_railVisible && mounted) setState(() => _railVisible = false);
      return;
    }
    if (!_railVisible && mounted) setState(() => _railVisible = true);
    _hideRailTimer = Timer(Duration(seconds: seconds), () {
      if (mounted) setState(() => _railVisible = false);
    });
  }

  Offset _toLocal(Offset global) {
    final RenderBox box =
        _stackKey.currentContext!.findRenderObject()! as RenderBox;
    return box.globalToLocal(global);
  }

  double _fractionAt(Offset global, Size size) {
    final Offset local = _toLocal(global);
    final double length = (widget.axis == Axis.vertical ? size.height : size.width) - 12;
    final double coordinate =
        widget.axis == Axis.vertical ? local.dy : local.dx;
    return ((coordinate - 6) / length.clamp(1.0, double.infinity))
        .clamp(0.0, 1.0);
  }

  /// 핸들을 잡았을 때만 호출된다(레일 터치로는 이동하지 않는다).
  void _startPanAt(Offset global, Size size) {
    final Offset local = _toLocal(global);
    final double fraction = _fractionAt(global, size);
    _anchorValue = widget.position;
    _anchorFraction = fraction;
    setState(() {
      _dragging = true;
      _railVisible = true;
      _unitOverride = -1;
      _target = _anchorValue;
      _dragY = widget.axis == Axis.vertical ? local.dy : local.dx;
    });
    _hideRailTimer?.cancel();
  }

  /// 화면 오른쪽 15% = 100%, 왼쪽 15% = 설정된 최소 감도, 그 사이는 선형.
  double _sensitivityAt(double globalX) {
    final double width = _screenWidth <= 0 ? 1 : _screenWidth;
    final double min = SettingsStore.instance.scrubberMinSensitivity / 100.0;
    final double t = (globalX / width).clamp(0.0, 1.0);
    if (t >= 0.85) return 1.0;
    if (t <= 0.15) return min;
    return min + (1.0 - min) * ((t - 0.15) / 0.7);
  }

  void _updatePanAt(Offset global, Size size) {
    if (!_dragging) return;
    final Offset local = _toLocal(global);
    final double fraction = _fractionAt(global, size);
    final double sensitivity = _sensitivityAt(global.dx);
    final double span = _dragSpan.clamp(widget.minSpan.clamp(0.0, 1.0), 1.0);
    final double target =
        (_anchorValue + (fraction - _anchorFraction) * span * sensitivity)
            .clamp(0.0, 1.0);
    setState(() {
      _railVisible = true;
      _dragY = widget.axis == Axis.vertical ? local.dy : local.dx;
      _target = target;
    });
    widget.onJump(target);
  }

  void _endPan() {
    if (!mounted) return;
    setState(() {
      _dragging = false;
      _railVisible = true;
    });
    _showRailSoon();
  }

  void _cycleUnit() {
    final int next = (_unitAt(widget.position) + 1) % widget.unitLabels.length;
    setState(() {
      _unitOverride = next;
      _dragSpan = widget
          .spanForUnit(next, widget.position)
          .clamp(widget.minSpan.clamp(0.0, 1.0), 1.0);
      _railVisible = true;
    });
    _showRailSoon();
  }

  Widget _buildHorizontal(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        const double trackStart = 6;
        _screenWidth = MediaQuery.sizeOf(context).width;
        final double trackLength = (constraints.maxWidth - 12).clamp(1.0, double.infinity);
        final double position =
            (_dragging ? _target : widget.position).clamp(0.0, 1.0);
        final double handleX = _dragging
            ? _dragY
            : trackStart + widget.position.clamp(0.0, 1.0) * trackLength;
        final double center = position;
        final double from = (center - _viewSpan / 2).clamp(0.0, 1.0);
        final double to = (center + _viewSpan / 2).clamp(0.0, 1.0);
        final int unit = _unitAt(center);
        final List<_ScrubberMark> marks = widget.ticksFor(unit, from, to);
        final double handleLength =
            (constraints.maxHeight * 0.72).clamp(120.0, 180.0).toDouble();
        final Size size = constraints.biggest;

        return Stack(
          key: _stackKey,
          clipBehavior: Clip.none,
          children: <Widget>[
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 26,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        Colors.transparent,
                        Theme.of(context)
                            .colorScheme
                            .surface
                            .withValues(alpha: 0.10),
                        Theme.of(context)
                            .colorScheme
                            .surface
                            .withValues(alpha: 0.34),
                      ],
                      stops: const <double>[0.0, 0.55, 1.0],
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: Stack(children: <Widget>[
                  if (_dragging) ...<Widget>[
                    Positioned(
                      left: trackStart,
                      right: trackStart,
                      bottom: 5,
                      height: 4,
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.white24,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Positioned(
                      left: trackStart + from * trackLength,
                      bottom: 5,
                      width: ((to - from).clamp(0.02, 1.0)) * trackLength,
                      height: 4,
                      child: Container(
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.primary,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Positioned(
                      left: trackStart + position * trackLength - 4,
                      bottom: 3,
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Theme.of(context).colorScheme.primary,
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                  ],
                ]),
              ),
            ),
            if (_dragging)
              Positioned.fill(
                child: IgnorePointer(
                  child: Stack(children: <Widget>[
                    for (int i = 0; i < marks.length && i < 72; i++)
                      Positioned(
                        left: trackStart +
                            (0.5 + (marks[i].fraction - center) / _viewSpan) *
                                trackLength,
                        bottom: 8,
                        child: Container(
                          width: 1.5,
                          height: i % 4 == 0 ? 22 : 12,
                          color: Colors.white60,
                        ),
                      ),
                  ]),
                ),
              ),
            Positioned(
              left: trackStart,
              right: trackStart,
              bottom: 8,
              height: 40,
              child: GestureDetector(
                // 레일 터치는 스크롤을 막지 않으면서 핸들만 보여준다.
                behavior: HitTestBehavior.translucent,
                onTapDown: (TapDownDetails _) => _showRailSoon(),
                child: const SizedBox.expand(),
              ),
            ),
            if (_dragging || _railVisible)
              Positioned(
                left: (handleX - 28).clamp(0.0, constraints.maxWidth - 56),
                bottom: 8,
                child: HoldDragHandle(
                  holdDelay: _kScrubberHold,
                  onDoubleTap: _cycleUnit,
                  onStart: (Offset p) => _startPanAt(p, size),
                  onUpdate: (Offset p) => _updatePanAt(p, size),
                  onEnd: _endPan,
                  child: SizedBox(
                    width: 56,
                    height: handleLength,
                    child: Stack(
                      alignment: Alignment.bottomCenter,
                      children: <Widget>[
                        Container(
                          width: 54,
                          height: 34,
                          decoration: BoxDecoration(
                            color: const Color(0xFF06272B),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: Colors.white24),
                            boxShadow: _kScrubberShadow,
                          ),
                          child: Row(
                            children: <Widget>[
                              Expanded(
                                child: GestureDetector(
                                  behavior: HitTestBehavior.translucent,
                                  onTap: () => widget.onStep(-1),
                                  child: const Icon(Icons.keyboard_arrow_left,
                                      size: 17, color: Colors.white70),
                                ),
                              ),
                              Expanded(
                                child: GestureDetector(
                                  behavior: HitTestBehavior.translucent,
                                  onTap: () => widget.onStep(1),
                                  child: const Icon(Icons.keyboard_arrow_right,
                                      size: 17, color: Colors.white70),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (_dragging)
              Positioned(
                left: (_dragY - 60).clamp(4.0, constraints.maxWidth - 124),
                bottom: 26,
                child: IgnorePointer(
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 120),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.62),
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: _kScrubberChipShadow,
                    ),
                    child: Text(
                      widget.labelFor(_target, unit),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            if (_dragging)
              Positioned(
                left: 12,
                bottom: 8,
                child: IgnorePointer(
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: _kScrubberChipShadow,
                      ),
                      child: Text('단위 · ${widget.unitLabels[unit]}',
                          style: const TextStyle(
                              color: Colors.white, fontSize: 11)),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.axis == Axis.horizontal) return _buildHorizontal(context);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        const double trackTop = 6;
        _screenWidth = MediaQuery.sizeOf(context).width;
        final double trackHeight = (constraints.maxHeight - 12).clamp(1.0, double.infinity);
        final double position =
            (_dragging ? _target : widget.position).clamp(0.0, 1.0);
        final double handleY = _dragging
            ? _dragY
            : trackTop + widget.position.clamp(0.0, 1.0) * trackHeight;
        final double center = position;
        final double from = (center - _viewSpan / 2).clamp(0.0, 1.0);
        final double to = (center + _viewSpan / 2).clamp(0.0, 1.0);
        final int unit = _unitAt(center);
        final List<_ScrubberMark> dynamicTicks =
            widget.ticksFor(unit, from, to);
        final double handleWidth =
            (MediaQuery.sizeOf(context).width * 0.34).clamp(140.0, 190.0);

        return Stack(
          key: _stackKey,
          clipBehavior: Clip.none,
          children: <Widget>[
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              width: 26,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: <Color>[
                        Colors.transparent,
                        Theme.of(context)
                            .colorScheme
                            .surface
                            .withValues(alpha: 0.10),
                        Theme.of(context)
                            .colorScheme
                            .surface
                            .withValues(alpha: 0.34),
                      ],
                      stops: const <double>[0.0, 0.55, 1.0],
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: Stack(
                  children: <Widget>[
                    if (_dragging) ...<Widget>[
                      Positioned(
                        right: 5,
                        top: trackTop,
                        height: trackHeight,
                        child: Container(
                          width: 4,
                          decoration: BoxDecoration(
                            color: Colors.white24,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      Positioned(
                        right: 5,
                        top: trackTop + from * trackHeight,
                        height: ((to - from).clamp(0.02, 1.0)) * trackHeight,
                        child: Container(
                          width: 4,
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.primary,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      Positioned(
                        right: 3,
                        top: trackTop + position * trackHeight - 4,
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Theme.of(context).colorScheme.primary,
                              width: 2,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (_dragging)
              Positioned.fill(
                child: IgnorePointer(
                  child: Stack(
                    children: <Widget>[
                      for (int i = 0; i < dynamicTicks.length && i < 72; i++)
                        Positioned(
                          right: 8,
                          top: trackTop +
                              (0.5 +
                                      (dynamicTicks[i].fraction - center) /
                                          _viewSpan) *
                                  trackHeight,
                          child: Container(
                            width: i % 4 == 0 ? 22 : 12,
                            height: 1.5,
                            color: Colors.white60,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            Positioned(
              right: 10,
              top: trackTop,
              bottom: trackTop,
              width: 40,
              child: GestureDetector(
                // 레일 터치는 스크롤을 막지 않으면서 핸들만 보여준다.
                behavior: HitTestBehavior.translucent,
                onTapDown: (TapDownDetails _) => _showRailSoon(),
                child: const SizedBox.expand(),
              ),
            ),
            if (_dragging || _railVisible)
              Positioned(
                right: 8,
                top: (handleY - 28).clamp(0.0, constraints.maxHeight - 56),
                child: HoldDragHandle(
                  holdDelay: _kScrubberHold,
                  onDoubleTap: _cycleUnit,
                  onStart: (Offset p) => _startPanAt(p, constraints.biggest),
                  onUpdate: (Offset p) =>
                      _updatePanAt(p, constraints.biggest),
                  onEnd: _endPan,
                  child: SizedBox(
                    width: handleWidth,
                    height: 56,
                    child: Stack(
                      alignment: Alignment.centerRight,
                      children: <Widget>[
                        Container(
                          width: 34,
                          height: 54,
                          decoration: BoxDecoration(
                            color: const Color(0xFF06272B),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: Colors.white24),
                            boxShadow: _kScrubberShadow,
                          ),
                          child: Column(
                            children: <Widget>[
                              Expanded(
                                child: GestureDetector(
                                  behavior: HitTestBehavior.translucent,
                                  onTap: () => widget.onStep(-1),
                                  child: const Center(
                                    child: Icon(Icons.keyboard_arrow_up,
                                        size: 17, color: Colors.white70),
                                  ),
                                ),
                              ),
                              Expanded(
                                child: GestureDetector(
                                  behavior: HitTestBehavior.translucent,
                                  onTap: () => widget.onStep(1),
                                  child: const Center(
                                    child: Icon(Icons.keyboard_arrow_down,
                                        size: 17, color: Colors.white70),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (_dragging)
              Positioned(
                right: 16,
                top: (_dragY - 46).clamp(0.0, constraints.maxHeight - 30),
                child: IgnorePointer(
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 120),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.62),
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: _kScrubberChipShadow,
                    ),
                    child: Text(
                      widget.labelFor(_target, unit),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            if (_dragging)
              Positioned(
                right: 50,
                bottom: 12,
                child: IgnorePointer(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: _kScrubberChipShadow,
                    ),
                    child: Text(
                      '단위 · ${widget.unitLabels[unit]}',
                      style: const TextStyle(color: Colors.white, fontSize: 11),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Timeline extends StatefulWidget {
  final List<PhotoDay> days;
  final bool limited;
  final bool loadingMore;
  final bool hasMore;
  final int pending;
  final bool showLabels;
  final ScrollChromeController chrome;
  final String? focusAssetId;
  final VoidCallback onFocusHandled;
  final void Function(AssetEntity asset, int index, List<AssetEntity> scope)
      onOpen;
  final ScrollController controller;
  final bool selecting;
  final Set<String> selectedIds;
  final void Function(AssetEntity) onToggle;
  final void Function(AssetEntity) onLongPress;
  final Future<void> Function() onRefresh;
  final Future<void> Function() onPickMore;
  final Future<void> Function() loadMore;

  /// 위/아래 바가 덮는 만큼의 스크롤 여백(바가 숨겨도 값은 그대로).
  final EdgeInsets barPadding;

  const _Timeline({
    required this.days,
    required this.limited,
    required this.loadingMore,
    required this.hasMore,
    required this.pending,
    required this.showLabels,
    required this.chrome,
    required this.focusAssetId,
    required this.onFocusHandled,
    required this.onOpen,
    required this.controller,
    required this.selecting,
    required this.selectedIds,
    required this.onToggle,
    required this.onLongPress,
    required this.onRefresh,
    required this.onPickMore,
    required this.loadMore,
    this.barPadding = EdgeInsets.zero,
  });

  @override
  State<_Timeline> createState() => _TimelineState();
}

class _TimelineState extends State<_Timeline> {
  final ValueNotifier<int> _currentDay = ValueNotifier<int>(0);

  List<double> _dayOffsets = <double>[];
  List<double> _dayExtents = <double>[];
  double _pendingExtent = 0;
  double _tileExtent = 0;
  List<int> _yearFirstDay = <int>[];
  List<int> _yearValue = <int>[];

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onScroll);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onScroll);
    _currentDay.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_dayOffsets.isEmpty || !widget.controller.hasClients) return;
    final int idx = _dayIndexForOffset(widget.controller.offset);
    if (idx < 0 || idx >= widget.days.length) return;
    if (idx != _currentDay.value) _currentDay.value = idx;
  }

  int _dayIndexForOffset(double off) {
    int lo = 0;
    int hi = _dayOffsets.length - 1;
    int idx = 0;
    while (lo <= hi) {
      final int mid = (lo + hi) >> 1;
      if (_dayOffsets[mid] <= off) {
        idx = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return idx;
  }

  int _dayIndexForDate(DateTime target) {
    final DateTime t = DateTime(target.year, target.month, target.day);
    for (int i = 0; i < widget.days.length; i++) {
      final DateTime d = widget.days[i].date;
      if (!DateTime(d.year, d.month, d.day).isAfter(t)) return i;
    }
    return widget.days.length - 1;
  }

  void _layout(double fullWidth) {
    final int n = SettingsStore.instance.galleryColumns;
    final double w = fullWidth;
    final double tile = (w - 2 * _kHPad - _kTileGap * (n - 1)) / n;
    final List<double> offs = <double>[];
    final List<double> extents = <double>[];
    final List<int> yearFirst = <int>[];
    final List<int> yearVals = <int>[];
    double y = widget.limited ? _kBannerH : 0;
    int lastYear = -1;
    for (int i = 0; i < widget.days.length; i++) {
      final DateTime d = widget.days[i].date;
      if (d.year != lastYear) {
        yearFirst.add(i);
        yearVals.add(d.year);
        lastYear = d.year;
      }
      offs.add(y);
      final int rows = (widget.days[i].assets.length / n).ceil();
      final double gridH = rows * tile + (rows - 1) * _kTileGap;
      final double extent = _kDayHeaderH + gridH;
      extents.add(extent);
      y += extent;
    }
    _dayOffsets = offs;
    _dayExtents = extents;
    _tileExtent = tile;
    _yearFirstDay = yearFirst;
    _yearValue = yearVals;
    if (widget.pending > 0) {
      final int rows = (widget.pending / n).ceil();
      _pendingExtent = 6 + rows * tile + (rows - 1) * _kTileGap;
    } else {
      _pendingExtent = 0;
    }
    _maybeFocusOnAsset();
  }

  /// 확대 후 대상 사진이 보이도록 한 번만 스크롤한다.
  void _maybeFocusOnAsset() {
    final String? id = widget.focusAssetId;
    if (id == null || _tileExtent <= 0) return;
    for (int d = 0; d < widget.days.length; d++) {
      final int i = widget.days[d].assets
          .indexWhere((AssetEntity a) => a.id == id);
      if (i < 0) continue;
      final int row = i ~/ SettingsStore.instance.galleryColumns;
      final double target = _dayOffsets[d] +
          _kDayHeaderH +
          row * (_tileExtent + _kTileGap);
      WidgetsBinding.instance.addPostFrameCallback((Duration _) {
        if (!widget.controller.hasClients) return;
        final double max = safeMaxScrollExtent(widget.controller);
        widget.controller.jumpTo(target.clamp(0.0, max));
        widget.onFocusHandled();
      });
      return;
    }
    widget.onFocusHandled();
  }

  Duration get _domainSpan {
    if (widget.days.length < 2) return const Duration(days: 1);
    final Duration d = widget.days.first.date.difference(widget.days.last.date);
    return d.inMilliseconds <= 0 ? const Duration(days: 1) : d;
  }

  double get _maxScrollExtent => widget.controller.hasClients
      ? safeMaxScrollExtent(widget.controller)
      : 0;

  double get _scrollFraction {
    final double max = _maxScrollExtent;
    if (max <= 0) return 0;
    return (widget.controller.offset / max).clamp(0.0, 1.0);
  }

  double _fractionForDayIndex(int index) {
    final double max = _maxScrollExtent;
    if (max <= 0 || _dayOffsets.isEmpty) return 0;
    return (_dayOffsets[index.clamp(0, _dayOffsets.length - 1)] / max)
        .clamp(0.0, 1.0);
  }

  DateTime _dateAtScrollFraction(double fraction) {
    final double max = _maxScrollExtent;
    final int index = max <= 0
        ? 0
        : _dayIndexForOffset(max * fraction.clamp(0.0, 1.0));
    return widget.days[index.clamp(0, widget.days.length - 1)].date;
  }

  void _jumpToScrollFraction(double fraction) {
    if (!widget.controller.hasClients) return;
    final double max = safeMaxScrollExtent(widget.controller);
    widget.controller.jumpTo((max * fraction).clamp(0.0, max));
  }

  _IndexUnit _unitForSpan(Duration span) {
    if (span.inDays >= 365) return _IndexUnit.year;
    if (span.inDays >= 60) return _IndexUnit.month;
    return _IndexUnit.day;
  }

  int _unitForScrollSpan(double span, double center) {
    final int columns = SettingsStore.instance.galleryColumns;
    // 고밀도에서는 그룹이 월/연 단위이므로 스크러버 단위도 그에 맞춘다.
    if (columns >= 24) return 0;
    final double max = _maxScrollExtent;
    if (max <= 0) return _unitForSpan(_domainSpan).index;
    final double start = ((center - span / 2).clamp(0.0, 1.0)) * max;
    final double end = ((center + span / 2).clamp(0.0, 1.0)) * max;
    final DateTime a = widget.days[_dayIndexForOffset(start)].date;
    final DateTime b = widget.days[_dayIndexForOffset(end)].date;
    final int unit = _unitForSpan(Duration(days: a.difference(b).inDays.abs())).index;
    return columns >= 7 ? (unit == 0 ? 0 : 1) : unit;
  }

  /// 열 수에 맞는 스크러버 단위 이름.
  List<String> get _unitLabels =>
      SettingsStore.instance.galleryColumns >= 24
          ? const <String>['연']
          : (SettingsStore.instance.galleryColumns >= 7
              ? const <String>['연', '월']
              : const <String>['연', '월', '일']);

  double _scrollSpanForUnit(int unit, double center) {
    final double max = _maxScrollExtent;
    if (max < 1) return 1;
    final DateTime current = _dateAtScrollFraction(center);
    final int days = switch (_IndexUnit.values[unit]) {
      _IndexUnit.year => 3650,
      _IndexUnit.month => 365,
      _IndexUnit.day => 60,
    };
    final DateTime older = current.subtract(Duration(days: days ~/ 2));
    final DateTime newer = current.add(Duration(days: days ~/ 2));
    final double a = _fractionForDayIndex(_dayIndexForDate(newer));
    final double b = _fractionForDayIndex(_dayIndexForDate(older));
    return (b - a).abs().clamp(1 / max, 1.0);
  }

  List<_ScrubberMark> _scrubberTicks(int unit, double from, double to) {
    final double max = _maxScrollExtent;
    if (max <= 0 || _dayOffsets.isEmpty) return <_ScrubberMark>[];
    final int first = _dayIndexForOffset(from * max);
    final int last = _dayIndexForOffset(to * max).clamp(first, widget.days.length - 1);
    final int stride = ((last - first) / 64).ceil().clamp(1, widget.days.length);
    final List<_ScrubberMark> marks = <_ScrubberMark>[];
    DateTime? previous;
    for (int i = first; i <= last; i += stride) {
      final DateTime date = widget.days[i].date;
      final bool major = switch (_IndexUnit.values[unit]) {
        _IndexUnit.year => previous == null || date.year != previous.year,
        _IndexUnit.month => previous == null ||
            date.year != previous.year ||
            date.month != previous.month,
        _IndexUnit.day => true,
      };
      if (major) {
        final String label = switch (_IndexUnit.values[unit]) {
          _IndexUnit.year => '${date.year}년',
          _IndexUnit.month => previous != null && date.year == previous.year
              ? '${date.month}월'
              : '${date.year}년 ${date.month}월',
          _IndexUnit.day => '${date.month}/${date.day}',
        };
        marks.add(_ScrubberMark(_fractionForDayIndex(i), label));
      }
      previous = date;
    }
    return marks;
  }

  String _unitLabel(DateTime d, _IndexUnit u, int refYear) => switch (u) {
        _IndexUnit.year => '${d.year}년',
        _IndexUnit.month =>
          d.year == refYear ? '${d.month}월' : '${d.year}년 ${d.month}월',
        _IndexUnit.day => d.year == refYear
            ? '${d.month}월 ${d.day}일'
            : '${d.year}년 ${d.month}월 ${d.day}일',
      };

  void _jumpToDate(DateTime target) {
    final DateTime t = DateTime(target.year, target.month, target.day);
    if (widget.hasMore && widget.days.isNotEmpty) {
      final DateTime last = widget.days.last.date;
      if (t.isBefore(DateTime(last.year, last.month, last.day))) {
        widget.loadMore();
      }
    }
    final int idx = _dayIndexForDate(t).clamp(0, _dayOffsets.length - 1);
    if (widget.controller.hasClients) {
      widget.controller.jumpTo(
        _dayOffsets[idx].clamp(0.0, safeMaxScrollExtent(widget.controller)),
      );
    }
    _currentDay.value = idx;
  }

  void _stepMonth(int dir) {
    final DateTime cur = widget.days[_currentDay.value].date;
    _jumpToDate(DateTime(cur.year, cur.month + dir, 1));
  }

  @override
  Widget build(BuildContext context) {
    if (widget.days.isEmpty) {
      return const Center(child: Text('사진이 없습니다'));
    }
    if (SettingsStore.instance.galleryLayout != GalleryLayout.grid ||
        SettingsStore.instance.galleryAxis != GalleryAxis.vertical) {
      final List<_FlowGroup> groups = <_FlowGroup>[
        for (final PhotoDay day in widget.days)
          _FlowGroup(
            label: day.header,
            date: day.date,
            assets: day.assets,
          ),
      ];
      return _GalleryFlow(
        groups: groups,
        pending: widget.pending,
        focusAssetId: widget.focusAssetId,
        onFocusHandled: widget.onFocusHandled,
        onOpen: widget.onOpen,
        chrome: widget.chrome,
        controller: widget.controller,
        layout: SettingsStore.instance.galleryLayout,
        axis: SettingsStore.instance.galleryAxis,
        lanes: SettingsStore.instance.galleryColumns,
        sort: SettingsStore.instance.photoSort,
        selecting: widget.selecting,
        showLabels: widget.showLabels,
        selectedIds: widget.selectedIds,
        onToggle: widget.onToggle,
        onLongPress: widget.onLongPress,
        onRefresh: widget.onRefresh,
      );
    }
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        _layout(constraints.maxWidth);
        return Stack(
          children: <Widget>[
            RefreshIndicator(
              onRefresh: widget.onRefresh,
              child: ListView.builder(
                controller: widget.controller,
                padding: EdgeInsets.only(
                  top: widget.barPadding.top,
                  bottom: 24 + widget.barPadding.bottom,
                ),
                itemCount: widget.days.length +
                    (widget.limited ? 1 : 0) +
                    (widget.pending > 0 ? 1 : 0),
                itemExtentBuilder: (int index, _) {
                  if (widget.limited && index == 0) return _kBannerH;
                  final int dayIndex = index - (widget.limited ? 1 : 0);
                  if (dayIndex >= widget.days.length) return _pendingExtent;
                  return _dayExtents[dayIndex];
                },
                itemBuilder: (BuildContext context, int index) {
                  if (widget.limited && index == 0) {
                    return _limitedBanner(context);
                  }
                  final int dayIndex = index - (widget.limited ? 1 : 0);
                  if (dayIndex >= widget.days.length) {
                    return Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: _PendingSection(
                        count: widget.pending,
                        columns: SettingsStore.instance.galleryColumns,
                      ),
                    );
                  }
                  final PhotoDay day = widget.days[dayIndex];
                  return _DaySection(
                    header: day.header,
                    assets: day.assets,
                    sort: SettingsStore.instance.photoSort,
                    selecting: widget.selecting,
                    selectedIds: widget.selectedIds,
                    showLabels: widget.showLabels,
                    onOpen: widget.onOpen,
                    onToggle: widget.onToggle,
                    onLongPress: widget.onLongPress,
                  );
                },
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: ListenableBuilder(
                  listenable: widget.controller,
                  builder: (BuildContext context, _) {
                    if (!widget.controller.hasClients) {
                      return const SizedBox.shrink();
                    }
                    final double sc = widget.controller.offset;
                    final List<Widget> chips = <Widget>[];
                    for (int i = 0; i < _yearFirstDay.length; i++) {
                      final double y = _dayOffsets[_yearFirstDay[i]] - sc;
                      if (y < 0 || y > constraints.maxHeight - 26) continue;
                      chips.add(Positioned(
                        right: 8,
                        top: y + 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.black54,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text('${_yearValue[i]}년',
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 11)),
                        ),
                      ));
                    }
                    return Stack(children: chips);
                  },
                ),
              ),
            ),
            _scrubberHost(
              axis: Axis.vertical,
              context: context,
              chromeVisible: widget.chrome.visible,
              child: AnimatedBuilder(
                animation: widget.controller,
                builder: (BuildContext context, _) {
                  final int dayIdx = widget.controller.hasClients
                      ? _dayIndexForOffset(widget.controller.offset)
                      : _currentDay.value;
                  final double max = _maxScrollExtent;
                  return _GalleryScrubber(
                    axis: Axis.vertical,
                    position: _scrollFraction,
                    minSpan: max > 0 ? (1 / max).clamp(0.000001, 1.0) : 1.0,
                    unitLabels: _unitLabels,
                    unitForSpan: _unitForScrollSpan,
                    spanForUnit: _scrollSpanForUnit,
                    labelFor: (double fraction, int unit) => _unitLabel(
                      _dateAtScrollFraction(fraction),
                      _IndexUnit.values[unit],
                      widget.days[dayIdx].date.year,
                    ),
                    ticksFor: _scrubberTicks,
                    onJump: _jumpToScrollFraction,
                    onStep: (int direction) => _stepMonth(-direction),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _limitedBanner(BuildContext context) {
    return SizedBox(
      height: _kBannerH,
      child: Material(
        color: Theme.of(context).colorScheme.primaryContainer,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: <Widget>[
              const Icon(Icons.lock_open_outlined, size: 18),
              const SizedBox(width: 8),
              const Expanded(child: Text('일부 사진만 표시 중입니다')),
              TextButton(
                onPressed: widget.onPickMore,
                child: const Text('더 선택'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Choseong {
  static const List<String> table = <String>[
    'ㄱ', 'ㄲ', 'ㄴ', 'ㄷ', 'ㄸ', 'ㄹ', 'ㅁ', 'ㅂ', 'ㅃ', 'ㅅ',
    'ㅆ', 'ㅇ', 'ㅈ', 'ㅉ', 'ㅊ', 'ㅋ', 'ㅌ', 'ㅍ', 'ㅎ',
  ];

  static String of(String s) {
    if (s.isEmpty) return '#';
    final int c = s.codeUnitAt(0);
    if (c >= 0xAC00 && c <= 0xD7A3) {
      return table[(c - 0xAC00) ~/ 588];
    }
    final String ch = String.fromCharCode(c).toUpperCase();
    if (RegExp(r'[A-Z]').hasMatch(ch)) return ch;
    if (RegExp(r'[0-9]').hasMatch(ch)) return '0-9';
    return '#';
  }
}

class _NameTimeline extends StatefulWidget {
  final List<AssetEntity> assets;
  final int pending;
  final bool showLabels;
  final ScrollChromeController chrome;
  final String? focusAssetId;
  final VoidCallback onFocusHandled;
  final void Function(AssetEntity asset, int index, List<AssetEntity> scope)
      onOpen;
  final ScrollController controller;
  final bool selecting;
  final Set<String> selectedIds;
  final void Function(AssetEntity) onToggle;
  final void Function(AssetEntity) onLongPress;
  final Future<void> Function() onRefresh;

  /// 위/아래 바가 덮는 만큼의 스크롤 여백.
  final EdgeInsets barPadding;

  const _NameTimeline({
    required this.assets,
    required this.pending,
    required this.showLabels,
    required this.chrome,
    required this.focusAssetId,
    required this.onFocusHandled,
    required this.onOpen,
    required this.controller,
    required this.selecting,
    required this.selectedIds,
    required this.onToggle,
    required this.onLongPress,
    required this.onRefresh,
    this.barPadding = EdgeInsets.zero,
  });

  @override
  State<_NameTimeline> createState() => _NameTimelineState();
}

class _NameTimelineState extends State<_NameTimeline> {
  int _columns = 4;
  double _rowExtent = 0;

  int get _count => widget.assets.length;

  String _nameOf(int i) =>
      widget.assets[i].title ?? widget.assets[i].id;

  int _indexForOffset(double off) {
    if (_rowExtent <= 0) return 0;
    final int row = (off / _rowExtent).floor();
    return (row * _columns).clamp(0, _count - 1);
  }

  void _layout(double width) {
    _columns = SettingsStore.instance.galleryColumns;
    final double w = width;
    final double tile = (w - 2 * _kHPad - _kTileGap * (_columns - 1)) / _columns;
    _rowExtent = tile + _kTileGap;
    _maybeFocusOnAsset();
  }

  /// 확대 후 대상 사진이 보이도록 한 번만 스크롤한다.
  void _maybeFocusOnAsset() {
    final String? id = widget.focusAssetId;
    if (id == null || _rowExtent <= 0) return;
    final int index = widget.assets.indexWhere((AssetEntity a) => a.id == id);
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      if (index >= 0 && widget.controller.hasClients) {
        final double max = safeMaxScrollExtent(widget.controller);
        final double target = (index ~/ _columns) * _rowExtent;
        widget.controller.jumpTo(target.clamp(0.0, max));
      }
      widget.onFocusHandled();
    });
  }

  int _unitForSpan(double span) {
    if (span > 0.5) return 0;
    if (span > 0.15) return 1;
    return 2;
  }

  double get _maxScrollExtent => widget.controller.hasClients
      ? safeMaxScrollExtent(widget.controller)
      : 0;

  double get _scrollFraction {
    final double max = _maxScrollExtent;
    if (max <= 0) return 0;
    return (widget.controller.offset / max).clamp(0.0, 1.0);
  }

  double _scrollOffsetForIndex(int index) {
    if (_rowExtent <= 0 || _count == 0) return 0;
    final int row = index.clamp(0, _count - 1) ~/ _columns;
    return (row * _rowExtent).clamp(0.0, _maxScrollExtent);
  }

  void _jumpToFraction(double fraction) {
    if (!widget.controller.hasClients) return;
    final double max = safeMaxScrollExtent(widget.controller);
    widget.controller.jumpTo((max * fraction).clamp(0.0, max));
  }

  int _unitForScrollSpan(double span, double center) {
    final double max = _maxScrollExtent;
    if (max <= 0 || _count <= 1) return 0;
    final double from = ((center - span / 2).clamp(0.0, 1.0)) * max;
    final double to = ((center + span / 2).clamp(0.0, 1.0)) * max;
    final int first = _indexForOffset(from);
    final int last = _indexForOffset(to);
    final double ratio = ((last - first).abs() + _columns) / _count;
    return _unitForSpan(ratio);
  }

  double _scrollSpanForUnit(int unit, double center) {
    final double max = _maxScrollExtent;
    if (max < 1 || _count <= 1) return 1;
    final int centerIndex = _indexForOffset(center * max);
    final int range = switch (unit) {
      0 => _count,
      1 => (_count / 4).round().clamp(_columns, _count),
      _ => (_count / 20).round().clamp(_columns, _count),
    };
    final int first = (centerIndex - range ~/ 2).clamp(0, _count - 1);
    final int last = (centerIndex + range ~/ 2).clamp(0, _count - 1);
    final double a = _scrollOffsetForIndex(first) / max;
    final double b = _scrollOffsetForIndex(last) / max;
    return (b - a).abs().clamp(1 / max, 1.0);
  }

  String _labelFor(int i, int unit) {
    if (i < 0 || i >= _count) return '';
    final String name = _nameOf(i);
    if (name.isEmpty) return '#';
    switch (unit) {
      case 0:
        return _Choseong.of(name);
      case 1:
        return name.substring(0, 1);
      default:
        return name;
    }
  }


  List<_ScrubberMark> _scrubberTicks(int unit, double from, double to) {
    final double max = _maxScrollExtent;
    if (_count < 2 || max <= 0) return <_ScrubberMark>[];
    final int first = _indexForOffset(from * max);
    final int last = _indexForOffset(to * max).clamp(first, _count - 1);
    final int stride = ((last - first) / 64).ceil().clamp(1, _count);
    final List<_ScrubberMark> marks = <_ScrubberMark>[];
    String previous = _labelFor(first, unit);
    for (int i = first; i <= last; i += stride) {
      final String label = _labelFor(i, unit);
      if (i == first || unit == 2 || label != previous) {
        marks.add(_ScrubberMark(_scrollOffsetForIndex(i) / max, label));
      }
      previous = label;
    }
    return marks;
  }

  void _jumpToIndex(int i) {
    if (!widget.controller.hasClients || _rowExtent <= 0) return;
    final int idx = i.clamp(0, _count - 1);
    final int row = idx ~/ _columns;
    final double off = row * _rowExtent;
    widget.controller.jumpTo(
      off.clamp(0.0, safeMaxScrollExtent(widget.controller)),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.assets.isEmpty) {
      return const Center(child: Text('사진이 없습니다'));
    }
    if (SettingsStore.instance.galleryLayout != GalleryLayout.grid ||
        SettingsStore.instance.galleryAxis != GalleryAxis.vertical) {
      return _GalleryFlow(
        groups: <_FlowGroup>[_FlowGroup(assets: widget.assets)],
        pending: widget.pending,
        focusAssetId: widget.focusAssetId,
        onFocusHandled: widget.onFocusHandled,
        onOpen: widget.onOpen,
        chrome: widget.chrome,
        controller: widget.controller,
        layout: SettingsStore.instance.galleryLayout,
        axis: SettingsStore.instance.galleryAxis,
        lanes: SettingsStore.instance.galleryColumns,
        sort: SettingsStore.instance.photoSort,
        selecting: widget.selecting,
        showLabels: widget.showLabels,
        selectedIds: widget.selectedIds,
        onToggle: widget.onToggle,
        onLongPress: widget.onLongPress,
        onRefresh: widget.onRefresh,
      );
    }
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        _layout(constraints.maxWidth);
        return Stack(
          children: <Widget>[
            RefreshIndicator(
              onRefresh: widget.onRefresh,
              child: GridView.builder(
                controller: widget.controller,
                padding: EdgeInsets.fromLTRB(_kHPad,
                    6 + widget.barPadding.top, _kHPad,
                    24 + widget.barPadding.bottom),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: _columns,
                  mainAxisSpacing: _kTileGap,
                  crossAxisSpacing: _kTileGap,
                ),
                itemCount: _count + widget.pending,
                itemBuilder: (BuildContext context, int i) {
                  if (i >= _count) return const _PendingTile();
                  final AssetEntity a = widget.assets[i];
                  return GestureDetector(
                    onTap: () {
                      if (widget.selecting) {
                        widget.onToggle(a);
                      } else {
                        widget.onOpen(a, i, widget.assets);
                      }
                    },
                    onLongPress: () => widget.onLongPress(a),
                    child: AssetThumb(
                      asset: a,
                      sort: SettingsStore.instance.photoSort,
                      selecting: widget.selecting,
                      selected: widget.selectedIds.contains(a.id),
                      showLabel: widget.showLabels,
                    ),
                  );
                },
              ),
            ),
            _scrubberHost(
              axis: Axis.vertical,
              context: context,
              chromeVisible: widget.chrome.visible,
              child: AnimatedBuilder(
                animation: widget.controller,
                builder: (BuildContext context, _) {
                  final double max = _maxScrollExtent;
                  final int index = widget.controller.hasClients
                      ? _indexForOffset(widget.controller.offset)
                      : 0;
                  return _GalleryScrubber(
                    axis: Axis.vertical,
                    position: _scrollFraction,
                    minSpan: max > 0 ? (1 / max).clamp(0.000001, 1.0) : 1.0,
                    unitLabels: const <String>['초성', '첫글자', '이름'],
                    unitForSpan: _unitForScrollSpan,
                    spanForUnit: _scrollSpanForUnit,
                    labelFor: (double fraction, int unit) => _labelFor(
                      _indexForOffset(fraction * max),
                      unit,
                    ),
                    ticksFor: _scrubberTicks,
                    onJump: _jumpToFraction,
                    onStep: (int direction) => _jumpToIndex(
                      (index + direction * _columns).clamp(0, _count - 1),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _FlowGroup {
  final String? label;
  final DateTime? date;
  final List<AssetEntity> assets;

  const _FlowGroup({this.label, this.date, required this.assets});
}

class _FlowTile {
  final AssetEntity asset;
  final int index;
  final Rect rect;
  final double mainStart;
  final double mainEnd;

  const _FlowTile(this.asset, this.index, this.rect, this.mainStart, this.mainEnd);
}

class _FlowHeader {
  final double offset;
  final double extent;
  final String label;
  final DateTime? date;

  const _FlowHeader(this.offset, this.extent, this.label, this.date);
}

class _FlowGeometry {
  final double contentExtent;
  final double viewportExtent;
  final double maxTileExtent;
  final List<_FlowTile> tiles;
  final List<_FlowHeader> headers;
  final List<Rect> pending;

  const _FlowGeometry({
    required this.contentExtent,
    required this.viewportExtent,
    required this.maxTileExtent,
    required this.tiles,
    required this.headers,
    required this.pending,
  });

  double get maxScrollExtent =>
      (contentExtent - viewportExtent).clamp(0.0, double.infinity);

}

class _GalleryFlow extends StatelessWidget {
  final List<_FlowGroup> groups;
  final int pending;
  final String? focusAssetId;
  final VoidCallback onFocusHandled;
  final void Function(AssetEntity asset, int index, List<AssetEntity> scope)
      onOpen;
  final ScrollChromeController chrome;
  final ScrollController controller;
  final GalleryLayout layout;
  final GalleryAxis axis;
  final int lanes;
  final PhotoSort sort;
  final bool selecting;
  final bool showLabels;
  final Set<String> selectedIds;
  final void Function(AssetEntity) onToggle;
  final void Function(AssetEntity) onLongPress;
  final Future<void> Function() onRefresh;

  const _GalleryFlow({
    required this.groups,
    required this.pending,
    required this.focusAssetId,
    required this.onFocusHandled,
    required this.onOpen,
    required this.controller,
    required this.layout,
    required this.axis,
    required this.lanes,
    required this.sort,
    required this.selecting,
    required this.showLabels,
    required this.chrome,
    required this.selectedIds,
    required this.onToggle,
    required this.onLongPress,
    required this.onRefresh,
  });

  /// 확대 후 대상 사진이 화면에 오도록 한 번만 스크롤한다.
  void _focusOnAsset(_FlowGeometry geometry, double viewportMain) {
    final String? id = focusAssetId;
    if (id == null) return;
    double? target;
    for (final _FlowTile tile in geometry.tiles) {
      if (tile.asset.id == id) {
        target = tile.mainStart - viewportMain * 0.4;
        break;
      }
    }
    final double? offset = target;
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      if (offset != null && controller.hasClients) {
        final double max = safeMaxScrollExtent(controller);
        controller.jumpTo(offset.clamp(0.0, max));
      }
      onFocusHandled();
    });
  }

  double _aspect(AssetEntity asset) {
    final int w = asset.width;
    final int h = asset.height;
    if (w <= 0 || h <= 0) return 1;
    return (w / h).clamp(0.35, 2.8);
  }

  _FlowGeometry _layoutFlow(BoxConstraints constraints) {
    final Axis scrollAxis = axis == GalleryAxis.vertical ? Axis.vertical : Axis.horizontal;
    const double gap = _kTileGap;
    const double crossPad = _kHPad;
    const double headerExtent = 42;
    final double viewportMain =
        scrollAxis == Axis.vertical ? constraints.maxHeight : constraints.maxWidth;
    final double crossSize =
        scrollAxis == Axis.vertical ? constraints.maxWidth : constraints.maxHeight;
    final double crossPadding =
        scrollAxis == Axis.vertical ? crossPad * 2 : crossPad * 2;
    final double horizontalHeader =
        scrollAxis == Axis.horizontal && groups.any((_FlowGroup g) => g.label != null)
            ? headerExtent
            : 0;
    final int laneCount = lanes.clamp(1, 24);
    final double laneExtent = ((crossSize - crossPadding - horizontalHeader -
                gap * (laneCount - 1)) /
            laneCount)
        .clamp(1.0, double.infinity);
    final List<_FlowTile> tiles = <_FlowTile>[];
    final List<_FlowHeader> headers = <_FlowHeader>[];
    double cursor = 0;
    int globalIndex = 0;
    double maxTileExtent = laneExtent;

    for (final _FlowGroup group in groups) {
      if (group.assets.isEmpty) continue;
      if (scrollAxis == Axis.vertical) {
        if (group.label != null) {
          headers.add(_FlowHeader(cursor, 44, group.label!, group.date));
          cursor += 44;
        }
        final double bodyStart = cursor;
        if (layout == GalleryLayout.grid) {
          final int rows = (group.assets.length / laneCount).ceil();
          for (int i = 0; i < group.assets.length; i++) {
            final int row = i ~/ laneCount;
            final int lane = i % laneCount;
            final double main = bodyStart + row * (laneExtent + gap);
            final double cross = crossPad + lane * (laneExtent + gap);
            tiles.add(_FlowTile(
              group.assets[i],
              globalIndex + i,
              Rect.fromLTWH(cross, main, laneExtent, laneExtent),
              main,
              main + laneExtent,
            ));
          }
          cursor += rows == 0 ? 0 : rows * laneExtent + (rows - 1) * gap;
        } else {
          final List<double> ends = List<double>.filled(laneCount, bodyStart);
          for (int i = 0; i < group.assets.length; i++) {
            int lane = 0;
            for (int j = 1; j < laneCount; j++) {
              if (ends[j] < ends[lane]) lane = j;
            }
            final double extent = laneExtent / _aspect(group.assets[i]);
            final double main = ends[lane];
            final double cross = crossPad + lane * (laneExtent + gap);
            tiles.add(_FlowTile(
              group.assets[i],
              globalIndex + i,
              Rect.fromLTWH(cross, main, laneExtent, extent),
              main,
              main + extent,
            ));
            ends[lane] = main + extent + gap;
            maxTileExtent = maxTileExtent > extent ? maxTileExtent : extent;
          }
          final double end = ends.reduce((double a, double b) => a > b ? a : b);
          cursor = group.assets.isEmpty ? bodyStart : end - gap;
        }
        if (group.label != null) cursor += 8;
      } else {
        final double groupStart = cursor;
        if (group.label != null) {
          headers.add(_FlowHeader(groupStart, 120, group.label!, group.date));
        }
        final double laneTop = crossPad + horizontalHeader;
        if (layout == GalleryLayout.grid) {
          final int columns = (group.assets.length / laneCount).ceil();
          for (int i = 0; i < group.assets.length; i++) {
            final int column = i ~/ laneCount;
            final int lane = i % laneCount;
            final double main = groupStart + column * (laneExtent + gap);
            final double cross = laneTop + lane * (laneExtent + gap);
            tiles.add(_FlowTile(
              group.assets[i],
              globalIndex + i,
              Rect.fromLTWH(main, cross, laneExtent, laneExtent),
              main,
              main + laneExtent,
            ));
          }
          cursor += columns == 0 ? 0 : columns * laneExtent + (columns - 1) * gap;
        } else {
          final List<double> ends = List<double>.filled(laneCount, groupStart);
          for (int i = 0; i < group.assets.length; i++) {
            int lane = 0;
            for (int j = 1; j < laneCount; j++) {
              if (ends[j] < ends[lane]) lane = j;
            }
            final double extent = laneExtent * _aspect(group.assets[i]);
            final double main = ends[lane];
            final double cross = laneTop + lane * (laneExtent + gap);
            tiles.add(_FlowTile(
              group.assets[i],
              globalIndex + i,
              Rect.fromLTWH(main, cross, extent, laneExtent),
              main,
              main + extent,
            ));
            ends[lane] = main + extent + gap;
            maxTileExtent = maxTileExtent > extent ? maxTileExtent : extent;
          }
          final double end = ends.reduce((double a, double b) => a > b ? a : b);
          cursor = group.assets.isEmpty ? groupStart : end - gap;
        }
        if (group.label != null) cursor += 12;
      }
      globalIndex += group.assets.length;
    }

    tiles.sort((_FlowTile a, _FlowTile b) => a.mainStart.compareTo(b.mainStart));
    final List<Rect> pendingRects = <Rect>[];
    if (pending > 0) {
      final int perLine = laneCount;
      final double crossStart =
          scrollAxis == Axis.vertical ? crossPad : crossPad + horizontalHeader;
      for (int i = 0; i < pending; i++) {
        final int line = i ~/ perLine;
        final int lane = i % perLine;
        final double main = cursor + line * (laneExtent + gap);
        final double cross = crossStart + lane * (laneExtent + gap);
        pendingRects.add(scrollAxis == Axis.vertical
            ? Rect.fromLTWH(cross, main, laneExtent, laneExtent)
            : Rect.fromLTWH(main, cross, laneExtent, laneExtent));
      }
      final int lines = (pending / perLine).ceil();
      cursor += lines * laneExtent + (lines - 1) * gap;
    }
    final double contentExtent = cursor.clamp(viewportMain, double.infinity);
    return _FlowGeometry(
      contentExtent: contentExtent,
      viewportExtent: viewportMain,
      maxTileExtent: maxTileExtent,
      tiles: tiles,
      headers: headers,
      pending: pendingRects,
    );
  }

  List<_ScrubberMark> _marksFor(
    _FlowGeometry geometry,
    int unit,
    double from,
    double to,
    double maxScroll,
  ) {
    if (maxScroll <= 0) return <_ScrubberMark>[];
    final double lower = from * maxScroll;
    final double upper = to * maxScroll;
    final List<_ScrubberMark> result = <_ScrubberMark>[];
    if (sort != PhotoSort.nameAsc) {
      DateTime? previous;
      int visibleDayIndex = 0;
      for (final _FlowHeader header in geometry.headers) {
        final DateTime? date = header.date;
        if (date == null || header.offset < lower || header.offset > upper) {
          continue;
        }
        final bool changed = switch (unit) {
          0 => previous == null || date.year != previous.year,
          1 => previous == null ||
              date.year != previous.year ||
              date.month != previous.month,
          _ => visibleDayIndex % 2 == 0,
        };
        if (changed) {
          final String label = switch (unit) {
            0 => '${date.year}년',
            1 => previous != null && date.year == previous.year
                ? '${date.month}월'
                : '${date.year}년 ${date.month}월',
            _ => '${date.month}/${date.day}',
          };
          result.add(_ScrubberMark(
              (header.offset / maxScroll).clamp(0.0, 1.0), label));
        }
        previous = date;
        visibleDayIndex++;
      }
      return result;
    }

    int lo = 0;
    int hi = geometry.tiles.length;
    while (lo < hi) {
      final int mid = (lo + hi) >> 1;
      if (geometry.tiles[mid].mainStart < lower) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    final int first = lo;
    while (lo < geometry.tiles.length && geometry.tiles[lo].mainStart <= upper) {
      lo++;
    }
    final int last = lo;
    final int stride = ((last - first) / 64).ceil().clamp(1, 9999);
    String previous = '';
    for (int i = first; i < last; i += stride) {
      final _FlowTile tile = geometry.tiles[i];
      final String title = tile.asset.title ?? tile.asset.id;
      final String label = unit == 0
          ? _Choseong.of(title)
          : unit == 1
              ? (title.isEmpty ? '#' : title.substring(0, 1))
              : title;
      if (unit == 2 || label != previous || result.isEmpty) {
        result.add(_ScrubberMark(
            (tile.mainStart / maxScroll).clamp(0.0, 1.0), label));
      }
      previous = label;
    }
    return result;
  }

  String _labelAtOffset(_FlowGeometry geometry, double offset, int unit) {
    if (sort == PhotoSort.nameAsc) {
      int lo = 0;
      int hi = geometry.tiles.length;
      while (lo < hi) {
        final int mid = (lo + hi) >> 1;
        if (geometry.tiles[mid].mainStart <= offset) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }
      if (geometry.tiles.isEmpty) return '';
      final _FlowTile tile = geometry.tiles[(lo - 1).clamp(0, geometry.tiles.length - 1)];
      final String title = tile.asset.title ?? tile.asset.id;
      return unit == 0
          ? _Choseong.of(title)
          : unit == 1
              ? (title.isEmpty ? '#' : title.substring(0, 1))
              : title;
    }
    _FlowHeader? current;
    for (final _FlowHeader header in geometry.headers) {
      if (header.date != null && header.offset <= offset) current = header;
      if (header.offset > offset) break;
    }
    final DateTime? date = current?.date;
    if (date == null) return '';
    return switch (unit) {
      0 => '${date.year}년',
      1 => '${date.month}월',
      _ => '${date.month}월 ${date.day}일',
    };
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final Axis scrollAxis =
            axis == GalleryAxis.vertical ? Axis.vertical : Axis.horizontal;
        final _FlowGeometry geometry = _layoutFlow(constraints);
        final double totalMain = geometry.contentExtent;
        final double viewportMain = geometry.viewportExtent;
        final double maxScroll = geometry.maxScrollExtent;
        final double minSpan = maxScroll >= 1 ? 1 / maxScroll : 1.0;
        final List<AssetEntity> allAssets =
            groups.expand((_FlowGroup g) => g.assets).toList();
        _focusOnAsset(geometry, viewportMain);
        DateTime? dateAtOffset(double offset) {
          _FlowHeader? result;
          for (final _FlowHeader header in geometry.headers) {
            if (header.date != null && header.offset <= offset) result = header;
            if (header.offset > offset) break;
          }
          return result?.date;
        }

        double offsetForDate(DateTime date) {
          _FlowHeader? closest;
          int best = 1 << 30;
          for (final _FlowHeader header in geometry.headers) {
            final DateTime? candidate = header.date;
            if (candidate == null) continue;
            final int distance = candidate.difference(date).inDays.abs();
            if (distance < best) {
              closest = header;
              best = distance;
            }
          }
          return closest?.offset ?? 0;
        }

        int tileIndexAtOffset(double offset) {
          int lo = 0;
          int hi = geometry.tiles.length;
          while (lo < hi) {
            final int mid = (lo + hi) >> 1;
            if (geometry.tiles[mid].mainStart <= offset) {
              lo = mid + 1;
            } else {
              hi = mid;
            }
          }
          return (lo - 1).clamp(0, geometry.tiles.length - 1);
        }

        int unitForSpan(double span, double center) {
          final double start = (center - span / 2).clamp(0.0, 1.0) * maxScroll;
          final double end = (center + span / 2).clamp(0.0, 1.0) * maxScroll;
          if (sort == PhotoSort.nameAsc) {
            if (geometry.tiles.isEmpty) return 0;
            final double ratio =
                (tileIndexAtOffset(end) - tileIndexAtOffset(start)).abs() /
                    geometry.tiles.length;
            return ratio > 0.5 ? 0 : (ratio > 0.15 ? 1 : 2);
          }
          final DateTime? a = dateAtOffset(start);
          final DateTime? b = dateAtOffset(end);
          final int days = a == null || b == null
              ? 3650
              : a.difference(b).inDays.abs();
          final int columns = SettingsStore.instance.galleryColumns;
          // 고밀도에서는 그룹이 월/연 단위라 스크러버 단위도 맞춘다.
          if (columns >= 24) return 0;
          if (columns >= 7) return days >= 365 ? 0 : 1;
          return days >= 365 ? 0 : (days >= 60 ? 1 : 2);
        }

        double spanForUnit(int unit, double center) {
          if (maxScroll < 1) return 1;
          if (sort == PhotoSort.nameAsc) {
            if (geometry.tiles.isEmpty) return 1;
            final int index = tileIndexAtOffset(center * maxScroll);
            final int count = geometry.tiles.length;
            final int range = unit == 0
                ? count
                : (unit == 1 ? (count / 4).round() : (count / 20).round())
                    .clamp(1, count);
            final int first = (index - range ~/ 2).clamp(0, count - 1);
            final int last = (index + range ~/ 2).clamp(0, count - 1);
            return ((geometry.tiles[last].mainStart -
                            geometry.tiles[first].mainStart)
                        .abs() /
                    maxScroll)
                .clamp(minSpan, 1.0);
          }
          final DateTime? date = dateAtOffset(center * maxScroll);
          if (date == null) return 1;
          final int days = unit == 0 ? 3650 : (unit == 1 ? 365 : 60);
          final double first = offsetForDate(date.subtract(Duration(days: days ~/ 2)));
          final double last = offsetForDate(date.add(Duration(days: days ~/ 2)));
          return ((last - first).abs() / maxScroll).clamp(minSpan, 1.0);
        }

        final Widget scrubber = AnimatedBuilder(
          animation: controller,
          builder: (BuildContext context, _) {
            final double position = controller.hasClients && maxScroll > 0
                ? (controller.offset / maxScroll).clamp(0.0, 1.0)
                : 0.0;
            return _GalleryScrubber(
              axis: scrollAxis,
              position: position,
              minSpan: minSpan,
              unitLabels: sort == PhotoSort.nameAsc
                  ? const <String>['초성', '첫글자', '이름']
                  : SettingsStore.instance.galleryColumns >= 24
                      ? const <String>['연']
                      : (SettingsStore.instance.galleryColumns >= 7
                          ? const <String>['연', '월']
                          : const <String>['연', '월', '일']),
              unitForSpan: unitForSpan,
              spanForUnit: spanForUnit,
              labelFor: (double fraction, int unit) =>
                  _labelAtOffset(geometry, fraction * maxScroll, unit),
              ticksFor: (int unit, double from, double to) =>
                  _marksFor(geometry, unit, from, to, maxScroll),
              onJump: (double fraction) {
                if (!controller.hasClients) return;
                controller.jumpTo((maxScroll * fraction).clamp(0.0, maxScroll));
              },
              onStep: (int direction) {
                if (!controller.hasClients) return;
                final double step = viewportMain * 0.8;
                controller.jumpTo(
                  (controller.offset + direction * step).clamp(0.0, maxScroll),
                );
              },
            );
          },
        );
        final double canvasWidth = scrollAxis == Axis.horizontal
            ? totalMain
            : constraints.maxWidth;
        final double canvasHeight = scrollAxis == Axis.vertical
            ? totalMain
            : constraints.maxHeight;

        final Widget scrollView = SingleChildScrollView(
          controller: controller,
          scrollDirection: scrollAxis,
          child: SizedBox(
            width: canvasWidth,
            height: canvasHeight,
            child: AnimatedBuilder(
              animation: controller,
              builder: (BuildContext context, _) {
                final double offset = controller.hasClients ? controller.offset : 0;
                final double start =
                    (offset - geometry.maxTileExtent).clamp(0.0, double.infinity);
                final double end = offset + viewportMain;
                int lo = 0;
                int hi = geometry.tiles.length;
                while (lo < hi) {
                  final int mid = (lo + hi) >> 1;
                  if (geometry.tiles[mid].mainStart < start) {
                    lo = mid + 1;
                  } else {
                    hi = mid;
                  }
                }
                final List<Widget> visible = <Widget>[];
                for (int i = lo; i < geometry.tiles.length; i++) {
                  final _FlowTile tile = geometry.tiles[i];
                  if (tile.mainStart > end) break;
                  if (tile.mainEnd < offset) continue;
                  visible.add(Positioned.fromRect(
                    rect: tile.rect,
                    child: GestureDetector(
                      onTap: () {
                        if (selecting) {
                          onToggle(tile.asset);
                        } else {
                          onOpen(tile.asset, tile.index, allAssets);
                        }
                      },
                      onLongPress: () => onLongPress(tile.asset),
                      child: AssetThumb(
                        asset: tile.asset,
                        sort: sort,
                        selecting: selecting,
                        selected: selectedIds.contains(tile.asset.id),
                        showLabel: showLabels,
                      ),
                    ),
                  ));
                }
                for (final Rect r in geometry.pending) {
                  if (r.top > end && scrollAxis == Axis.vertical) break;
                  if (scrollAxis == Axis.vertical) {
                    if (r.top > end || r.bottom < offset) continue;
                  } else {
                    if (r.left > end || r.right < offset) continue;
                  }
                  visible.add(Positioned.fromRect(
                    rect: r,
                    child: const _PendingTile(),
                  ));
                }
                for (final _FlowHeader header in geometry.headers) {
                  if (header.offset < offset - 60 || header.offset > end) continue;
                  if (scrollAxis == Axis.vertical) {
                    visible.add(Positioned(
                      left: 16,
                      right: 16,
                      top: header.offset,
                      height: 40,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(header.label,
                            style: const TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w700)),
                      ),
                    ));
                  } else {
                    visible.add(Positioned(
                      left: header.offset,
                      top: 4,
                      width: header.extent,
                      height: 34,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(header.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 14, fontWeight: FontWeight.w700)),
                      ),
                    ));
                  }
                }
                return Stack(clipBehavior: Clip.none, children: visible);
              },
            ),
          ),
        );
        final Widget refreshable = scrollAxis == Axis.vertical
            ? RefreshIndicator(onRefresh: onRefresh, child: scrollView)
            : scrollView;

        return Stack(
          children: <Widget>[
            refreshable,
            _scrubberHost(
                axis: scrollAxis,
                context: context,
                chromeVisible: chrome.visible,
                child: scrubber),
          ],
        );
      },
    );
  }

}

class _DaySection extends StatelessWidget {
  final String header;
  final List<AssetEntity> assets;
  final PhotoSort sort;
  final bool selecting;
  final Set<String> selectedIds;
  final bool showLabels;
  final void Function(AssetEntity asset, int index, List<AssetEntity> scope)
      onOpen;
  final void Function(AssetEntity) onToggle;
  final void Function(AssetEntity) onLongPress;

  const _DaySection({
    required this.header,
    required this.assets,
    required this.sort,
    required this.selecting,
    required this.selectedIds,
    required this.showLabels,
    required this.onOpen,
    required this.onToggle,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          height: _kDayHeaderH,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: <Widget>[
                Text(
                  header,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                Text(
                  '${assets.length}개',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        GridView.count(
          crossAxisCount: SettingsStore.instance.galleryColumns,
          padding: const EdgeInsets.symmetric(horizontal: _kHPad),
          mainAxisSpacing: _kTileGap,
          crossAxisSpacing: _kTileGap,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: <Widget>[
            for (int i = 0; i < assets.length; i++)
              GestureDetector(
                onTap: () {
                  if (selecting) {
                    onToggle(assets[i]);
                  } else {
                    onOpen(assets[i], i, assets);
                  }
                },
                onLongPress: () => onLongPress(assets[i]),
                child: AssetThumb(
                  asset: assets[i],
                  sort: sort,
                  selecting: selecting,
                  selected: selectedIds.contains(assets[i].id),
                  showLabel: showLabels,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class AssetThumb extends StatelessWidget {
  final AssetEntity asset;
  final PhotoSort sort;
  final bool selecting;
  final bool selected;
  final bool showLabel;

  const AssetThumb({
    super.key,
    required this.asset,
    required this.sort,
    this.selecting = false,
    this.selected = false,
    this.showLabel = true,
  });

  /// 좁은 타일에서는 큰 단위부터 잘라내고 작은 시간 단위를 남긴다.
  String _timeText(double width) => compactStamp(galleryDate(asset, sort), width);

  Widget _buildLabel(BuildContext context, bool isVideo, PhotoLabel mode,
      {bool bright = false}) {
    final TextStyle style = TextStyle(
      color: bright ? Colors.black87 : Colors.white,
      fontSize: 9,
      fontWeight: FontWeight.w600,
      shadows: bright
          ? const <Shadow>[Shadow(blurRadius: 3, color: Colors.white70)]
          : const <Shadow>[Shadow(blurRadius: 3)],
    );
    if (isVideo) {
      return Text(formatDuration(asset.duration),
          maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
    }
    if (mode == PhotoLabel.name) {
      // 이름은 앞부분이 우선이라 끝을 자른다.
      return Text(asset.title ?? asset.id,
          maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
    }
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        final double scale = MediaQuery.textScalerOf(context).scale(1);
        final double w = scale <= 0 ? c.maxWidth : c.maxWidth / scale;
        return Text(_timeText(w),
            maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isVideo = asset.type == AssetType.video;
    final PhotoLabel mode = SettingsStore.instance.photoLabel;
    // 1~2열은 타일이 커서 더 큰 썸네일을 요청한다(원본에 가깝게).
    final int columns = SettingsStore.instance.galleryColumns;
    final double logicalWidth = MediaQuery.sizeOf(context).width;
    final ThumbnailSize thumb = ThumbnailSize.square(
      thumbPixelSize(
        logicalTileExtent: logicalWidth / columns.clamp(1, 24),
        devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
        columns: columns,
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        AssetEntityImage(
          asset,
          isOriginal: false,
          thumbnailSize: thumb,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const ColoredBox(
            color: Colors.black26,
            child: Icon(Icons.broken_image_outlined, size: 18),
          ),
        ),
        if (isVideo)
          const Positioned(
            right: 4,
            top: 4,
            child: Icon(Icons.videocam, size: 12, color: Colors.white),
          ),
        if (showLabel && mode != PhotoLabel.none)
          Positioned(
            left: 4,
            right: 4,
            bottom: 3,
            child: LabelContrastScope(
              enabled: SettingsStore.instance.invertLabelOnBright,
              resolvePath: () async => (await asset.file)?.path,
              builder: (BuildContext context, bool bright) =>
                  _buildLabel(context, isVideo, mode, bright: bright),
            ),
          ),
        if (selecting) ...<Widget>[
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: selected ? Colors.black38 : Colors.transparent,
                border: selected
                    ? Border.all(
                        color: Theme.of(context).colorScheme.primary,
                        width: 3,
                      )
                    : null,
              ),
            ),
          ),
          Positioned(
            left: 4,
            top: 4,
            child: Icon(
              selected ? Icons.check_circle : Icons.radio_button_unchecked,
              size: 18,
              color: Colors.white,
            ),
          ),
        ],
      ],
    );
  }
}

/// 아직 불러오지 않은 사진 자리(회색 빈칸).
class _PendingTile extends StatelessWidget {
  const _PendingTile();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Theme.of(context)
          .colorScheme
          .surfaceContainerHighest
          .withValues(alpha: 0.55),
    );
  }
}

/// 미로딩 자리를 격자로 미리 깔아준다.
class _PendingSection extends StatelessWidget {
  final int count;
  final int columns;

  const _PendingSection({required this.count, required this.columns});

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    return GridView.count(
      crossAxisCount: columns.clamp(1, 24),
      padding: const EdgeInsets.symmetric(horizontal: _kHPad),
      mainAxisSpacing: _kTileGap,
      crossAxisSpacing: _kTileGap,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      children: <Widget>[
        for (int i = 0; i < count; i++) const _PendingTile(),
      ],
    );
  }
}

class _AlbumPickerResult {
  final Set<String> ids;
  final AssetPathEntity? openPath;

  const _AlbumPickerResult(this.ids, {this.openPath});
}

/// Multi-select sheet: check folders to load only those, tap the arrow to open
/// a single folder immediately.
class _AlbumPickerSheet extends StatefulWidget {
  final PhotosRepository repo;
  final Set<String> initial;

  const _AlbumPickerSheet({required this.repo, required this.initial});

  @override
  State<_AlbumPickerSheet> createState() => _AlbumPickerSheetState();
}

class _AlbumPickerSheetState extends State<_AlbumPickerSheet> {
  late final List<AssetPathEntity> _albums = <AssetPathEntity>[
    ...widget.repo.albums.where((AssetPathEntity p) => !p.isAll),
  ]..sort((AssetPathEntity a, AssetPathEntity b) =>
      a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  late final Set<String> _selected = <String>{...widget.initial};

  void _toggle(AssetPathEntity p) {
    setState(() {
      if (!_selected.remove(p.id)) _selected.add(p.id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Row(
                children: <Widget>[
                  const Expanded(
                    child: Text(
                      '불러올 폴더 선택',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                  ),
                  Text(
                    '${_selected.length}개 선택',
                    style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            ListTile(
              dense: true,
              leading: const Icon(Icons.all_inclusive),
              title: const Text('전체 사진'),
              subtitle: const Text('모든 폴더에서 불러오기'),
              trailing: Icon(
                _selected.isEmpty
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color: scheme.primary,
              ),
              onTap: () => setState(_selected.clear),
            ),
            const Divider(height: 1),
            Flexible(
              child: _albums.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('앨범이 없습니다'),
                    )
                  : ListView.builder(
                      itemCount: _albums.length,
                      itemBuilder: (BuildContext context, int i) {
                        final AssetPathEntity p = _albums[i];
                        final bool on = _selected.contains(p.id);
                        return ListTile(
                          dense: true,
                          leading: SizedBox(
                            width: 40,
                            height: 40,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: FutureBuilder<AssetEntity?>(
                                future: widget.repo.coverOf(p),
                                builder: (BuildContext context,
                                    AsyncSnapshot<AssetEntity?> snap) {
                                  final AssetEntity? cover = snap.data;
                                  if (cover == null) {
                                    return const ColoredBox(
                                      color: Colors.black12,
                                      child: Icon(Icons.photo_library_rounded,
                                          size: 18),
                                    );
                                  }
                                  return AssetEntityImage(
                                    cover,
                                    isOriginal: false,
                                    thumbnailSize: const ThumbnailSize.square(120),
                                    fit: BoxFit.cover,
                                  );
                                },
                              ),
                            ),
                          ),
                          title: Text(
                            p.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: FutureBuilder<int>(
                            future: p.assetCountAsync,
                            builder: (BuildContext context,
                                    AsyncSnapshot<int> snap) =>
                                Text('${snap.data ?? 0}개'),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              IconButton(
                                tooltip: '이 폴더만 열기',
                                icon: const Icon(Icons.open_in_new, size: 20),
                                onPressed: () => Navigator.of(context).pop(
                                  _AlbumPickerResult(_selected, openPath: p),
                                ),
                              ),
                              Checkbox(
                                value: on,
                                onChanged: (bool? _) => _toggle(p),
                              ),
                            ],
                          ),
                          onTap: () => _toggle(p),
                        );
                      },
                    ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Row(
                children: <Widget>[
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('취소'),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () => Navigator.of(context)
                        .pop(_AlbumPickerResult(_selected)),
                    child: Text(
                      _selected.isEmpty ? '전체 불러오기' : '선택한 폴더만 불러오기',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}











class _Message extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _Message({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 48),
            const SizedBox(height: 16),
            Text(title,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(subtitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

class _PermissionPrompt extends StatelessWidget {
  final bool limited;
  final VoidCallback onRetry;
  final VoidCallback onPickMore;

  const _PermissionPrompt({
    required this.limited,
    required this.onRetry,
    required this.onPickMore,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.photo_library_outlined, size: 56),
            const SizedBox(height: 16),
            const Text('사진 접근 권한이 필요합니다',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            const Text('기기 사진과 동영상을 표시하려면 권한을 허용해 주세요.',
                textAlign: TextAlign.center),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: limited ? onPickMore : onRetry,
              icon: const Icon(Icons.check),
              label: Text(limited ? '사진 더 선택' : '권한 허용'),
            ),
          ],
        ),
      ),
    );
  }
}

void _toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));
}
