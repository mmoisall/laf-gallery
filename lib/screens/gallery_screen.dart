import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb, setEquals;
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/app_text.dart';
import '../data/archive_utils.dart';
import '../data/local_sort.dart';
import '../data/photos_repository.dart';
import '../data/settings_store.dart';
import '../widgets.dart';
import '../widgets/breakpoints.dart';
import '../widgets/chrome_insets.dart';
import '../widgets/entry_chrome.dart';
import '../widgets/entry_view.dart';
import '../widgets/gallery_scrubber.dart';
import '../widgets/label_contrast_scope.dart';
import '../widgets/shell_insets.dart';
import '../widgets/tab_stack.dart';
import 'reading_mode_screen.dart';
import 'settings_screen.dart';

const double _kScopeBannerH = 40;

/// Whether labels are shown at the current density for the configured minimum.
bool photoLabelsVisibleAtColumns(int columns, int minColumns) =>
    minColumns == 0 || columns >= minColumns;

/// 타일의 세로/가로 비(높이/너비). 0.1~10으로 자르고, 크기를 모르면 1.
double _assetAspect(AssetEntity a) {
  final int w = a.width;
  final int h = a.height;
  if (w <= 0 || h <= 0) return 1;
  return (h / w).clamp(0.1, 10);
}

/// 지금 화면에서 '원본 비율 타일'이 켜진 것으로 보이는가.
///
/// 설정이 null(자동)이면 보기 방식 기본값을 따른다(grid만 정사각).
bool _aspectTilesOn(SettingsStore s) =>
    s.galleryAspectTiles ?? (s.entryViewMode != EntryViewMode.grid);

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

class _GalleryScreenState extends State<GalleryScreen>
    with ChromeInsetHost<GalleryScreen> {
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
  String _loadPhase = tr('준비 중…');
  final ValueNotifier<bool> _labelsVisible = ValueNotifier<bool>(false);
  Timer? _labelHideTimer;
  DateTime _lastDaysRebuild = DateTime.fromMillisecondsSinceEpoch(0);
  String? _error;
  List<AssetEntity> _assets = <AssetEntity>[];
  List<PhotoDay> _days = <PhotoDay>[];
  PhotoSort _lastSort = SettingsStore.instance.photoSort;
  EntryViewMode _lastTileMode = SettingsStore.instance.entryViewMode;
  StaggerKind _lastStagger = SettingsStore.instance.entryStaggerKind;
  GalleryAxis _lastAxis = SettingsStore.instance.galleryAxis;
  int _lastLanes = SettingsStore.instance.galleryColumns;
  Set<String> _lastAlbumIds = <String>{
    ...SettingsStore.instance.galleryAlbumIds,
  };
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
    final bool scopeChanged =
        widget.albumIds == null &&
        !setEquals(SettingsStore.instance.galleryAlbumIds, _lastAlbumIds);
    final bool columnsChanged =
        SettingsStore.instance.galleryColumns != _lastLanes;
    final bool geometryChanged =
        SettingsStore.instance.entryViewMode != _lastTileMode ||
        SettingsStore.instance.entryStaggerKind != _lastStagger ||
        SettingsStore.instance.galleryAxis != _lastAxis ||
        columnsChanged;
    final double oldFraction =
        _scroll.hasClients && safeMaxScrollExtent(_scroll) > 0
        ? (_scroll.offset / safeMaxScrollExtent(_scroll)).clamp(0.0, 1.0)
        : 0.0;
    _lastTileMode = SettingsStore.instance.entryViewMode;
    _lastStagger = SettingsStore.instance.entryStaggerKind;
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
      _loadPhase = tr('권한 확인 중…');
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
      if (mounted) setState(() => _loadPhase = tr('앨범 목록 불러오는 중…'));
      await _repo.loadPaths();
      await _loadAllAssets();
      if (!mounted) return;
      setState(() {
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
            ? tr('전체 사진 불러오는 중…')
            : tr(
                '선택한 폴더 {n}개 불러오는 중…',
              ).replaceAll('{n}', '${ids.length}');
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
      if (!_hasMore) break;
    }
    _hasMore = !cursor.done && _hasMore;
    _days = _grouped(_assets);
    _lastDaysRebuild = DateTime.now();
  }

  /// 나머지는 백그라운드로 이어서 읽는다(진행률·미로딩 회색칸 갱신).
  Future<void> _continueLoad() async {
    final PhotoCursor? cursor = _cursor;
    if (cursor == null) return;
    while (mounted && !cursor.done && _hasMore) {
      await _loadMore();
    }
    if (mounted) {
      setState(() => _loading = false);
    }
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
          a.title ?? (a.type == AssetType.video ? tr('동영상') : tr('사진')),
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
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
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
      _loadPhase = tr(
        '{name} 불러오는 중…',
      ).replaceAll('{name}', path.name);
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
      _toast(context, tr('앨범 목록을 아직 불러오지 못했습니다'));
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
    if (ids.isEmpty) return tr('전체 사진');
    final List<String> names =
        _repo.albums
            .where((AssetPathEntity p) => ids.contains(p.id))
            .map((AssetPathEntity p) => p.name)
            .toList()
          ..sort();
    if (names.isEmpty) {
      return tr('선택 폴더 {n}개').replaceAll('{n}', '${ids.length}');
    }
    if (names.length == 1) return names.first;
    if (names.length == 2) return '${names[0]}, ${names[1]}';
    return tr('{name} 외 {n}개')
        .replaceAll('{name}', names.first)
        .replaceAll('{n}', '${names.length - 1}');
  }

  Widget _loadingView() {
    final int total = _loadTotal;
    final int done = _loadDone;
    final double? value = total > 0
        ? (done / total).clamp(0.0, 1.0).toDouble()
        : null;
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
              total > 0 ? '$percent%  ·  $done / $total' : tr('항목 수 확인 중…'),
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            if (total > 0) LinearProgressIndicator(value: value, minHeight: 6),
            const SizedBox(height: 18),
            Text(
              tr('사진이 많으면 오래 걸립니다.\n폴더를 선택하면 그 폴더만 불러옵니다.'),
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
                label: Text(tr('불러올 폴더 선택')),
              ),
          ],
        ),
      ),
    );
  }

  Widget _loadingProgressBanner(BuildContext context) {
    final int total = _loadTotal;
    final int done = _loadDone;
    final double? value = total > 0
        ? (done / total).clamp(0.0, 1.0).toDouble()
        : null;
    final int percent = value == null ? 0 : (value * 100).floor();
    return Positioned(
      left: 16,
      right: 16,
      top: _barPadding(context).top + 8,
      child: IgnorePointer(
        child: Material(
          color: Theme.of(context).colorScheme.surface,
          elevation: 3,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        _loadPhase,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text('$percent%  ·  $done / $total'),
                  ],
                ),
                const SizedBox(height: 6),
                LinearProgressIndicator(value: value, minHeight: 4),
              ],
            ),
          ),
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
              Icon(
                Icons.folder_open_outlined,
                size: 18,
                color: scheme.onSecondaryContainer,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('폴더 {n}개만 불러옴 · {title}')
                      .replaceAll('{n}', '${ids.length}')
                      .replaceAll('{title}', _scopeTitle),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: scheme.onSecondaryContainer,
                  ),
                ),
              ),
              TextButton(
                onPressed: _showAlbumPicker,
                child: Text(tr('변경')),
              ),
              TextButton(
                onPressed: () =>
                    SettingsStore.instance.setGalleryAlbumIds(const <String>[]),
                child: Text(tr('전체')),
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
        chunk.sort(
          (AssetEntity a, AssetEntity b) =>
              naturalCompare(a.title ?? a.id, b.title ?? b.id),
        );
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
    } catch (e) {
      _hasMore = false;
      if (mounted) setState(() => _error = '$e');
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
      final int c = naturalCompare(
        a[i].title ?? a[i].id,
        b[j].title ?? b[j].id,
      );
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
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
        _loadPhase = tr('앨범 목록 불러오는 중…');
        _loadDone = 0;
        _loadTotal = 0;
      });
    }
    try {
      await _repo.loadPaths();
      await _loadAllAssets();
      if (!mounted) return;
      setState(() {});
      unawaited(_continueLoad());
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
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
        await PhotoManager.editor.android.favoriteAsset(
          entity: e,
          favorite: fav,
        );
      }
      if (mounted) _toast(context, fav ? tr('즐겨찾기 추가') : tr('즐겨찾기 해제'));
    } catch (e) {
      if (mounted) {
        _toast(context, tr('즐겨찾기 실패: {e}').replaceAll('{e}', '$e'));
      }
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
      if (mounted) _toast(context, tr('공유할 파일이 없습니다'));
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
        title: Text(tr('삭제')),
        content: Text(
          tr('선택한 {n}개 항목을 삭제할까요?').replaceAll('{n}', '${ids.length}'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('취소')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr('삭제')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await PhotoManager.editor.deleteWithIds(ids);
      if (mounted) _toast(context, tr('삭제되었습니다'));
    } catch (e) {
      if (mounted) {
        _toast(context, tr('삭제 실패: {e}').replaceAll('{e}', '$e'));
      }
    }
    _exitSelect();
    await _init();
  }

  /// 스크롤 방향에 따라 접히고 펴지는 앱바. 검색·선택 중에는 항상 펴진다.
  /// 스크러버 조작은 드래그 알림이 아니라 컨트롤러 상태를 바꾸지 않는다.
  /// 갤러리모드 하단 툴바: 보기 방식 · 정렬 · 줌 · 검색.
  ///
  /// 좁은 화면(<600dp)이나 글자가 큰 경우에는 5개만 두고 나머지는
  /// '더보기' 메뉴로 넘긴다(라벨 잘림 방지). 버튼은 항상 48dp 터치 높이.
  Widget _galleryToolbar(BuildContext context) {
    if (_selecting || _searching) return const SizedBox.shrink();
    final SettingsStore s = SettingsStore.instance;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final double width = MediaQuery.sizeOf(context).width;
    final double textScale = MediaQuery.textScalerOf(context).scale(1);
    final bool tight =
        windowClassOf(width).isCompact || textScale > 1.15;

    Widget viewButton() => Expanded(
      child: PopupMenuButton<String>(
        tooltip: tr('보기 방식'),
        onSelected: (String v) => applyTileView(s, v),
        itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
          tileViewItem(
            value: 'grid',
            icon: Icons.grid_view,
            label: tr('그리드'),
            checked: tileViewKey(s) == 'grid',
          ),
          tileViewItem(
            value: 'staggered-h',
            icon: Icons.view_day,
            label: tr('엇갈림 가로'),
            checked: tileViewKey(s) == 'staggered-h',
          ),
          tileViewItem(
            value: 'staggered-v',
            icon: Icons.view_week,
            label: tr('엇갈림 세로'),
            checked: tileViewKey(s) == 'staggered-v',
          ),
          tileViewItem(
            value: 'staggered-b',
            icon: Icons.view_quilt,
            label: tr('엇갈림 양방'),
            checked: tileViewKey(s) == 'staggered-b',
          ),
        ],
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Center(
            child: _toolButtonContent(
              context,
              icon: tileViewIcon(s),
              label: tr('보기'),
            ),
          ),
        ),
      ),
    );
    Widget axisButton() => _toolButton(
      context,
      icon: s.galleryAxis == GalleryAxis.vertical
          ? Icons.swap_vert
          : Icons.swap_horiz,
      label: s.galleryAxis == GalleryAxis.vertical ? tr('세로') : tr('가로'),
      tooltip: s.galleryAxis == GalleryAxis.vertical
          ? tr('세로 스크롤')
          : tr('가로 스크롤'),
      onTap: () => s.setGalleryAxis(
        s.galleryAxis == GalleryAxis.vertical
            ? GalleryAxis.horizontal
            : GalleryAxis.vertical,
      ),
    );
    Widget sortButton() => _toolButton(
      context,
      icon: Icons.sort,
      label: tr('정렬'),
      tooltip: photoSortLabel(s.photoSort),
      onTap: () => _showSortSheet(context),
    );
    Widget zoomOut() => _toolButton(
      context,
      icon: Icons.zoom_out,
      label: tr('줌 아웃'),
      onTap: () => _stepColumns(1),
    );
    Widget zoomIn() => _toolButton(
      context,
      icon: Icons.zoom_in,
      label: tr('줌 인'),
      onTap: () => _stepColumns(-1),
    );
    Widget labels() => _toolButton(
      context,
      icon: s.photoLabelsEnabled
          ? Icons.label
          : Icons.label_off_outlined,
      label: tr('라벨'),
      onTap: () => s.setPhotoLabelsEnabled(!s.photoLabelsEnabled),
    );
    Widget aspect() => _toolButton(
      context,
      icon: _aspectTilesOn(s) ? Icons.aspect_ratio : Icons.crop_square,
      label: tr('타일'),
      tooltip: _aspectTilesOn(s)
          ? tr('타일 모양: 원본 비율')
          : tr('타일 모양: 정사각형'),
      onTap: () => setState(
        () => s.setGalleryAspectTiles(!_aspectTilesOn(s)),
      ),
    );
    Widget search() => _toolButton(
      context,
      icon: Icons.search,
      label: tr('검색'),
      onTap: () {
        widget.chrome.show();
        setState(() => _searching = true);
      },
    );

    final List<Widget> row = tight
        ? <Widget>[
            viewButton(),
            axisButton(),
            sortButton(),
            zoomIn(),
            search(),
            _toolOverflow(
              context,
              <_GalleryTool>[
                _GalleryTool(Icons.zoom_out, tr('줌 아웃'), () => _stepColumns(1)),
                _GalleryTool(
                  s.photoLabelsEnabled
                      ? Icons.label
                      : Icons.label_off_outlined,
                  tr('라벨'),
                  () => s.setPhotoLabelsEnabled(!s.photoLabelsEnabled),
                ),
                _GalleryTool(
                  _aspectTilesOn(s)
                      ? Icons.aspect_ratio
                      : Icons.crop_square,
                  _aspectTilesOn(s)
                      ? tr('타일 모양: 원본 비율')
                      : tr('타일 모양: 정사각형'),
                  () => setState(
                    () => s.setGalleryAspectTiles(!_aspectTilesOn(s)),
                  ),
                ),
              ],
            ),
          ]
        : <Widget>[
            viewButton(),
            axisButton(),
            sortButton(),
            zoomOut(),
            zoomIn(),
            labels(),
            aspect(),
            search(),
          ];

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
          child: SizedBox(height: 52, child: Row(children: row)),
        ),
      ),
    );
  }

  /// 툴바에서 밀려난 동작을 담는 '더보기' 메뉴.
  Widget _toolOverflow(BuildContext context, List<_GalleryTool> actions) {
    return Expanded(
      child: PopupMenuButton<int>(
        tooltip: tr('더보기'),
        icon: const Icon(Icons.more_vert),
        onSelected: (int i) => actions[i].onTap(),
        itemBuilder: (BuildContext context) => <PopupMenuEntry<int>>[
          for (int i = 0; i < actions.length; i++)
            PopupMenuItem<int>(
              value: i,
              child: Row(
                children: <Widget>[
                  Icon(actions[i].icon, size: 18),
                  const SizedBox(width: 12),
                  Flexible(child: Text(actions[i].label)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// 위/아래 바가 덮는 만큼의 스크롤 여백(바가 숨겨도 값은 그대로).
  ///
  /// 레이아웃이 끝나면 실제 바/본문 사각형으로 잰 값([chromeInsets])을 쓰고,
  /// 첫 프레임만 상수 근사값을 쓴다.
  EdgeInsets _barPadding(BuildContext context) {
    final EdgeInsets measured = chromeInsets.padding;
    if (!chromeInsets.isZero) return measured;
    final MediaQueryData mq = MediaQuery.of(context);
    return EdgeInsets.only(
      top:
          ShellInsets.stripOf(context) +
          mq.padding.top +
          kToolbarHeight +
          (_scopeActive ? _kScopeBannerH : 0),
      bottom: mq.padding.bottom + 52,
    );
  }

  /// 창 폭 구간에 맞춘 실제 열 수(기본 4열이면 medium 5·expanded 6).
  int _columnsFor(BuildContext context) => galleryColumnsFor(
    windowClassOf(MediaQuery.sizeOf(context).width),
    configured: SettingsStore.instance.galleryColumns,
  );

  /// 툴바 버튼 내용(아이콘 + 작은 라벨). 팝업 버튼 안에서도 쓴다.
  Widget _toolButtonContent(
    BuildContext context, {
    required IconData icon,
    required String label,
  }) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Icon(icon, size: 20, color: scheme.onSurfaceVariant),
          if (label.isNotEmpty)
            Text(
              label,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                height: 1.2,
                color: scheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }

  Widget _toolButton(
    BuildContext context, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    String? tooltip,
  }) {
    final Widget child = InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Center(
          child: _toolButtonContent(context, icon: icon, label: label),
        ),
      ),
    );
    return Expanded(
      child: tooltip == null ? child : Tooltip(message: tooltip, child: child),
    );
  }

  /// 열 수를 한 단계 옮긴다(음수 = 사진 크게).
  void _stepColumns(int delta) {
    final List<int> options = SettingsStore.galleryColumnOptions;
    final int index = options.indexOf(_columnsFor(context));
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
      key: chromeMetrics.barKey,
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
            tooltip: tr('불러올 폴더 선택'),
            onPressed: _showAlbumPicker,
          ),
        IconButton(
          icon: const Icon(Icons.search),
          onPressed: () {
            widget.chrome.show();
            setState(() => _searching = true);
          },
        ),
        IconButton(icon: const Icon(Icons.refresh), onPressed: _init),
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
      leading: IconButton(
        icon: const Icon(Icons.close),
        onPressed: _exitSelect,
      ),
      title: Text('${_selected.length}${tr('개 선택')}'),
      actions: <Widget>[
        IconButton(
          tooltip: tr('즐겨찾기'),
          icon: const Icon(Icons.favorite_border),
          onPressed: _actFavorite,
        ),
        IconButton(
          tooltip: tr('공유'),
          icon: const Icon(Icons.share_outlined),
          onPressed: _actShare,
        ),
        IconButton(
          tooltip: tr('삭제'),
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
        decoration: InputDecoration(
          hintText: tr('파일명 검색'),
          border: InputBorder.none,
        ),
        onChanged: (String v) => setState(() => _query = v),
      ),
      actions: <Widget>[
        IconButton(
          icon: const Icon(Icons.date_range),
          tooltip: tr('기간 검색'),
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

    final bool searchLabels = photoLabelsVisibleAtColumns(
      SettingsStore.instance.galleryColumns,
      minLabelColumns,
    );
    final String q = _query.trim().toLowerCase();
    final DateTimeRange? range = _dateRange;
    final List<AssetEntity> results = _assets.where((AssetEntity a) {
      final bool mq = q.isEmpty || (a.title ?? '').toLowerCase().contains(q);
      bool md = true;
      if (range != null) {
        final DateTime d = galleryDate(a, sort);
        md =
            !d.isBefore(
              DateTime(range.start.year, range.start.month, range.start.day),
            ) &&
            !d.isAfter(
              DateTime(
                range.end.year,
                range.end.month,
                range.end.day,
                23,
                59,
                59,
              ),
            );
      }
      return mq && md;
    }).toList();
    final Map<String, AssetEntity> byId = <String, AssetEntity>{
      for (final AssetEntity a in results) a.id: a,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(height: _barPadding(context).top),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text(
            '${results.length}${tr('개 결과')}'
            '${range != null ? ' · ${range.start.year}.${range.start.month}.${range.start.day}~${range.end.year}.${range.end.month}.${range.end.day}' : ''}',
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: results.isEmpty
              ? Center(child: Text(tr('결과가 없습니다')))
              : EntryView(
                  items: <EntryItem>[
                    for (int i = 0; i < results.length; i++)
                      EntryItem(
                        id: results[i].id,
                        title: results[i].title ?? results[i].id,
                        aspect: _assetAspect(results[i]),
                        showLabel: false,
                        onTap: () =>
                            _openReading(results, i, title: tr('검색 결과')),
                      ),
                  ],
                  mode: SettingsStore.instance.entryViewMode,
                  columns: galleryColumnsFor(
                    windowClassOf(MediaQuery.sizeOf(context).width),
                    configured: SettingsStore.instance.galleryColumns,
                  ),
                  axis:
                      SettingsStore.instance.galleryAxis ==
                          GalleryAxis.horizontal
                      ? Axis.horizontal
                      : Axis.vertical,
                  staggerKind: SettingsStore.instance.entryStaggerKind,
                  aspectTiles: SettingsStore.instance.galleryAspectTiles,
                  tileRadius: 0,
                  labelFontScale: SettingsStore.instance.galleryLabelFontScale,
                  invertLabelOnBright:
                      SettingsStore.instance.invertLabelOnBright,
                  thumbBuilder: (EntryItem item, double _) => AssetThumb(
                    asset: byId[item.id]!,
                    sort: sort,
                    showLabel: searchLabels,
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
    // 설정한 열 수부터 라벨을 표시한다(0 = 모든 밀도에서 표시).
    final int minLabelColumns = SettingsStore.instance.photoLabelMinColumns;
    final bool showLabels = photoLabelsVisibleAtColumns(
      SettingsStore.instance.galleryColumns,
      minLabelColumns,
    );
    seedChromeInsets(
      topBarHeight: kToolbarHeight + (_scopeActive ? _kScopeBannerH : 0),
      bottomBarHeight: 52,
    );
    scheduleChromeMeasure();
    return Scaffold(
      // 위/아래 바를 화면 위에 겹쳐 그린다 — 바가 숨을 때 본문이 밀리지 않게.
      extendBodyBehindAppBar: true,
      extendBody: true,
      appBar: _chromeBar(context),
      bottomNavigationBar: KeyedSubtree(
        key: chromeMetrics.bottomKey,
        child: _galleryToolbar(context),
      ),
      body: KeyedSubtree(
        key: chromeMetrics.bodyKey,
        child: _loading && _error == null && _assets.isEmpty && _loadTotal == 0
          ? _loadingView()
          : Stack(
              fit: StackFit.expand,
              children: <Widget>[
                _unsupported
                    ? _Message(
                        icon: Icons.devices_other,
                        title: tr('이 플랫폼에서는 기기 갤러리를 지원하지 않습니다'),
                        subtitle: tr('Android/iOS 실기기에서 사진 접근이 동작합니다.'),
                      )
                    : _error != null
                    ? _Message(
                        icon: Icons.error_outline,
                        title: tr('사진을 불러오지 못했습니다'),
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
                        onNotification: (ScrollNotification notification) {
                          if (notification is ScrollStartNotification ||
                              notification is ScrollUpdateNotification) {
                            if (!_labelsVisible.value) {
                              _labelsVisible.value = true;
                            }
                          } else if (notification is ScrollEndNotification) {
                            _bumpLabels();
                          }
                          return false;
                        },
                        child: NotificationListener<ScrollMetricsNotification>(
                          // 스크롤할 것이 없으면 바를 다시 보여준다.
                          onNotification: (ScrollMetricsNotification n) {
                            if (n.metrics.maxScrollExtent <= 0) {
                              WidgetsBinding.instance.addPostFrameCallback((
                                Duration _,
                              ) {
                                if (mounted) widget.chrome.show();
                              });
                            }
                            return false;
                          },
                          child: ValueListenableBuilder<bool>(
                            valueListenable: _labelsVisible,
                            builder: (BuildContext context, bool labelsOn, _) {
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
                if (_loading && _error == null) _loadingProgressBanner(context),
              ],
            ),
          ),
    );
  }
}

const double _kBannerH = 48;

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
  /// 스크러버를 잡는 동안 참(그리드 스크롤과 탭 스와이프를 함께 잠근다).
  bool _scrubbing = false;

  /// EntryView의 실제 배치를 잰 값(눈금·연 칩·포커스가 쓴다).
  EntryViewScrollMetrics? _metrics;

  /// 각 날짜(day)의 첫 사진이 놓인 스크롤 오프셋.
  List<double> _dayOffsets = <double>[];
  List<int> _yearFirstDay = <int>[];
  List<int> _yearValue = <int>[];

  /// 스크러버를 잡는 동안 그리드 스크롤과 탭 스와이프를 함께 잠근다.
  void _setScrubbing(bool v) {
    widget.chrome.setSwipeBlocked(v);
    if (_scrubbing == v) return;
    setState(() => _scrubbing = v);
  }

  /// 항목 id → 사진(썸네일 빌더가 쓴다).
  Map<String, AssetEntity> _assetById = <String, AssetEntity>{};

  /// EntryView에 넘길 항목(사진 순서 그대로, 날짜별 그룹 헤더로 묶음).
  List<EntryItem> _entryItems() {
    final Map<String, AssetEntity> byId = <String, AssetEntity>{};
    final List<EntryItem> out = <EntryItem>[];
    for (final PhotoDay day in widget.days) {
      for (int i = 0; i < day.assets.length; i++) {
        final AssetEntity a = day.assets[i];
        byId[a.id] = a;
        out.add(
          EntryItem(
            id: a.id,
            title: a.title ?? a.id,
            aspect: _assetAspect(a),
            group: day.header,
            showLabel: false,
            onTap: () {
              if (widget.selecting) {
                widget.onToggle(a);
              } else {
                widget.onOpen(a, i, day.assets);
              }
            },
            onLongPress: () => widget.onLongPress(a),
          ),
        );
      }
    }
    _assetById = byId;
    return out;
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

  /// EntryView의 실제 배치를 재서 눈금·연 칩·포커스가 쓸 오프셋을 채운다.
  void _captureMetrics({
    required List<EntryItem> items,
    required EntryViewMode mode,
    required Axis axis,
    required int columns,
    required StaggerKind kind,
    required Size viewportSize,
    required EdgeInsets scrollPadding,
  }) {
    final EntryViewScrollMetrics metrics = measureEntryViewScroll(
      items: items,
      mode: mode,
      columns: columns,
      staggerKind: kind,
      axis: axis,
      viewportSize: viewportSize,
      scrollPadding: scrollPadding,
      pendingCount: widget.pending,
      aspectTiles: SettingsStore.instance.galleryAspectTiles,
    );
    _metrics = metrics;
    final List<EntryViewScrollPosition> positions = metrics.items;
    // 날짜별 첫 사진의 오프셋(눈금·점프·연 칩이 쓴다).
    final List<double> offs = <double>[];
    final List<int> yearFirst = <int>[];
    final List<int> yearVals = <int>[];
    int flat = 0;
    int lastYear = -1;
    for (int i = 0; i < widget.days.length; i++) {
      final DateTime d = widget.days[i].date;
      if (d.year != lastYear) {
        yearFirst.add(i);
        yearVals.add(d.year);
        lastYear = d.year;
      }
      offs.add(flat < positions.length ? positions[flat].offset : 0);
      flat += widget.days[i].assets.length;
    }
    _dayOffsets = offs;
    _yearFirstDay = yearFirst;
    _yearValue = yearVals;
    _maybeFocusOnAsset(positions);
  }

  /// 확대 후 대상 사진이 보이도록 한 번만 스크롤한다.
  void _maybeFocusOnAsset(List<EntryViewScrollPosition> positions) {
    final String? id = widget.focusAssetId;
    if (id == null || positions.isEmpty) return;
    int flat = 0;
    for (final PhotoDay day in widget.days) {
      final int i = day.assets.indexWhere((AssetEntity a) => a.id == id);
      if (i >= 0) {
        final int index = (flat + i).clamp(0, positions.length - 1);
        final double target = positions[index].offset;
        WidgetsBinding.instance.addPostFrameCallback((Duration _) {
          if (!widget.controller.hasClients) return;
          final double max = safeMaxScrollExtent(widget.controller);
          widget.controller.jumpTo(target.clamp(0.0, max));
          widget.onFocusHandled();
        });
        return;
      }
      flat += day.assets.length;
    }
    widget.onFocusHandled();
  }

  Duration get _domainSpan {
    if (widget.days.length < 2) return const Duration(days: 1);
    final Duration d = widget.days.first.date.difference(widget.days.last.date);
    return d.inMilliseconds <= 0 ? const Duration(days: 1) : d;
  }

  double get _maxScrollExtent =>
      widget.controller.hasClients ? safeMaxScrollExtent(widget.controller) : 0;

  double get _viewportExtent {
    if (!widget.controller.hasClients) return 0;
    final ScrollPosition position = widget.controller.position;
    return position.hasViewportDimension ? position.viewportDimension : 0;
  }

  double get _scrollFraction {
    final double max = _maxScrollExtent;
    if (max <= 0) return 0;
    return (widget.controller.offset / max).clamp(0.0, 1.0);
  }

  double _fractionForDayIndex(int index) {
    final double contentExtent = _contentExtent;
    if (contentExtent <= 0 || _dayOffsets.isEmpty) return 0;
    return (_dayOffsets[index.clamp(0, _dayOffsets.length - 1)] / contentExtent)
        .clamp(0.0, 1.0);
  }

  double get _contentExtent =>
      _metrics?.contentExtent ?? (_maxScrollExtent + _viewportExtent);

  DateTime _dateAtContentFraction(double fraction) {
    final double contentExtent = _contentExtent;
    final double offset = (contentExtent * fraction.clamp(0.0, 1.0)).clamp(
      0.0,
      contentExtent,
    );
    final int index = _dayIndexForOffset(offset);
    return widget.days[index.clamp(0, widget.days.length - 1)].date;
  }

  void _jumpToScrollFraction(double fraction) {
    if (!widget.controller.hasClients) return;
    final double max = safeMaxScrollExtent(widget.controller);
    widget.controller.jumpTo((max * fraction).clamp(0.0, max));
  }

  IndexUnit _unitForSpan(Duration span) {
    if (span.inDays >= 365) return IndexUnit.year;
    if (span.inDays >= 60) return IndexUnit.month;
    return IndexUnit.day;
  }

  int _unitForScrollSpan(double span, double center) {
    final int columns = SettingsStore.instance.galleryColumns;
    // 고밀도에서는 그룹이 월/연 단위이므로 스크러버 단위도 그에 맞춘다.
    if (columns >= 24) return 0;
    final double contentExtent = _contentExtent;
    if (contentExtent <= 0) return _unitForSpan(_domainSpan).index;
    final double start = ((center - span / 2).clamp(0.0, 1.0)) * contentExtent;
    final double end = ((center + span / 2).clamp(0.0, 1.0)) * contentExtent;
    final DateTime a = widget.days[_dayIndexForOffset(start)].date;
    final DateTime b = widget.days[_dayIndexForOffset(end)].date;
    final int unit = _unitForSpan(Duration(days: a.difference(b).inDays.abs()))
        .index;
    return columns >= 7 ? (unit == 0 ? 0 : 1) : unit;
  }

  /// 열 수에 맞는 스크러버 단위 이름.
  List<String> get _unitLabels => SettingsStore.instance.galleryColumns >= 24
      ? <String>[tr('연')]
      : (SettingsStore.instance.galleryColumns >= 7
            ? <String>[tr('연'), tr('월')]
            : <String>[tr('연'), tr('월'), tr('일')]);

  List<ScrubberMark> _scrubberTicks(int unit, double from, double to) {
    final double contentExtent = _contentExtent;
    if (contentExtent <= 0 || _dayOffsets.isEmpty) return <ScrubberMark>[];
    final int first = _dayIndexForOffset(from * contentExtent);
    final int last = _dayIndexForOffset(to * contentExtent)
        .clamp(first, widget.days.length - 1);
    final int stride = ((last - first) / 64).ceil().clamp(
      1,
      widget.days.length,
    );
    final List<ScrubberMark> marks = <ScrubberMark>[];
    DateTime? previous;
    for (int i = first; i <= last; i += stride) {
      final DateTime date = widget.days[i].date;
      final bool major = switch (IndexUnit.values[unit]) {
        IndexUnit.year => previous == null || date.year != previous.year,
        IndexUnit.month =>
          previous == null ||
              date.year != previous.year ||
              date.month != previous.month,
        IndexUnit.day => true,
      };
      if (major) {
        final String label = switch (IndexUnit.values[unit]) {
          IndexUnit.year => tr('{n}년').replaceAll('{n}', '${date.year}'),
          IndexUnit.month =>
            previous != null && date.year == previous.year
                ? tr('{n}월').replaceAll('{n}', '${date.month}')
                : tr('{y}년 {m}월')
                      .replaceAll('{y}', '${date.year}')
                      .replaceAll('{m}', '${date.month}'),
          IndexUnit.day => '${date.month}/${date.day}',
        };
        marks.add(ScrubberMark(_fractionForDayIndex(i), label));
      }
      previous = date;
    }
    return marks;
  }

  String _unitLabel(DateTime d, IndexUnit u, int refYear) => switch (u) {
    IndexUnit.year => tr('{n}년').replaceAll('{n}', '${d.year}'),
    IndexUnit.month =>
      d.year == refYear
          ? tr('{n}월').replaceAll('{n}', '${d.month}')
          : tr('{y}년 {m}월')
                .replaceAll('{y}', '${d.year}')
                .replaceAll('{m}', '${d.month}'),
    IndexUnit.day =>
      d.year == refYear
          ? tr('{m}월 {d}일')
                .replaceAll('{m}', '${d.month}')
                .replaceAll('{d}', '${d.day}')
          : tr('{y}년 {m}월 {d}일')
                .replaceAll('{y}', '${d.year}')
                .replaceAll('{m}', '${d.month}')
                .replaceAll('{d}', '${d.day}'),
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
  }

  void _stepMonth(int dir) {
    if (widget.days.isEmpty) return;
    final double off = widget.controller.hasClients
        ? widget.controller.offset
        : 0;
    final int idx = _dayIndexForOffset(off)
        .clamp(0, widget.days.length - 1);
    final DateTime cur = widget.days[idx].date;
    _jumpToDate(DateTime(cur.year, cur.month + dir, 1));
  }

  @override
  Widget build(BuildContext context) {
    if (widget.days.isEmpty) {
      return Center(child: Text(tr('사진이 없습니다')));
    }
    final SettingsStore settings = SettingsStore.instance;
    final bool horizontal = settings.galleryAxis == GalleryAxis.horizontal;
    final Axis axis = horizontal ? Axis.horizontal : Axis.vertical;
    final EntryViewMode mode = settings.entryViewMode;
    final int columns = galleryColumnsFor(
      windowClassOf(MediaQuery.sizeOf(context).width),
      configured: settings.galleryColumns,
    );
    final StaggerKind kind = settings.entryStaggerKind;
    final EdgeInsets bars = widget.barPadding;
    // 제한 권한 배너는 스크롤 내용 위에 고정해 띄운다(로딩 진행 배너와 같은 방식).
    final EdgeInsets pad = EdgeInsets.only(
      top: bars.top + (widget.limited ? _kBannerH : 0),
      bottom: bars.bottom,
    );
    final List<EntryItem> items = _entryItems();
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        _captureMetrics(
          items: items,
          mode: mode,
          axis: axis,
          columns: columns,
          kind: kind,
          viewportSize: constraints.biggest,
          scrollPadding: pad,
        );
        return Stack(
          children: <Widget>[
            RefreshIndicator(
              onRefresh: widget.onRefresh,
              child: EntryView(
                controller: widget.controller,
                items: items,
                mode: mode,
                columns: columns,
                axis: axis,
                staggerKind: kind,
                aspectTiles: settings.galleryAspectTiles,
                scrollPadding: pad,
                tileRadius: 0,
                scrollLocked: _scrubbing,
                pendingCount: widget.pending,
                labelFontScale: settings.galleryLabelFontScale,
                invertLabelOnBright: settings.invertLabelOnBright,
                thumbBuilder: (EntryItem item, double _) {
                  final AssetEntity asset = _assetById[item.id]!;
                  return AssetThumb(
                    asset: asset,
                    sort: settings.photoSort,
                    selecting: widget.selecting,
                    selected: widget.selectedIds.contains(asset.id),
                    showLabel: widget.showLabels,
                  );
                },
              ),
            ),
            if (widget.limited)
              Positioned(
                left: 0,
                right: 0,
                top: bars.top,
                child: _limitedBanner(context),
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
                      chips.add(
                        Positioned(
                          right: 8,
                          top: y + 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              tr(
                                '{n}년',
                              ).replaceAll('{n}', '${_yearValue[i]}'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        ),
                      );
                    }
                    return Stack(children: chips);
                  },
                ),
              ),
            ),
            scrubberHost(
              axis: axis,
              context: context,

              child: AnimatedBuilder(
                animation: widget.controller,
                builder: (BuildContext context, _) {
                  final double max = _maxScrollExtent;
                  final double viewport = _viewportExtent;
                  return GalleryScrubber(
                    axis: axis,
                    position: _scrollFraction,
                    minSpan: viewport + max > 0
                        ? (viewport / (viewport + max)).clamp(0.0, 1.0)
                        : 0.0,
                    unitLabels: _unitLabels,
                    unitForSpan: _unitForScrollSpan,
                    labelFor: (double fraction, int unit) {
                      final DateTime date = _dateAtContentFraction(fraction);
                      return _unitLabel(
                        date,
                        IndexUnit.values[unit],
                        date.year,
                      );
                    },
                    ticksFor: _scrubberTicks,
                    onJump: _jumpToScrollFraction,
                    onStep: (int direction) => _stepMonth(-direction),
                    railScrollController: widget.controller,
                    // 스크러버를 잡는 동안 그리드 스크롤과 탭 스와이프를 함께 잠근다.
                    onSwipeBlock: _setScrubbing,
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
              Expanded(child: Text(tr('일부 사진만 표시 중입니다'))),
              TextButton(
                onPressed: widget.onPickMore,
                child: Text(tr('더 선택')),
              ),
            ],
          ),
        ),
      ),
    );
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
  /// 스크러버를 잡는 동안 참(그리드 스크롤과 탭 스와이프를 함께 잠근다).
  bool _scrubbing = false;

  /// EntryView의 실제 배치를 잰 값(눈금·점프·포커스가 쓴다).
  EntryViewScrollMetrics? _metrics;

  /// 항목 id → 사진(썸네일 빌더가 쓴다).
  Map<String, AssetEntity> _assetById = <String, AssetEntity>{};

  int get _count => widget.assets.length;

  String _nameOf(int i) => widget.assets[i].title ?? widget.assets[i].id;

  /// 스크러버를 잡는 동안 그리드 스크롤과 탭 스와이프를 함께 잠근다.
  void _setScrubbing(bool v) {
    widget.chrome.setSwipeBlocked(v);
    if (_scrubbing == v) return;
    setState(() => _scrubbing = v);
  }

  /// EntryView에 넘길 항목(이름 순서 그대로, 그룹 없음).
  List<EntryItem> _entryItems() {
    final Map<String, AssetEntity> byId = <String, AssetEntity>{};
    final List<EntryItem> out = <EntryItem>[];
    for (int i = 0; i < widget.assets.length; i++) {
      final AssetEntity a = widget.assets[i];
      byId[a.id] = a;
      out.add(
        EntryItem(
          id: a.id,
          title: a.title ?? a.id,
          aspect: _assetAspect(a),
          showLabel: false,
          onTap: () {
            if (widget.selecting) {
              widget.onToggle(a);
            } else {
              widget.onOpen(a, i, widget.assets);
            }
          },
          onLongPress: () => widget.onLongPress(a),
        ),
      );
    }
    _assetById = byId;
    return out;
  }

  /// EntryView의 실제 배치를 재서 오프셋 인덱스를 채운다.
  void _captureMetrics({
    required List<EntryItem> items,
    required EntryViewMode mode,
    required Axis axis,
    required int columns,
    required StaggerKind kind,
    required Size viewportSize,
    required EdgeInsets scrollPadding,
  }) {
    _metrics = measureEntryViewScroll(
      items: items,
      mode: mode,
      columns: columns,
      staggerKind: kind,
      axis: axis,
      viewportSize: viewportSize,
      scrollPadding: scrollPadding,
      pendingCount: widget.pending,
      aspectTiles: SettingsStore.instance.galleryAspectTiles,
    );
    _maybeFocusOnAsset();
  }

  /// 주어진 오프셋이 놓인 항목 인덱스(눈금·라벨·점프용).
  int _indexForOffset(double off) {
    final List<EntryViewScrollPosition> positions =
        _metrics?.items ?? const <EntryViewScrollPosition>[];
    if (positions.isEmpty) return 0;
    int lo = 0;
    int hi = positions.length - 1;
    int idx = 0;
    while (lo <= hi) {
      final int mid = (lo + hi) >> 1;
      if (positions[mid].offset <= off) {
        idx = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return idx.clamp(0, _count - 1);
  }

  double _scrollOffsetForIndex(int index) {
    final List<EntryViewScrollPosition> positions =
        _metrics?.items ?? const <EntryViewScrollPosition>[];
    if (positions.isEmpty || _count == 0) return 0;
    return positions[index.clamp(0, positions.length - 1)].offset;
  }

  /// 확대 후 대상 사진이 보이도록 한 번만 스크롤한다.
  void _maybeFocusOnAsset() {
    final String? id = widget.focusAssetId;
    if (id == null) return;
    final int index = widget.assets.indexWhere((AssetEntity a) => a.id == id);
    final List<EntryViewScrollPosition> positions =
        _metrics?.items ?? const <EntryViewScrollPosition>[];
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      if (index >= 0 &&
          index < positions.length &&
          widget.controller.hasClients) {
        final double max = safeMaxScrollExtent(widget.controller);
        widget.controller.jumpTo(positions[index].offset.clamp(0.0, max));
      }
      widget.onFocusHandled();
    });
  }

  int _unitForSpan(double span) {
    if (span > 0.5) return 0;
    if (span > 0.15) return 1;
    return 2;
  }

  double get _maxScrollExtent =>
      widget.controller.hasClients ? safeMaxScrollExtent(widget.controller) : 0;

  double get _viewportExtent {
    if (!widget.controller.hasClients) return 0;
    final ScrollPosition position = widget.controller.position;
    return position.hasViewportDimension ? position.viewportDimension : 0;
  }

  double get _scrollFraction {
    final double max = _maxScrollExtent;
    if (max <= 0) return 0;
    return (widget.controller.offset / max).clamp(0.0, 1.0);
  }

  void _jumpToFraction(double fraction) {
    if (!widget.controller.hasClients) return;
    final double max = safeMaxScrollExtent(widget.controller);
    widget.controller.jumpTo((max * fraction).clamp(0.0, max));
  }

  double get _contentExtent =>
      _metrics?.contentExtent ?? (_maxScrollExtent + _viewportExtent);

  int _unitForScrollSpan(double span, double center) {
    final double contentExtent = _contentExtent;
    if (contentExtent <= 0 || _count <= 1) return 0;
    final double from = ((center - span / 2).clamp(0.0, 1.0)) * contentExtent;
    final double to = ((center + span / 2).clamp(0.0, 1.0)) * contentExtent;
    final int first = _indexForOffset(from);
    final int last = _indexForOffset(to);
    final double ratio =
        ((last - first).abs() + SettingsStore.instance.galleryColumns) / _count;
    return _unitForSpan(ratio);
  }

  String _labelFor(int i, int unit) {
    if (i < 0 || i >= _count) return '';
    final String name = _nameOf(i);
    if (name.isEmpty) return '#';
    switch (unit) {
      case 0:
        return choseongOf(name);
      case 1:
        return name.substring(0, 1);
      default:
        return name;
    }
  }

  List<ScrubberMark> _scrubberTicks(int unit, double from, double to) {
    final double contentExtent = _contentExtent;
    if (_count < 2 || contentExtent <= 0) return <ScrubberMark>[];
    final int first = _indexForOffset(from * contentExtent);
    final int last = _indexForOffset(to * contentExtent)
        .clamp(first, _count - 1);
    final int stride = ((last - first) / 64).ceil().clamp(1, _count);
    final List<ScrubberMark> marks = <ScrubberMark>[];
    String previous = _labelFor(first, unit);
    for (int i = first; i <= last; i += stride) {
      final String label = _labelFor(i, unit);
      if (i == first || unit == 2 || label != previous) {
        marks.add(
          ScrubberMark(_scrollOffsetForIndex(i) / contentExtent, label),
        );
      }
      previous = label;
    }
    return marks;
  }

  void _jumpToIndex(int i) {
    if (!widget.controller.hasClients) return;
    final int idx = i.clamp(0, _count - 1);
    final double off = _scrollOffsetForIndex(idx);
    widget.controller.jumpTo(
      off.clamp(0.0, safeMaxScrollExtent(widget.controller)),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.assets.isEmpty) {
      return Center(child: Text(tr('사진이 없습니다')));
    }
    final SettingsStore settings = SettingsStore.instance;
    final bool horizontal = settings.galleryAxis == GalleryAxis.horizontal;
    final Axis axis = horizontal ? Axis.horizontal : Axis.vertical;
    final EntryViewMode mode = settings.entryViewMode;
    final int columns = galleryColumnsFor(
      windowClassOf(MediaQuery.sizeOf(context).width),
      configured: settings.galleryColumns,
    );
    final StaggerKind kind = settings.entryStaggerKind;
    final EdgeInsets pad = widget.barPadding;
    final List<EntryItem> items = _entryItems();
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        _captureMetrics(
          items: items,
          mode: mode,
          axis: axis,
          columns: columns,
          kind: kind,
          viewportSize: constraints.biggest,
          scrollPadding: pad,
        );
        return Stack(
          children: <Widget>[
            RefreshIndicator(
              onRefresh: widget.onRefresh,
              child: EntryView(
                controller: widget.controller,
                items: items,
                mode: mode,
                columns: columns,
                axis: axis,
                staggerKind: kind,
                aspectTiles: settings.galleryAspectTiles,
                scrollPadding: pad,
                tileRadius: 0,
                scrollLocked: _scrubbing,
                pendingCount: widget.pending,
                labelFontScale: settings.galleryLabelFontScale,
                invertLabelOnBright: settings.invertLabelOnBright,
                thumbBuilder: (EntryItem item, double _) {
                  final AssetEntity asset = _assetById[item.id]!;
                  return AssetThumb(
                    asset: asset,
                    sort: settings.photoSort,
                    selecting: widget.selecting,
                    selected: widget.selectedIds.contains(asset.id),
                    showLabel: widget.showLabels,
                  );
                },
              ),
            ),
            scrubberHost(
              axis: axis,
              context: context,

              child: AnimatedBuilder(
                animation: widget.controller,
                builder: (BuildContext context, _) {
                  final double max = _maxScrollExtent;
                  final double viewport = _viewportExtent;
                  final int index = widget.controller.hasClients
                      ? _indexForOffset(widget.controller.offset)
                      : 0;
                  return GalleryScrubber(
                    axis: axis,
                    position: _scrollFraction,
                    minSpan: viewport + max > 0
                        ? (viewport / (viewport + max)).clamp(0.0, 1.0)
                        : 0.0,
                    unitLabels: <String>[tr('초성'), tr('첫글자'), tr('이름')],
                    unitForSpan: _unitForScrollSpan,
                    labelFor: (double fraction, int unit) => _labelFor(
                      _indexForOffset(
                        (fraction.clamp(0.0, 1.0) * _contentExtent).clamp(
                          0.0,
                          _contentExtent,
                        ),
                      ),
                      unit,
                    ),
                    ticksFor: _scrubberTicks,
                    onJump: _jumpToFraction,
                    onStep: (int direction) => _jumpToIndex(
                      (index + direction * columns).clamp(0, _count - 1),
                    ),
                    railScrollController: widget.controller,
                    // 스크러버를 잡는 동안 그리드 스크롤과 탭 스와이프를 함께 잠근다.
                    onSwipeBlock: _setScrubbing,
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
  String _timeText(double width) =>
      compactStamp(galleryDate(asset, sort), width);

  Widget _buildLabel(
    BuildContext context,
    bool isVideo,
    PhotoLabel mode, {
    bool bright = false,
  }) {
    final TextStyle style = TextStyle(
      color: bright ? Colors.black87 : Colors.white,
      fontSize: 9,
      fontWeight: FontWeight.w600,
      shadows: bright
          ? const <Shadow>[Shadow(blurRadius: 3, color: Colors.white70)]
          : const <Shadow>[Shadow(blurRadius: 3)],
    );
    if (isVideo) {
      return Text(
        formatDuration(asset.duration),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    if (mode == PhotoLabel.name) {
      // 이름은 앞부분이 우선이라 끝을 자른다.
      return Text(
        asset.title ?? asset.id,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        final double scale = MediaQuery.textScalerOf(context).scale(1);
        final double w = scale <= 0 ? c.maxWidth : c.maxWidth / scale;
        return Text(
          _timeText(w),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        );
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
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: ColoredBox(
        color: Theme.of(context).colorScheme.surface,
        child: Stack(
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
        ),
      ),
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
  late final List<AssetPathEntity> _albums =
      <AssetPathEntity>[
        ...widget.repo.albums.where((AssetPathEntity p) => !p.isAll),
      ]..sort(
        (AssetPathEntity a, AssetPathEntity b) =>
            a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );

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
                  Expanded(
                    child: Text(
                      tr('불러올 폴더 선택'),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    '${_selected.length}${tr('개 선택')}',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            ListTile(
              dense: true,
              leading: const Icon(Icons.all_inclusive),
              title: Text(tr('전체 사진')),
              subtitle: Text(tr('모든 폴더에서 불러오기')),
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
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(tr('앨범이 없습니다')),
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
                                builder:
                                    (
                                      BuildContext context,
                                      AsyncSnapshot<AssetEntity?> snap,
                                    ) {
                                      final AssetEntity? cover = snap.data;
                                      if (cover == null) {
                                        return const ColoredBox(
                                          color: Colors.black12,
                                          child: Icon(
                                            Icons.photo_library_rounded,
                                            size: 18,
                                          ),
                                        );
                                      }
                                      return AssetEntityImage(
                                        cover,
                                        isOriginal: false,
                                        thumbnailSize:
                                            const ThumbnailSize.square(120),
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
                            builder: (
                              BuildContext context,
                              AsyncSnapshot<int> snap,
                            ) => Text('${snap.data ?? 0}${tr('개')}'),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              IconButton(
                                tooltip: tr('이 폴더만 열기'),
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
                    child: Text(tr('취소')),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () =>
                        Navigator.of(context)
                            .pop(_AlbumPickerResult(_selected)),
                    child: Text(
                      _selected.isEmpty
                          ? tr('전체 불러오기')
                          : tr('선택한 폴더만 불러오기'),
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
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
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
            Text(
              tr('사진 접근 권한이 필요합니다'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              tr('기기 사진과 동영상을 표시하려면 권한을 허용해 주세요.'),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: limited ? onPickMore : onRetry,
              icon: const Icon(Icons.check),
              label: Text(limited ? tr('사진 더 선택') : tr('권한 허용')),
            ),
          ],
        ),
      ),
    );
  }
}

void _toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

/// 툴바 '더보기' 메뉴 항목.
class _GalleryTool {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _GalleryTool(this.icon, this.label, this.onTap);
}
