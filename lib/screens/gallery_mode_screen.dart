import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../data/app_text.dart';
import '../data/apk_icon.dart';
import '../data/thumb_disk_cache.dart';
import '../data/thumb_downscale.dart';
import '../data/aspect_store.dart';
import '../data/cover_cache.dart';
import '../data/external_open.dart';
import '../data/favorites_store.dart';
import '../data/file_kinds.dart';
import '../data/file_times.dart';
import '../data/folder_prefs_store.dart';
import '../data/gdrive_signin.dart';
import '../data/image_size_probe.dart';
import '../data/local_fs.dart';
import '../data/path_utils.dart';
import '../data/platform_kind.dart';
import '../data/local_sort.dart';

import 'package:share_plus/share_plus.dart';

import '../data/net_fs_source.dart';
import '../data/settings_store.dart';
import '../data/text_preview.dart';
import '../data/thumb_cache.dart';
import '../widgets.dart' show ScrollChromeController;
import '../widgets/breakpoints.dart';
import '../widgets/shortcut_settings_dialog.dart';
import '../widgets/chrome_insets.dart';
import '../widgets/entry_chrome.dart';
import '../widgets/entry_view.dart';
import '../widgets/shell_insets.dart';
import '../widgets/gallery_scrubber.dart';
import '../widgets/tab_stack.dart';
import 'book_gallery_screen.dart';
import 'reading_mode_screen.dart';

/// 갤러리모드가 그리는 항목 하나(폴더 또는 파일).
class GalleryEntry {
  final String name;

  /// 절대 경로(direct) 또는 SAF 문서 id(saf).
  final String path;
  final bool isDir;
  final int size;
  final int mtimeMs;

  const GalleryEntry({
    required this.name,
    required this.path,
    required this.isDir,
    this.size = 0,
    this.mtimeMs = 0,
  });

  FileKind get kind => fileKindOf(name, isDir: isDir);

  static GalleryEntry fromLocal(LocalEntry e) => GalleryEntry(
    name: e.name,
    path: e.id,
    isDir: e.isDir,
    size: e.size,
    mtimeMs: e.mtimeMs ?? 0,
  );
}

class _ScrubberEntry {
  final GalleryEntry entry;
  final double offset;

  const _ScrubberEntry(this.entry, this.offset);
}

/// 탐색기 탭의 기본 화면. 로컬 저장소를 그리드로 보여주고 폴더를 타고 들어간다.
/// 지금 화면에서 '원본 비율 타일'이 켜진 것으로 보이는가.
///
/// 설정이 null(자동)이면 보기 방식 기본값을 따른다(grid만 정사각).
bool _aspectTilesOn(SettingsStore s) =>
    s.galleryAspectTiles ?? (s.entryViewMode != EntryViewMode.grid);

class GalleryModeScreen extends StatefulWidget {
  /// 스크롤 방향에 따라 상단 크롬을 감추는 공용 컨트롤러.
  final ScrollChromeController chrome;

  /// 처음 열 위치(절대 경로 또는 SAF root id). null이면 저장소 루트.
  final String? startPath;

  /// 소스 오버라이드(네트워크 등). 주면 설정 대신 이 소스를 쓴다.
  final LocalFsSource? source;

  /// 미디어(사진·동영상)만 보여줄지.
  ///
  /// 사진 앨범/라이브러리에서 폴더를 열 때처럼, 폴더는 남기고 그 밖의 파일
  /// (책·텍스트·기타)은 목록에서 숨긴다.
  final bool mediaOnly;

  /// 열자마자 보이게 할 항목의 경로(즐겨찾기의 '그 위치 열기'용).
  ///
  /// 타일이 화면에 지어진 경우에만 그 타일로 스크롤한다. 폴더가 커서 화면
  /// 밖 멀리 있는 항목이면(지연 생성이라 아직 위젯이 없으면) 스크롤하지
  /// 못한다 — 그때는 그냥 폴더 첫 화면을 보여준다.
  final String? highlightPath;

  /// 테스트/외부 연결용 오버라이드(기본 구현을 대체).
  final void Function(
    BuildContext context,
    List<GalleryEntry> scope,
    int index,
  )?
  onOpenItem;

  final Future<void> Function(BuildContext context, GalleryEntry entry)?
  onOpenOther;

  const GalleryModeScreen({
    super.key,
    required this.chrome,
    this.startPath,
    this.source,
    this.mediaOnly = false,
    this.highlightPath,
    this.onOpenItem,
    this.onOpenOther,
  });

  @override
  State<GalleryModeScreen> createState() => _GalleryModeScreenState();
}

class _GalleryModeScreenState extends State<GalleryModeScreen>
    with ChromeInsetHost<GalleryModeScreen> {
  LocalFsSource? _source;

  /// 루트부터 현재 폴더까지의 방문 기록(0 = 루트).
  final List<GalleryEntry> _navStack = <GalleryEntry>[];
  int _navIndex = 0;

  List<GalleryEntry> _entries = <GalleryEntry>[];
  bool _loading = false;
  String? _error;

  /// 늦게 도착한 목록 응답이 현재 폴더를 덮어쓰지 않게 하는 요청 토큰.
  int _loadToken = 0;

  bool _searching = false;
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  LocalSortBy _sortBy = LocalSortBy.name;
  bool _sortAsc = true;

  /// 정렬을 바꿨을 때 잠깐 떴다 사라지는 폴더 기억 안내 바.
  bool _folderPrefBarVisible = false;
  String _folderPrefBarLabel = '';
  Timer? _folderPrefBarTimer;

  /// 경로별 생성 시각(ms) 캐시. 네이티브 조회가 없으면 비어 있다.
  final Map<String, int> _createdMs = <String, int>{};

  /// 경로별 사진 세로/가로 비(헤더만 읽어 채운다).
  final Map<String, double> _aspects = <String, double>{};

  bool _setupBusy = false;

  // --- 선택 ---------------------------------------------------------------

  /// 타일을 꾹 눌러 들어간 선택모드인지.
  bool _selecting = false;
  final Set<String> _selected = <String>{};

  /// 항목 id → 타일 키(드래그 히트테스트·특정 항목으로 스크롤에 쓴다).
  final Map<String, GlobalKey> _tileKeys = <String, GlobalKey>{};

  /// 선택모드에서 1.7초 넘게 누른 뒤 움직여 연속선택 중인지.
  bool _dragSelecting = false;
  Timer? _holdTimer;
  int? _holdPointer;
  Offset _holdStart = Offset.zero;

  /// 이 포인터가 아직 '탭'으로 남아 있는가(슬롭 이상 움직이면 아니다).
  bool _tapCandidate = false;

  /// 연속선택을 시작할 때 찍어 둔 타일 사각형(화면 좌표).
  List<_TileRect> _dragRects = <_TileRect>[];

  /// 직전에 지나간 위치(빠른 드래그에서 건너뛴 타일을 메우는 데 쓴다).
  Offset? _dragLast;

  // --- 스크러버 -----------------------------------------------------------

  double get _scrollMax {
    if (!_scroll.hasClients || !_scroll.position.hasContentDimensions) return 0;
    final double m = _scroll.position.maxScrollExtent;
    return (m.isFinite && m > 0) ? m : 0;
  }

  double get _scrollFraction {
    final double max = _scrollMax;
    if (max <= 0) return 0;
    return (_scroll.offset / max).clamp(0.0, 1.0);
  }

  double get _scrollViewSpan {
    if (!_scroll.hasClients) return 1;
    final ScrollPosition p = _scroll.position;
    if (!p.hasViewportDimension ||
        !p.hasContentDimensions ||
        p.maxScrollExtent <= 0) {
      return 1;
    }
    return (p.viewportDimension / (p.viewportDimension + p.maxScrollExtent))
        .clamp(0.000001, 1.0);
  }

  /// 스크러버 단위(현재 정렬 기준에 맞춘다).
  List<String> get _scrubUnits => switch (_sortBy) {
    LocalSortBy.date => <String>[tr('연'), tr('월'), tr('일')],
    LocalSortBy.created => <String>[tr('연'), tr('월'), tr('일')],
    LocalSortBy.size => <String>[tr('크기')],
    LocalSortBy.type => <String>[tr('형식')],
    LocalSortBy.name => <String>[tr('이름')],
  };

  int _unitForSpan(double span, double center) {
    if (_sortBy != LocalSortBy.date && _sortBy != LocalSortBy.created) return 0;
    final double half = span / 2;
    final GalleryEntry? first = _entryAtFraction(
      (center - half).clamp(0.0, 1.0),
    );
    final GalleryEntry? last = _entryAtFraction(
      (center + half).clamp(0.0, 1.0),
    );
    if (first == null || last == null) return 0;
    final DateTime a = DateTime.fromMillisecondsSinceEpoch(first.mtimeMs);
    final DateTime b = DateTime.fromMillisecondsSinceEpoch(last.mtimeMs);
    final int days = a.difference(b).inDays.abs();
    return days >= 365 ? 0 : (days >= 60 ? 1 : 2);
  }

  GalleryEntry? _entryAtFraction(double fraction) {
    final EntryViewScrollMetrics? index = _entryScrollMetrics;
    final List<_ScrubberEntry> ordered = _scrubberEntries;
    if (index == null || index.contentExtent <= 0 || ordered.isEmpty) {
      return null;
    }
    final double value = fraction.isFinite ? fraction.clamp(0.0, 1.0) : 0.0;
    final double target = value * index.contentExtent;
    int low = 0;
    int high = ordered.length;
    while (low < high) {
      final int mid = (low + high) >> 1;
      if (ordered[mid].offset < target) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    if (low == 0) return ordered.first.entry;
    if (low == ordered.length) return ordered.last.entry;
    final _ScrubberEntry before = ordered[low - 1];
    final _ScrubberEntry after = ordered[low];
    return target - before.offset <= after.offset - target
        ? before.entry
        : after.entry;
  }

  /// 정렬 기준에 맞는 시각(수정/생성).
  int _dateMsOf(GalleryEntry entry) => _sortBy == LocalSortBy.created
      ? (_createdMs[entry.path] ?? entry.mtimeMs)
      : entry.mtimeMs;

  String _tickKey(GalleryEntry entry, int unit) {
    final DateTime date = DateTime.fromMillisecondsSinceEpoch(_dateMsOf(entry));
    final IndexUnit dateUnit =
        IndexUnit.values[unit.clamp(0, IndexUnit.values.length - 1)];
    return switch (_sortBy) {
      LocalSortBy.date => switch (dateUnit) {
        IndexUnit.year => '${date.year}',
        IndexUnit.month => '${date.year}.${date.month}',
        IndexUnit.day => '${date.month}/${date.day}',
      },
      LocalSortBy.created => switch (dateUnit) {
        IndexUnit.year => '${date.year}',
        IndexUnit.month => '${date.year}.${date.month}',
        IndexUnit.day => '${date.month}/${date.day}',
      },
      LocalSortBy.size => _fmtSize(entry.size),
      LocalSortBy.type => fileExtLabel(entry.name),
      LocalSortBy.name =>
        entry.name.isEmpty ? '' : entry.name.substring(0, 1).toUpperCase(),
    };
  }

  String _scrubLabel(double contentFraction, int unit) {
    final GalleryEntry? entry = _entryAtFraction(contentFraction);
    if (entry == null) return '';
    final DateTime date = DateTime.fromMillisecondsSinceEpoch(_dateMsOf(entry));
    final IndexUnit dateUnit =
        IndexUnit.values[unit.clamp(0, IndexUnit.values.length - 1)];
    return switch (_sortBy) {
      LocalSortBy.date => switch (dateUnit) {
        IndexUnit.year => tr('{n}년').replaceAll('{n}', '${date.year}'),
        IndexUnit.month => '${date.year}.${date.month}',
        IndexUnit.day => '${date.month}/${date.day} · ${entry.name}',
      },
      LocalSortBy.created => switch (dateUnit) {
        IndexUnit.year => tr('{n}년').replaceAll('{n}', '${date.year}'),
        IndexUnit.month => '${date.year}.${date.month}',
        IndexUnit.day => '${date.month}/${date.day} · ${entry.name}',
      },
      LocalSortBy.size => '${_fmtSize(entry.size)} · ${entry.name}',
      LocalSortBy.type => '${fileExtLabel(entry.name)} · ${entry.name}',
      LocalSortBy.name => entry.name,
    };
  }

  /// 실제 화면 배치 오프셋을 사용해 보이는 범위의 눈금만 만든다.
  List<ScrubberMark> _scrubTicks(int unit, double from, double to) {
    final EntryViewScrollMetrics? index = _entryScrollMetrics;
    final List<_ScrubberEntry> ordered = _scrubberEntries;
    if (index == null || index.contentExtent <= 0 || ordered.length < 2) {
      return const <ScrubberMark>[];
    }
    final double start = from.clamp(0.0, 1.0) * index.contentExtent;
    final double end = to.clamp(0.0, 1.0) * index.contentExtent;
    int low = 0;
    int high = ordered.length;
    while (low < high) {
      final int mid = (low + high) >> 1;
      if (ordered[mid].offset < start) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    final int first = low;
    high = ordered.length;
    while (low < high) {
      final int mid = (low + high) >> 1;
      if (ordered[mid].offset <= end) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    final int afterLast = low;
    if (first >= afterLast) return const <ScrubberMark>[];

    final int stride = ((afterLast - first) / 72).ceil().clamp(1, 1 << 30);
    String previous = first > 0 ? _tickKey(ordered[first - 1].entry, unit) : '';
    final List<ScrubberMark> marks = <ScrubberMark>[];
    for (int i = first; i < afterLast; i += stride) {
      final _ScrubberEntry value = ordered[i];
      final String key = _tickKey(value.entry, unit);
      if (key == previous) continue;
      previous = key;
      marks.add(
        ScrubberMark((value.offset / index.contentExtent).clamp(0.0, 1.0), key),
      );
    }
    return marks;
  }

  void _captureScrubberIndex({
    required List<GalleryEntry> entries,
    required List<EntryItem> items,
    required EntryViewMode mode,
    required int columns,
    required StaggerKind staggerKind,
    required Axis axis,
    required Size viewportSize,
    required EdgeInsets scrollPadding,
  }) {
    final EntryViewScrollMetrics metrics = measureEntryViewScroll(
      items: items,
      mode: mode,
      columns: columns,
      staggerKind: staggerKind,
      axis: axis,
      viewportSize: viewportSize,
      scrollPadding: scrollPadding,
      aspectTiles: SettingsStore.instance.galleryAspectTiles,
    );
    final Map<String, GalleryEntry> byId = <String, GalleryEntry>{
      for (final GalleryEntry entry in entries) entry.path: entry,
    };
    _entryScrollMetrics = metrics;
    _scrubberEntries =
        <_ScrubberEntry>[
          for (final EntryViewScrollPosition position in metrics.items)
            if (byId[position.id] != null)
              _ScrubberEntry(byId[position.id]!, position.offset),
        ]..sort((_ScrubberEntry a, _ScrubberEntry b) {
          final int offsetOrder = a.offset.compareTo(b.offset);
          return offsetOrder != 0
              ? offsetOrder
              : a.entry.name.compareTo(b.entry.name);
        });
  }

  void _jumpToFraction(double f) {
    final double max = _scrollMax;
    if (max <= 0) return;
    _scroll.jumpTo((f * max).clamp(0.0, max));
  }

  void _stepScreen(int direction) {
    if (!_scroll.hasClients ||
        !_scroll.position.hasViewportDimension ||
        !_scroll.position.hasContentDimensions) {
      return;
    }
    final double max = _scrollMax;
    if (max <= 0) return;
    final double step = _scroll.position.viewportDimension * 0.9;
    _scroll.jumpTo((_scroll.offset + direction * step).clamp(0.0, max));
  }

  /// [GalleryModeScreen.highlightPath] 스크롤 시도(프레임/점프) 상한.
  int _highlightFrames = 0;
  int _highlightJumps = 0;

  /// 목록 스크롤(특정 항목으로 이동할 때 쓴다).
  final ScrollController _scroll = ScrollController();

  /// 스크롤할 내용이 있는가(스크러버 표시 여부).
  bool _canScrub = false;

  /// 스크러버를 잡고 있는 동안인가(그리드 스크롤 잠금 + 비율 반영 보류).
  bool _scrubbing = false;

  /// 훑는 동안 레이아웃이 쓰는 비율 스냅샷.
  ///
  /// 훑는 중에는 새로 잰 비율을 레이아웃에 쓰지 않는다(항목 높이가 바뀌면
  /// 같은 픽셀이 다른 항목을 가리켜 화면이 위아래로 진동한다).
  Map<String, double>? _frozenAspects;

  /// 바 자동 표시를 이미 했는가(폴더마다 한 번만).
  bool _autoShownChrome = false;

  /// 툴바 버튼(아이콘만, 간격은 좁게).
  Widget _toolIcon({
    required String label,
    required IconData icon,
    required VoidCallback? onPressed,
    String? tooltip,
  }) {
    return IconButton(
      tooltip: tooltip ?? label,
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      icon: Icon(icon, size: 22),
    );
  }

  EntryViewScrollMetrics? _entryScrollMetrics;
  List<_ScrubberEntry> _scrubberEntries = <_ScrubberEntry>[];
  bool _scrubberSyncQueued = false;

  /// 비율 하나를 반영한다(훑는 중이면 미뤘다가 손을 뗄 때 한 번에).
  void _applyAspect(String key, double value) {
    _aspects[key] = value;
    _refreshAspects();
  }

  /// 비율 변화를 화면에 반영한다. 스크러버로 훑는 중에는 미룬다.
  void _refreshAspects() {
    if (_scrubbing) {
      return;
    }
    if (!mounted) return;
    setState(() {});
  }

  /// 스크러버를 잡는 동안 탭 스와이프와 그리드 스크롤을 잠그고,
  /// 비율(항목 높이)을 새로 반영하지 않아 레이아웃을 고정한다.
  ///
  /// 훑는 도중 높이가 바뀌면 같은 픽셀이 다른 항목을 가리켜 화면이 A/B로
  /// 번쩍이며 번갈아 보인다(깜빡임). 손을 떼면 한 번에 반영한다.
  void _setScrubbing(bool v) {
    widget.chrome.setSwipeBlocked(v);
    if (_scrubbing == v) return;
    setState(() {
      _scrubbing = v;
      if (v) {
        // 지금 화면에 쓰인 비율을 그대로 얼려 둔다.
        _frozenAspects = Map<String, double>.of(_aspects);
      } else {
        _frozenAspects = null;
        _scanEmptyFolders();
        _queueScrubberSync();
      }
    });
  }

  void _queueScrubberSync() {
    // 훑는 동안에는 스크롤 알림으로 상태를 바꾸지 않는다.
    // (스크러버 점프와 다른 갱신이 섞이면 화면이 다른 위치로 번갈아 보인다.)
    if (_scrubbing) return;
    if (_scrubberSyncQueued) return;
    _scrubberSyncQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      _scrubberSyncQueued = false;
      if (!mounted) return;
      final bool can =
          _scroll.hasClients &&
          _scroll.position.hasContentDimensions &&
          _scroll.position.maxScrollExtent > 1;
      if (can != _canScrub) setState(() => _canScrub = can);
    });
  }

  final Map<String, Future<String?>> _localPaths = <String, Future<String?>>{};

  /// 원격 썸네일(경로|목표 크기)별 요청. 진행 중/완료 결과를 공유한다.
  final Map<String, Future<String?>> _remoteThumbs =
      <String, Future<String?>>{};
  final Map<String, Future<String?>> _covers = <String, Future<String?>>{};
  final Map<String, Future<TextPreviewData?>> _texts =
      <String, Future<TextPreviewData?>>{};
  final Map<String, Future<String?>> _folderCovers =
      <String, Future<String?>>{};

  TabStack? _tabStack;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_queueScrubberSync);
    _restoreSource();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final TabStack? stack = TabStackScope.maybeOf(context);
    if (!identical(stack, _tabStack)) {
      if (_tabStack?.interceptBack == _interceptBack) {
        _tabStack!.interceptBack = null;
      }
      if (_tabStack?.interceptForward == _interceptForward) {
        _tabStack!.interceptForward = null;
      }
      if (_tabStack?.rootBack == _interceptBack) {
        _tabStack!.rootBack = null;
      }
      _tabStack = stack;
      stack?.interceptBack = _interceptBack;
      // 하드웨어 앞으로가기도 내부 폴더 스택을 먼저 되돌린다.
      stack?.interceptForward = _interceptForward;
      // 탭 루트에서도 폴더 상위로 갈 수 있게 별도 훅을 남겨 둔다.
      stack?.rootBack = _interceptBack;
    } else if (stack != null && stack.rootBack == null) {
      // 다른 화면이 훅을 비웠다면 되살린다.
      stack.rootBack = _interceptBack;
    }
  }

  @override
  void dispose() {
    if (_tabStack?.interceptBack == _interceptBack) {
      _tabStack!.interceptBack = null;
    }
    if (_tabStack?.interceptForward == _interceptForward) {
      _tabStack!.interceptForward = null;
    }
    if (_tabStack?.rootBack == _interceptBack) {
      _tabStack!.rootBack = null;
    }
    _scroll.removeListener(_queueScrubberSync);
    // 동시 요청 수는 화면을 벗어나면 기본값으로 되돌린다.
    ImageSizeProbe.instance.maxConcurrent = 4;
    final LocalFsSource? src = _source;
    if (src is NetFsSource) src.dispose();
    _holdTimer?.cancel();
    _folderPrefBarTimer?.cancel();
    _searchCtrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// 안드로이드 뒤로가기를 먼저 가로채 내부 폴더 스택을 되돌린다.
  ///
  /// 선택모드일 때는 폴더를 옮기기 전에 선택을 먼저 푼다.
  bool _interceptBack() {
    if (_selecting) {
      _exitSelect();
      return true;
    }
    return _back();
  }

  /// 하드웨어 앞으로가기를 가로채 내부 폴더 스택을 앞으로 되돌린다.
  bool _interceptForward() {
    if (!_canForward) return false;
    _forward();
    return true;
  }

  // --- 소스 ---------------------------------------------------------------

  LocalFsSource? _resolveSource() {
    final LocalFsSource? injected = widget.source;
    if (injected != null) return injected;
    // iOS에는 전체 파일 접근/SAF가 없다. 앱 문서 폴더만 로컬로 쓴다.
    if (isIOS) return DirectFsSource();
    final SettingsStore s = SettingsStore.instance;
    if (s.fsMode == 'saf' && s.safUri.isNotEmpty) {
      return SafFsSource(
        s.safUri,
        s.safName.isEmpty ? tr('SAF 폴더') : s.safName,
      );
    }
    if (s.fsMode == 'direct') return DirectFsSource();
    return null;
  }

  void _restoreSource() {
    final LocalFsSource? src = _resolveSource();
    _source = src;
    // 소스가 바뀌면 이전 목록의 선택은 의미가 없다.
    _selecting = false;
    _selected.clear();
    _dragSelecting = false;
    _dragRects = <_TileRect>[];
    if (src == null) {
      _navStack.clear();
      _entries = <GalleryEntry>[];
      return;
    }
    final GalleryEntry root = GalleryEntry(
      name: _rootName(src),
      path: widget.startPath == null || widget.startPath!.isEmpty
          ? _defaultRootId(src)
          : widget.startPath!,
      isDir: true,
    );
    _navStack
      ..clear()
      ..add(root);
    _navIndex = 0;
    _entries = <GalleryEntry>[];
    _load();
  }

  String _defaultRootId(LocalFsSource src) {
    if (src is SafFsSource) return src.rootUri;
    if (src is DirectFsSource) return DirectFsSource.root;
    // 네트워크는 ''(SMB 공유 루트 / FTP '/')부터 시작한다.
    return '';
  }

  String _rootName(LocalFsSource src) {
    final String? sp = widget.startPath;
    if (sp == null || sp.isEmpty) return src.rootLabel;
    if (src.kind == 'saf') return src.rootLabel;
    final List<String> parts = sp
        .replaceAll('\\', '/')
        .split('/')
        .where((String p) => p.isNotEmpty)
        .toList(growable: false);
    return parts.isEmpty ? src.rootLabel : parts.last;
  }

  GalleryEntry get _current => _navStack[_navIndex];

  /// 현재 소스의 네트워크 서버 id(로컬이면 null).
  String? get _serverId {
    final LocalFsSource? src = _source;
    return src is NetFsSource ? src.server.id : null;
  }

  /// 현재 폴더를 소스별로 구분하는 저장 키.
  String get _scopeKey => folderScopeKey(
    _source,
    _navStack.isEmpty ? '' : _current.path,
    serverId: _serverId,
  );

  /// 정렬 기준의 표시 이름.
  String _sortLabel(LocalSortBy by) => switch (by) {
    LocalSortBy.name => tr('이름'),
    LocalSortBy.size => tr('크기'),
    LocalSortBy.type => tr('종류'),
    LocalSortBy.date => tr('수정된 날짜'),
    LocalSortBy.created => tr('생성된 날짜'),
  };

  /// 정렬 팝업 값 → 정렬 기준.
  LocalSortBy _sortByForValue(String v) => switch (v) {
    'size' => LocalSortBy.size,
    'type' => LocalSortBy.type,
    'date' => LocalSortBy.date,
    'created' => LocalSortBy.created,
    _ => LocalSortBy.name,
  };

  /// 정렬을 바꾸고 현재 폴더 기록으로 남긴다.
  void _setSort({LocalSortBy? by, bool? asc}) {
    setState(() {
      if (by != null) _sortBy = by;
      if (asc != null) _sortAsc = asc;
    });
    _rememberSortForFolder();
  }

  /// 현재 정렬을 이 폴더의 기록으로 남긴다.
  ///
  /// 전역 기본값과 같아지면 불필요한 기록을 지운다.
  void _rememberSortForFolder() {
    final FolderPrefsStore store = FolderPrefsStore.instance;
    final String key = _scopeKey;
    final SettingsStore s = SettingsStore.instance;
    if (_sortBy == store.globalSortBy && _sortAsc == store.globalSortAsc) {
      store.remove(key);
    } else {
      store.put(
        key,
        FolderPrefs(
          by: _sortBy,
          asc: _sortAsc,
          mode: s.entryViewMode,
          kind: s.entryStaggerKind,
          cols: s.entryColumns,
        ),
      );
    }
    _showFolderPrefBar(_sortLabel(_sortBy));
  }

  /// 폴더를 열 때 저장된 보기 방식을 앱 설정에 반영한다.
  void _applyFolderViewPrefs(FolderPrefs pref) {
    final SettingsStore s = SettingsStore.instance;
    // 엇갈림 종류를 먼저 넣어야(강제 staggered) 마지막 모드 지정이 이긴다.
    s.setEntryStaggerKind(pref.kind);
    s.setEntryViewMode(pref.mode);
    s.setEntryColumns(pref.cols);
  }

  /// 보기 방식/열 수가 바뀌면 그 폴더의 기록이 있을 때만 갱신한다.
  void _syncFolderViewPrefs() {
    if (_navStack.isEmpty) return;
    final FolderPrefsStore store = FolderPrefsStore.instance;
    final String key = _scopeKey;
    final FolderPrefs? existing = store.get(key);
    if (existing == null) return;
    final SettingsStore s = SettingsStore.instance;
    store.put(
      key,
      existing.copyWith(
        mode: s.entryViewMode,
        kind: s.entryStaggerKind,
        cols: s.entryColumns,
      ),
    );
  }

  /// 잠깐 뜨는 폴더 기억 안내 바를 보여 준다(5초 뒤 자동으로 닫힌다).
  void _showFolderPrefBar(String label) {
    _folderPrefBarTimer?.cancel();
    setState(() {
      _folderPrefBarVisible = true;
      _folderPrefBarLabel = label;
    });
    _folderPrefBarTimer = Timer(const Duration(seconds: 5), () {
      if (!mounted) return;
      setState(() => _folderPrefBarVisible = false);
    });
  }

  /// 안내 바를 닫는다.
  void _hideFolderPrefBar() {
    _folderPrefBarTimer?.cancel();
    _folderPrefBarTimer = null;
    if (!_folderPrefBarVisible) return;
    setState(() => _folderPrefBarVisible = false);
  }

  /// 지금 정렬을 전역 기본값으로 지정하고 폴더 기록을 지운다.
  void _makeGlobalSort() {
    FolderPrefsStore.instance.setGlobalSort(_sortBy, _sortAsc);
    FolderPrefsStore.instance.remove(_scopeKey);
    _hideFolderPrefBar();
    _toast(tr('전역 기본 정렬로 지정했습니다'));
  }

  /// 폴더를 옮길 때마다 마지막 위치를 저장한다(탐색기의 '마지막 위치' 모드용).
  ///
  /// 네트워크 소스는 로컬 루트 id로 다시 열 수 없으므로 저장하지 않는다.
  void _rememberLocation() {
    if (_navStack.isEmpty) return;
    if (_source?.kind == 'net') return;
    SettingsStore.instance.setExplorerLastView(
      ids: <String>[for (final GalleryEntry e in _navStack) e.path],
      names: <String>[for (final GalleryEntry e in _navStack) e.name],
      rootId: _navStack.first.path,
      scroll: 0,
    );
  }

  Future<void> _load() async {
    _autoShownChrome = false;
    _canScrub = false;
    final LocalFsSource? src = _source;
    if (src == null) return;
    final int token = ++_loadToken;
    _rememberLocation();
    _highlightFrames = 0;
    _highlightJumps = 0;
    _hideFolderPrefBar();
    // 폴더 기록이 있으면 그 정렬/보기 방식을, 없으면 전역 기본 정렬을 쓴다.
    final FolderPrefsStore folderStore = FolderPrefsStore.instance;
    final FolderPrefs? pref = folderStore.get(_scopeKey);
    setState(() {
      _loading = true;
      _error = null;
      if (pref != null) {
        _sortBy = pref.by;
        _sortAsc = pref.asc;
      } else {
        _sortBy = folderStore.globalSortBy;
        _sortAsc = folderStore.globalSortAsc;
      }
    });
    if (pref != null) _applyFolderViewPrefs(pref);
    final String path = _current.path;
    try {
      final List<LocalEntry> list = await src.list(path);
      if (!mounted || token != _loadToken) return;
      setState(() {
        _entries = <GalleryEntry>[
          for (final LocalEntry e in list)
            if (!e.name.startsWith('.')) GalleryEntry.fromLocal(e),
        ];
        _loading = false;
      });
      _queueScrubberSync();
      // 자세히 보기에서 생성 시각을 보여주기 위해 미리 받아 둔다(실패는 무시).
      _loadCreatedTimes();
      // 스태거드 배치용 사진 비율도 백그라운드로 채운다.
      _probeAspects();
      // 미디어가 없는 폴더는 목록에서 감춘다(확인되는 대로 사라진다).
      _scanEmptyFolders();
      // 네트워크는 RTT가 커서 동시 요청 수를 설정값으로 올린다.
      _applyConcurrency();
      // 즐겨찾기에서 넘어온 항목이 보이게 스크롤한다(타일이 지어진 뒤).
      if (widget.highlightPath != null) _scrollToHighlight();
    } catch (e) {
      if (!mounted || token != _loadToken) return;
      setState(() {
        _entries = <GalleryEntry>[];
        // 원인을 삼키지 않는다 — 인증 만료는 다시 연결을 안내하고, 나머지는
        // 원문을 함께 보여 준다.
        _error = e is GDriveTokenExpiredException
            ? tr('Google Drive 인증이 만료되었습니다. 설정에서 다시 연결하세요')
            : '${tr('폴더를 열 수 없습니다')}: $e';
        _loading = false;
      });
    }
  }

  /// 자세히 보기용 생성 시각을 네이티브에서 받아 캐시한다(없으면 그대로 둔다).
  ///
  /// SAF(content://) 처럼 파일 경로가 아닌 항목은 값이 비어 나온다.
  /// 네트워크(원격 id)는 네이티브 파일이 아니므로 조회하지 않는다(낭비 방지).
  Future<void> _loadCreatedTimes() async {
    if (_source?.kind == 'net') return;
    final List<String> paths = <String>[
      for (final GalleryEntry e in _entries) e.path,
    ];
    if (paths.isEmpty) return;
    final List<FileTimes> times = await readFileTimes(paths);
    if (!mounted || times.length != paths.length) return;
    bool changed = false;
    for (int i = 0; i < paths.length; i++) {
      final int? created = times[i].createdMs;
      if (created != null && created > 0 && _createdMs[paths[i]] != created) {
        _createdMs[paths[i]] = created;
        changed = true;
      }
    }
    if (changed) setState(() {});
  }

  Future<void> _pickSafFolder() async {
    if (_setupBusy) return;
    setState(() => _setupBusy = true);
    try {
      final LocalEntry? result = await SafFsSource.open();
      if (result == null) return;
      SettingsStore.instance.setFsSource(
        'saf',
        uri: result.id,
        name: result.name,
      );
      if (!mounted) return;
      setState(_restoreSource);
    } finally {
      if (mounted) setState(() => _setupBusy = false);
    }
  }

  Future<void> _enableDirect() async {
    if (_setupBusy) return;
    setState(() => _setupBusy = true);
    try {
      final bool granted = await DirectFsSource.requestAccess();
      if (!granted) {
        if (mounted) _toast(tr('전체 파일 접근이 허용되지 않았습니다'));
        return;
      }
      SettingsStore.instance.setFsSource('direct');
      if (!mounted) return;
      setState(_restoreSource);
    } finally {
      if (mounted) setState(() => _setupBusy = false);
    }
  }

  // --- 미디어 없는 폴더 숨기기(미디어 전용 탐색기) ------------------------

  /// 폴더 경로 -> 그 안에 미디어(사진/동영상)가 있는가.
  final Map<String, bool> _hasMedia = <String, bool>{};

  /// 확인 중인 폴더(중복 스캔 방지).
  final Set<String> _mediaScanning = <String>{};

  /// 미디어가 하나도 없는 폴더는 감춘다(미디어 전용 모드에서만).
  bool _folderHidden(GalleryEntry e) =>
      widget.mediaOnly && e.isDir && _hasMedia[e.path] == false;

  /// 목록에 보이는 폴더들을 확인해 둔다(없으면 그때 목록에서 사라진다).
  void _scanEmptyFolders() {
    if (!widget.mediaOnly) return;
    // 훑는 중에는 목록을 바꾸지 않는다(항목이 사라지면 위치가 튄다).
    if (_scrubbing) return;
    // 네트워크는 미디어 전용 모드를 쓰지 않는다. 폴더마다 원격 조회가 필요해
    // 폴더 미리보기로 들어와도 확인하지 않는다.
    if (_source?.kind == 'net') return;
    final List<String> dirs = <String>[
      for (final GalleryEntry e in _entries)
        if (e.isDir) e.path,
    ];
    if (dirs.isEmpty) return;
    unawaited(() async {
      bool changed = false;
      for (final String dir in dirs) {
        if (!mounted) return;
        if (_hasMedia.containsKey(dir) || !_mediaScanning.add(dir)) continue;
        final bool has = await _dirHasMedia(dir);
        _mediaScanning.remove(dir);
        if (!mounted) return;
        if (_hasMedia[dir] != has) {
          _hasMedia[dir] = has;
          changed = true;
        }
      }
      if (changed && mounted) setState(() {});
    }());
  }

  /// [dir] 안(하위 포함, 깊이 제한)에 사진/동영상이 있는가.
  Future<bool> _dirHasMedia(
    String dir, {
    int depth = 3,
    int budget = 300,
  }) async {
    final LocalFsSource? src = _source;
    if (src == null || dir.isEmpty) return false;
    final List<String> stack = <String>[dir];
    int seen = 0;
    int levels = 0;
    while (stack.isNotEmpty && seen < budget) {
      final List<String> next = <String>[];
      for (final String d in stack) {
        if (seen >= budget) break;
        List<LocalEntry> list;
        try {
          list = await src.list(d);
        } catch (_) {
          continue;
        }
        for (final LocalEntry x in list) {
          seen++;
          if (x.isDir) {
            next.add(x.id);
          } else if (fileKindOf(x.name) == FileKind.image ||
              fileKindOf(x.name) == FileKind.video) {
            return true;
          }
        }
      }
      levels++;
      if (levels >= depth) break;
      stack
        ..clear()
        ..addAll(next);
    }
    return false;
  }

  // --- 정렬/필터 -----------------------------------------------------------

  /// 현재 폴더에서 이름 필터를 적용하고 정렬한, 화면에 실제로 그릴 목록.
  List<GalleryEntry> get _visibleEntries {
    final bool split = SettingsStore.instance.gallerySplitFolders;
    final String q = _query.trim().toLowerCase();
    // 미디어만 보기: 폴더는 (더 들어가기 위해) 남기고 사진·동영상만 남긴다.
    final List<GalleryEntry> base = widget.mediaOnly
        ? <GalleryEntry>[
            for (final GalleryEntry e in _entries)
              if ((e.isDir && !_folderHidden(e)) ||
                  e.kind == FileKind.image ||
                  e.kind == FileKind.video)
                e,
          ]
        : _entries;
    final List<GalleryEntry> filtered = q.isEmpty
        ? <GalleryEntry>[...base]
        : base
              .where((GalleryEntry e) => e.name.toLowerCase().contains(q))
              .toList();
    final List<LocalEntry> sorted = sortEntries(
      <LocalEntry>[
        for (final GalleryEntry e in filtered)
          LocalEntry(
            name: e.name,
            id: e.path,
            isDir: e.isDir,
            size: e.size,
            mtimeMs: e.mtimeMs > 0 ? e.mtimeMs : null,
          ),
      ],
      by: _sortBy,
      createdMs: _createdMs,
      asc: _sortAsc,
      // 영역을 나눌 때만 폴더를 위로 모은다. 안 나누면 기준대로 한 줄로.
      foldersFirst: split,
    );
    return <GalleryEntry>[
      for (final LocalEntry e in sorted) GalleryEntry.fromLocal(e),
    ];
  }

  // --- 이동 ---------------------------------------------------------------

  bool get _canBack => _navIndex > 0;
  bool get _canForward => _navIndex < _navStack.length - 1;

  bool _back() {
    if (!_canBack) return false;
    setState(() => _navIndex -= 1);
    _load();
    return true;
  }

  void _forward() {
    if (!_canForward) return;
    setState(() => _navIndex += 1);
    _load();
  }

  void _goTo(int index) {
    if (index < 0 || index >= _navStack.length || index == _navIndex) return;
    setState(() => _navIndex = index);
    _load();
  }

  void _enter(GalleryEntry dir) {
    // 로딩이 느릴 때 같은 타일을 여러 번 누르면 같은 폴더가 브레드크럼에
    // 여러 번 쌓이므로, 불러오는 중이거나 이미 그 폴더면 무시한다.
    if (_loading) return;
    if (_navStack.isNotEmpty && _navStack[_navIndex].path == dir.path) return;
    setState(() {
      if (_navIndex < _navStack.length - 1) {
        _navStack.removeRange(_navIndex + 1, _navStack.length);
      }
      _navStack.add(dir);
      _navIndex = _navStack.length - 1;
    });
    _load();
  }

  // --- 열기 ---------------------------------------------------------------

  void _open(GalleryEntry entry, List<GalleryEntry> scope) {
    final void Function(BuildContext, List<GalleryEntry>, int)? override =
        widget.onOpenItem;
    if (override != null) {
      override(context, scope, scope.indexOf(entry));
      return;
    }
    switch (entry.kind) {
      case FileKind.folder:
        _enter(entry);
      case FileKind.image:
      case FileKind.video:
        _openMedia(entry, scope);
      case FileKind.book:
        _openBookFile(entry);
      case FileKind.text:
        _openText(entry);
      case FileKind.other:
        _openOther(entry);
    }
  }

  void _push(Widget screen) {
    final TabStack? stack = TabStackScope.maybeOf(context);
    if (stack != null) {
      stack.push(screen);
      return;
    }
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (BuildContext _) => screen));
  }

  /// 네트워크면 설정된 동시 요청 수를, 아니면 기본(4)을 쓴다.
  void _applyConcurrency() {
    final bool net = _source?.kind == 'net';
    ImageSizeProbe.instance.maxConcurrent = net
        ? SettingsStore.instance.networkConcurrency
        : 4;
  }

  /// 네트워크 폴더 표지: 1단계 목록에서 첫 사진을 받아 쓰고, 그 비율도 기억한다.
  Future<String?> _netFolderCover(GalleryEntry dir) async {
    final LocalFsSource? src = _source;
    if (src == null) return null;
    try {
      final List<LocalEntry> children = await src.list(dir.path);
      for (final LocalEntry f in children) {
        if (f.isDir) continue;
        if (fileKindOf(f.name) != FileKind.image) continue;
        final String? local = await _localPathOf(f.id, f.name);
        if (local == null || local.isEmpty) return null;
        // 표지 비율을 알면 폴더 타일도 스태거드 배치에 참여한다.
        unawaited(_rememberAspect(dir.path, local, f.size, f.mtimeMs));
        // 표지도 작은 썸네일로 줄여 두고 쓴다(다음 방문이 가벼워진다).
        final String? small = await ThumbDownscale.instance.smallOf(
          id: f.id,
          originalPath: local,
          px: 256,
          sizeBytes: f.size,
          mtimeMs: f.mtimeMs,
        );
        return small ?? local;
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  /// 이미 받아 둔 로컬 파일에서 비율을 재어 [key]로 기억한다(폴더 표지 등).
  Future<void> _rememberAspect(
    String key,
    String localPath,
    int? sizeBytes,
    int? mtimeMs,
  ) async {
    if (_aspects.containsKey(key) || !_aspectProbing.add(key)) return;
    final double? saved = AspectStore.instance.get(key);
    if (saved != null) {
      _aspectProbing.remove(key);
      if (!mounted) return;
      WidgetsBinding.instance.addPostFrameCallback((Duration _) {
        if (mounted) _applyAspect(key, saved);
      });
      return;
    }
    final ImageSize? size = await ImageSizeProbe.instance.size(
      localPath,
      sizeBytes: sizeBytes,
      mtimeMs: mtimeMs,
    );
    _aspectProbing.remove(key);
    if (!mounted || size == null || size.width <= 0 || size.height <= 0) return;
    _aspects[key] = size.aspect;
    AspectStore.instance.put(key, size.aspect);
    _refreshAspects();
  }

  /// 타일에 쓸 이미지 경로. 네트워크/SAF는 작은 썸네일 파일로 줄여 캐시한다.
  ///
  /// 원본을 통째로 받는 것은 처음 한 번뿐이고, 다음부터는 작은 파일만 읽는다.
  /// 원격(Google Drive 등)이 서버 썸네일을 주면 그 바이트를 바로 캐시해
  /// **전체 다운로드와 축소를 건너뛴다**.
  Future<String?> _thumbFileOf(
    BuildContext context,
    GalleryEntry e,
    double extent,
  ) async {
    final LocalFsSource? src = _source;
    final bool direct = src == null || src.kind == 'direct';
    final int px = direct
        ? 0
        : thumbBucketPx(
            extent,
            MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0,
          );
    // 원격은 서버가 주는 작은 썸네일을 먼저 시도한다(원본 전체를 받지 않는다).
    if (px > 0) {
      final String? remote = await _remoteThumbOf(e, px);
      if (remote != null) return remote;
    }
    final String? local = await _localPathOf(e.path, e.name);
    if (local == null || local.isEmpty) return null;
    if (direct) return local;
    final String? small = await ThumbDownscale.instance.smallOf(
      id: e.path,
      originalPath: local,
      px: px,
      sizeBytes: e.size,
      mtimeMs: e.mtimeMs > 0 ? e.mtimeMs : null,
    );
    return small ?? local;
  }

  /// 원격이 직접 주는 썸네일 바이트를 받아 작은 썸네일 캐시에 넣는다(없으면 null).
  ///
  /// 캐시 키/저장 규칙은 [ThumbDownscale]과 같은 것을 써서(같은 타일 크기면)
  /// 축소 경로와 결과를 공유한다. 네트워크 소스가 아니거나 썸네일을 못 주면
  /// null이라 호출측이 기존(전체 다운로드 + 축소) 경로로 넘어간다.
  Future<String?> _remoteThumbOf(GalleryEntry e, int px) {
    return _remoteThumbs.putIfAbsent('${e.path}|$px', () async {
      final LocalFsSource? src = _source;
      if (src == null || src.kind != 'net') return null;
      final (int?, int?)? stamp = _stampOf(e.path);
      final String key = ThumbDownscale.keyOf(
        e.path,
        px: px,
        sizeBytes: stamp?.$1,
        mtimeMs: stamp?.$2,
      );
      final String? cached = ThumbDiskCache.instance.pathOf(key);
      if (cached != null) return cached;
      try {
        final Uint8List? bytes = await src.thumbBytes(e.path, size: px);
        if (bytes == null || bytes.isEmpty) return null;
        return await ThumbDiskCache.instance.putBytes(
          key,
          bytes,
          extension: '.jpg',
        );
      } catch (_) {
        return null;
      }
    });
  }

  /// 경로별 크기/수정시각(디스크 캐시 키에 쓴다).
  (int?, int?)? _stampOf(String path) {
    for (final GalleryEntry e in _entries) {
      if (e.path == path && !e.isDir) {
        return (e.size, e.mtimeMs > 0 ? e.mtimeMs : null);
      }
    }
    return null;
  }

  Future<String?> _localPathOf(String path, String name) {
    final LocalFsSource? src = _source;
    // 직접 파일 경로(direct)와 MediaStore 경로는 그대로 쓴다. MediaStore의
    // readToCache는 원본 경로를 돌려주므로, 캐시로 옮기면 사용자 사진이 사라진다.
    if (src == null || src.kind == 'direct' || src.kind == 'media') {
      return Future<String?>.value(path);
    }
    return _localPaths.putIfAbsent(path, () async {
      final (int?, int?)? stamp = _stampOf(path);
      // 한 번 받은 파일은 디스크 캐시에서 바로 쓴다(재방문 시 재다운로드 없음).
      final String? cached = ThumbDiskCache.instance.pathOf(
        path,
        sizeBytes: stamp?.$1,
        mtimeMs: stamp?.$2,
      );
      if (cached != null) return cached;
      try {
        final String got = await src.readToCache(path, name);
        return await ThumbDiskCache.instance.put(
          path,
          got,
          sizeBytes: stamp?.$1,
          mtimeMs: stamp?.$2,
        );
      } catch (_) {
        return null;
      }
    });
  }

  Future<void> _openMedia(GalleryEntry tapped, List<GalleryEntry> scope) async {
    final LocalFsSource? src = _source;
    // direct가 아니면(SAF/네트워크) 미리 내려받지 않고 누를 때 지연 해석한다.
    final bool direct = src == null || src.kind == 'direct';
    final List<GalleryEntry> media = <GalleryEntry>[
      for (final GalleryEntry e in scope)
        if (e.kind == FileKind.image || e.kind == FileKind.video) e,
    ];
    final List<ReadingItem> items = <ReadingItem>[];
    int start = 0;
    for (final GalleryEntry e in media) {
      // 항목이 빠져도 누른 항목의 위치가 어긋나지 않게 여기서 센다.
      if (identical(e, tapped) || e.path == tapped.path) start = items.length;
      if (direct) {
        items.add(
          e.kind == FileKind.video
              ? ReadingItem.video(e.name, e.path, id: e.path)
              : ReadingItem.image(e.name, e.path, id: e.path),
        );
        continue;
      }
      final String name = e.name;
      final String path = e.path;
      items.add(
        ReadingItem.lazy(
          name,
          e.kind == FileKind.video
              ? ReadingItemKind.video
              : ReadingItemKind.image,
          () => _localPathOf(path, name),
          id: path,
        ),
      );
    }
    if (items.isEmpty || !mounted) return;
    _push(
      ReadingModeScreen(
        items: items,
        start: start.clamp(0, items.length - 1),
        startId: tapped.path,
        title: _current.name,
      ),
    );
  }

  /// 책 파일은 갤러리모드 페이지 화면으로 연다.
  Future<void> _openBookFile(GalleryEntry entry) async {
    final String? local = await _localPathOf(entry.path, entry.name);
    if (local == null) {
      if (mounted) _toast(tr('파일을 읽을 수 없습니다'));
      return;
    }
    if (!mounted) return;
    _push(
      BookGalleryScreen(
        path: local,
        name: entry.name,
        breadcrumb: _current.name,
      ),
    );
  }

  /// 텍스트 파일은 리딩모드(한 항목)로 연다.
  Future<void> _openText(GalleryEntry entry) async {
    final String? local = await _localPathOf(entry.path, entry.name);
    if (local == null) {
      if (mounted) _toast(tr('파일을 읽을 수 없습니다'));
      return;
    }
    if (!mounted) return;
    _push(
      ReadingModeScreen(
        items: <ReadingItem>[ReadingItem.text(entry.name, local)],
        start: 0,
        title: entry.name,
      ),
    );
  }

  Future<void> _openOther(GalleryEntry entry) async {
    final Future<void> Function(BuildContext, GalleryEntry)? injected =
        widget.onOpenOther;
    if (injected != null) {
      await injected(context, entry);
      return;
    }
    final String? local = await _localPathOf(entry.path, entry.name);
    if (local == null) {
      if (mounted) _toast(tr('파일을 읽을 수 없습니다'));
      return;
    }
    final bool ok = await ExternalOpen.openWith(
      local,
      mimeType: mimeTypeForName(entry.name),
    );
    if (!ok && mounted) _toast(tr('이 파일을 열 수 있는 앱이 없습니다'));
  }

  // --- 썸네일 -------------------------------------------------------------

  Future<String?> _coverOf(GalleryEntry entry) =>
      _covers.putIfAbsent(entry.path, () async {
        final String? local = await _localPathOf(entry.path, entry.name);
        if (local == null) return null;
        return CoverCache.instance.coverFor(
          local,
          mtimeMs: entry.mtimeMs,
          sizeBytes: entry.size,
        );
      });

  Future<TextPreviewData?> _textOf(GalleryEntry entry) =>
      _texts.putIfAbsent(entry.path, () async {
        final String? local = await _localPathOf(entry.path, entry.name);
        if (local == null) return null;
        return TextPreview.load(local);
      });

  Future<String?> _folderCoverOf(GalleryEntry dir) =>
      _folderCovers.putIfAbsent(dir.path, () async {
        final LocalFsSource? src = _source;
        if (src == null) return null;
        // 네트워크: 보이는 폴더만 1단계 목록을 보고 첫 사진을 표지로 쓴다.
        // (_thumb는 실제로 그리는 타일에만 불리므로 화면에 보이는 폴더로 한정된다.)
        if (src.kind == 'net') {
          return _netFolderCover(dir);
        }
        try {
          final List<LocalEntry> children = await src.list(dir.path);
          for (final LocalEntry f in children) {
            if (f.isDir) continue;
            final FileKind k = fileKindOf(f.name);
            if (k == FileKind.image) {
              final String? local = await _localPathOf(f.id, f.name);
              // 표지 비율을 알면 폴더 타일도 원본 비율/스태거드 배치에 참여한다
              // (네트워크 분기 _netFolderCover와 동일하게 기억한다).
              if (local != null && local.isNotEmpty) {
                unawaited(_rememberAspect(dir.path, local, f.size, f.mtimeMs));
              }
              return local;
            }
            if (k == FileKind.book) {
              final String? local = await _localPathOf(f.id, f.name);
              if (local == null) return null;
              final String? cover = await CoverCache.instance.coverFor(
                local,
                mtimeMs: 0,
                sizeBytes: f.size,
              );
              if (cover != null) return cover;
            }
          }
        } catch (_) {}
        return null;
      });

  Widget _thumb(BuildContext context, GalleryEntry e, double extent) {
    final double radius = extent >= 60 ? 16 : 6;
    switch (e.kind) {
      case FileKind.folder:
        return _FolderThumb(
          entry: e,
          cover: _folderCoverOf(e),
          radius: radius,
          extent: extent,
        );
      case FileKind.image:
      case FileKind.video:
        final Future<String?> local = e.kind == FileKind.image
            ? _thumbFileOf(context, e, extent)
            : _localPathOf(e.path, e.name);
        // 받아 둔 사본(또는 저장해 둔 값)에서 비율만 읽어 배치에 반영한다.
        // 네트워크는 원격 id로 헤더를 읽을 수 없어 이 경로가 유일하다.
        unawaited(_probeAspectFromLocal(e, local));
        return _ImageThumb(
          path: local,
          isVideo: !e.isDir && isVideoName(e.name),
          // 사진/동영상은 원본을 담고 작은 라운딩만 적용한다.
          radius: 4,
          extent: extent,
          icon: e.kind == FileKind.video
              ? Icons.play_circle_outline
              : Icons.broken_image_outlined,
        );
      case FileKind.book:
        return _CoverThumb(
          cover: _coverOf(e),
          label: fileExtLabel(e.name),
          radius: radius,
          extent: extent,
          icon: Icons.menu_book_outlined,
        );
      case FileKind.text:
        return _TextThumb(
          text: _textOf(e),
          label: fileExtLabel(e.name),
          radius: radius,
        );
      case FileKind.other:
        if (extensionOf(e.name) == '.apk') {
          return _ApkThumb(
            path: e.path,
            label: fileExtLabel(e.name),
            radius: radius,
            extent: extent,
          );
        }
        return _OtherThumb(label: fileExtLabel(e.name));
    }
  }

  // --- 선택 ---------------------------------------------------------------

  /// 타일을 꾹 눌러 선택모드로 들어가고 그 항목을 고른다.
  void _enterSelect(GalleryEntry entry) {
    widget.chrome.show();
    setState(() {
      _selecting = true;
      _selected.add(entry.path);
    });
  }

  /// 선택모드에서 탭: 그 항목만 선택/해제한다(마지막 하나까지 풀면 모드 종료).
  void _toggleSelect(GalleryEntry entry) {
    setState(() {
      if (!_selected.remove(entry.path)) _selected.add(entry.path);
      if (_selected.isEmpty) _selecting = false;
    });
  }

  void _exitSelect() {
    _cancelHold();
    setState(() {
      _selecting = false;
      _dragSelecting = false;
      _selected.clear();
    });
  }

  /// 지금 폴더에서 고른 항목들(즐겨찾기·이름변경·삭제 대상).
  List<GalleryEntry> _selectedEntries() => <GalleryEntry>[
    for (final GalleryEntry e in _visibleEntries)
      if (_selected.contains(e.path)) e,
  ];

  /// 이름 변경·삭제가 되는 소스인지(네트워크 저장공간은 지원하지 않는다).
  bool get _canMutate =>
      _source != null && _source!.kind != 'net' && _source!.canMutate;

  void _toggleSelectAll() {
    final List<GalleryEntry> visible = _visibleEntries;
    final bool all =
        visible.isNotEmpty &&
        visible.every((GalleryEntry e) => _selected.contains(e.path));
    setState(() {
      if (all) {
        // 전부 고른 상태에서 누르면 모두 푼다(선택모드 종료).
        _selected.clear();
        _selecting = false;
        return;
      }
      _selected.addAll(visible.map((GalleryEntry e) => e.path));
    });
  }

  /// 고른 항목을 즐겨찾기(★)에 넣거나 뺀다.
  ///
  /// 하나라도 빠져 있으면 전부 추가, 전부 들어 있으면 전부 해제한다.
  void _actFavorite() {
    final List<GalleryEntry> list = _selectedEntries();
    if (list.isEmpty) return;
    final bool add = !list.every(
      (GalleryEntry e) => FavoritesStore.instance.hasShortcut(e.path),
    );
    for (final GalleryEntry e in list) {
      if (FavoritesStore.instance.hasShortcut(e.path) == add) continue;
      FavoritesStore.instance.toggleShortcut(
        path: e.path,
        name: e.name,
        isFolder: e.isDir,
        location: _current.path,
      );
    }
    _toast(add ? tr('즐겨찾기 추가') : tr('즐겨찾기 해제'));
    _exitSelect();
  }

  /// 고른 항목들을 홈 화면 바로가기로 추가한다(런처 아이콘).
  ///
  /// 지원하지 않는 기기면 안내만 하고 끝낸다.
  Future<void> _actPinShortcut() async {
    final List<GalleryEntry> list = _selectedEntries();
    if (list.isEmpty) return;
    bool supported = false;
    try {
      supported = await ExternalOpen.canPinShortcut();
    } catch (_) {
      supported = false;
    }
    if (!mounted) return;
    if (!supported) {
      _toast(tr('이 기기에서는 홈 화면 바로가기를 지원하지 않습니다'));
      return;
    }
    final PinnedOpenMode? mode = await showShortcutModeDialog(
      context,
      name: list.first.name,
      isFolder: list.first.isDir,
    );
    if (!mounted || mode == null) return;
    int ok = 0;
    for (final GalleryEntry e in list) {
      bool pinned = false;
      try {
        pinned = await ExternalOpen.pinShortcut(
          filePath: e.path,
          label: e.name,
          target: mode == PinnedOpenMode.external ? 'external' : 'laf',
          mode: mode,
          mimeType: e.isDir ? null : mimeTypeForName(e.name),
        );
      } catch (_) {
        pinned = false;
      }
      if (pinned) ok++;
    }
    if (!mounted) return;
    _toast(
      ok > 0
          ? tr('홈 화면에 바로가기 {n}개를 추가했습니다').replaceAll('{n}', '$ok')
          : tr('바로가기를 추가하지 못했습니다'),
    );
    _exitSelect();
  }

  Future<void> _actRename() async {
    final List<GalleryEntry> list = _selectedEntries();
    final LocalFsSource? src = _source;
    if (list.length != 1 || src == null) return;
    final GalleryEntry e = list.first;
    final String? name = await _askName(tr('이름 변경'), initial: e.name);
    if (name == null || name.isEmpty || name == e.name) return;
    try {
      await src.rename(e.path, e.isDir, name);
      if (mounted) _toast(tr('이름을 바꿨습니다'));
    } catch (_) {
      if (mounted) _toast(tr('이름을 바꾸지 못했습니다'));
    }
    if (!mounted) return;
    _exitSelect();
    await _load();
  }

  /// 지금 폴더 안에 새 폴더를 만든다(로컬 소스에서만).
  Future<void> _actNewFolder() async {
    final LocalFsSource? src = _source;
    if (src == null || !_canMutate) return;
    final String? name = await _askName(tr('새 폴더'), initial: tr('새 폴더'));
    if (name == null || name.isEmpty || !mounted) return;
    try {
      await src.createDir(_current.path, name);
      if (mounted) _toast(tr('폴더를 만들었습니다'));
    } catch (_) {
      if (mounted) _toast(tr('폴더를 만들지 못했습니다'));
    }
    if (!mounted) return;
    await _load();
  }

  /// 선택한 항목을 다른 폴더로 옮기거나 복사한다.
  Future<void> _actMoveOrCopy({required bool move}) async {
    final List<GalleryEntry> list = _selectedEntries();
    final LocalFsSource? src = _source;
    if (list.isEmpty || src == null) return;
    final String start = _navStack.isEmpty ? '' : _navStack[_navIndex].path;
    final String? dest = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => _FolderPicker(
        source: src,
        startId: start,
        minId: _navStack.isEmpty ? null : _navStack.first.path,
        title: move ? tr('이동할 폴더 선택') : tr('복사할 폴더 선택'),
      ),
    );
    if (dest == null || !mounted) return;
    int failed = 0;
    for (final GalleryEntry e in list) {
      // 자기 자신이나 그 하위 폴더로는 넣지 않는다.
      if (e.isDir &&
          (dest == e.path ||
              dest.startsWith('${e.path}${Platform.pathSeparator}'))) {
        failed++;
        continue;
      }
      try {
        if (move) {
          await src.move(e.path, e.isDir, dest);
        } else {
          await src.copy(e.path, e.isDir, dest);
        }
      } catch (_) {
        failed++;
      }
    }
    if (!mounted) return;
    _exitSelect();
    await _load();
    if (!mounted) return;
    _toast(
      failed == 0
          ? (move ? tr('이동했습니다') : tr('복사했습니다'))
          : (move ? tr('{n}개 항목을 옮기지 못했습니다') : tr('{n}개 항목을 복사하지 못했습니다'))
                .replaceAll('{n}', '\$failed'),
    );
  }

  /// 선택한 파일을 다른 앱으로 공유한다(압축/SAF는 임시 파일로 복사해 넘긴다).
  Future<void> _actShare() async {
    final List<GalleryEntry> list = _selectedEntries();
    final LocalFsSource? src = _source;
    if (list.isEmpty || src == null) return;
    final List<XFile> files = <XFile>[];
    for (final GalleryEntry e in list) {
      if (e.isDir) continue;
      try {
        final String p = src.kind == 'direct'
            ? e.path
            : await src.readToCache(e.path, e.name);
        files.add(XFile(p));
      } catch (_) {}
    }
    if (files.isEmpty) {
      if (mounted) _toast(tr('공유할 파일이 없습니다'));
      return;
    }
    await SharePlus.instance.share(ShareParams(files: files));
    if (mounted) _exitSelect();
  }

  Future<void> _actDelete() async {
    final List<GalleryEntry> list = _selectedEntries();
    final LocalFsSource? src = _source;
    if (list.isEmpty || src == null) return;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(tr('삭제')),
        content: Text(
          tr('선택한 {n}개 항목을 삭제할까요?').replaceAll('{n}', '${list.length}'),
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
    if (ok != true || !mounted) return;
    int failed = 0;
    for (final GalleryEntry e in list) {
      try {
        await src.delete(e.path, e.isDir);
      } catch (_) {
        failed++;
      }
    }
    if (!mounted) return;
    _exitSelect();
    await _load();
    if (mounted) {
      _toast(
        failed == 0
            ? tr('삭제되었습니다')
            : tr('{n}개 항목을 지우지 못했습니다').replaceAll('{n}', '$failed'),
      );
    }
  }

  /// 이름 입력 대화상자(앨범 관리와 같은 모양).
  Future<String?> _askName(String title, {String initial = ''}) {
    final TextEditingController ctrl = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(hintText: tr('이름')),
          onSubmitted: (String v) => Navigator.of(ctx).pop(v.trim()),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(tr('취소')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: Text(tr('확인')),
          ),
        ],
      ),
    );
  }

  // --- 드래그 연속선택 ----------------------------------------------------

  /// 꾹 누른 뒤 연속선택이 켜지기까지의 대기 시간(1.7초).
  static const Duration _holdDelay = Duration(milliseconds: 1700);

  /// 항목 타일의 키(히트테스트용). 항목마다 한 번만 만든다.
  Key? _tileKeyOf(EntryItem item) =>
      _tileKeys.putIfAbsent(item.id, () => GlobalKey());

  void _onPointerDown(PointerDownEvent e) {
    _cancelHold();
    _holdPointer = e.pointer;
    _holdStart = e.position;
    _tapCandidate = true;
    // 선택모드가 아니어도 타이머는 건다 — 꾹 누르는 사이(0.5초) 선택모드로
    // 들어올 수 있고, 연속선택은 그 시점부터의 누른 시간으로 판단한다.
    _holdTimer = Timer(_holdDelay, _activateDragSelect);
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (e.pointer != _holdPointer) return;
    if (_dragSelecting) {
      _selectAlongTo(e.position);
      return;
    }
    // 누른 채 슬롭 이상 움직였으면 스크롤/드래그다 — 연속선택도 빈 곳 탭도 아니다.
    if ((e.position - _holdStart).distance > kTouchSlop) {
      _tapCandidate = false;
      _cancelHold();
    }
  }

  void _onPointerUp(PointerEvent e) {
    if (e.pointer != _holdPointer) return;
    final bool wasDrag = _dragSelecting;
    final bool wasTap = _tapCandidate;
    final Offset down = _holdStart;
    _cancelHold();
    _dragRects = <_TileRect>[];
    _tapCandidate = false;
    if (wasDrag) {
      setState(() => _dragSelecting = false);
      return;
    }
    // 거의 안 움직였고 빈 곳에서 시작했으면 빈 곳 탭이다 — 선택을 푼다.
    // (타일 위에서 시작했으면 타일 쪽 탭/꾹 누르기가 알아서 처리한다.)
    if (wasTap && _selecting && !_insideAnyTile(down)) _exitSelect();
  }

  void _cancelHold() {
    _holdTimer?.cancel();
    _holdTimer = null;
    _holdPointer = null;
    _dragLast = null;
    _tapCandidate = false;
  }

  /// 1.7초를 넘겼다. 선택모드일 때만 연속선택을 켠다.
  void _activateDragSelect() {
    if (!mounted || !_selecting) return;
    _dragRects = _collectTileRects();
    _dragLast = null;
    if (_dragSelecting) return;
    setState(() => _dragSelecting = true);
  }

  /// 지금 지어진 타일들의 화면 사각형을 모은다.
  List<_TileRect> _collectTileRects() {
    final List<_TileRect> out = <_TileRect>[];
    for (final MapEntry<String, GlobalKey> entry in _tileKeys.entries) {
      final RenderObject? ro = entry.value.currentContext?.findRenderObject();
      if (ro is! RenderBox || !ro.attached || !ro.hasSize) continue;
      out.add(_TileRect(entry.key, ro.localToGlobal(Offset.zero) & ro.size));
    }
    return out;
  }

  /// 손가락이 지나간 자리의 항목을 차례로 고른다(빠른 드래그는 사이를 메운다).
  void _selectAlongTo(Offset global) {
    final Offset? from = _dragLast;
    _dragLast = global;
    if (from == null) {
      _selectAt(global);
      return;
    }
    final int steps = ((global - from).distance / 24).ceil().clamp(1, 64);
    for (int i = 1; i <= steps; i++) {
      _selectAt(Offset.lerp(from, global, i / steps)!);
    }
  }

  void _selectAt(Offset global) {
    for (final _TileRect t in _dragRects) {
      if (!t.rect.contains(global)) continue;
      if (_selected.add(t.id)) setState(() {});
      return;
    }
  }

  /// 빈 곳 탭 판정: 그 자리에 항목 타일이 있는가(선택모드 종료용).
  bool _insideAnyTile(Offset global) {
    for (final _TileRect t in _collectTileRects()) {
      if (t.rect.contains(global)) return true;
    }
    return false;
  }

  /// [GalleryModeScreen.highlightPath] 항목이 보이도록 스크롤한다.
  ///
  /// 타일은 지연 생성이라, 아직 지어지지 않은(화면 밖 멀리 있는) 항목이면
  /// [GalleryModeScreen.highlightPath] 항목이 보이도록 스크롤한다.
  void _scrollToHighlight() {
    final String? target = widget.highlightPath;
    if (target == null || target.isEmpty) return;
    if (_highlightFrames++ > 40) return;
    final BuildContext? ctx = _tileKeys[target]?.currentContext;
    if (ctx == null) {
      // 지연 생성 격자라 대상 타일이 아직 없다 -> 대략의 위치로 먼저 이동해
      // 타일이 만들어지게 한 뒤 다음 프레임에 정확히 맞춘다.
      if (_highlightJumps < 8 && _jumpNearHighlight(target)) _highlightJumps++;
      WidgetsBinding.instance.addPostFrameCallback((Duration _) {
        if (mounted) _scrollToHighlight();
      });
      return;
    }
    // 위/아래 바에 가리지 않도록 그만큼 내려 잡는다(맨 윗줄이면 안 움직인다).
    final double inset = _barInsets(context).top;
    final double height = MediaQuery.sizeOf(context).height;
    final double alignment = height > 0
        ? (inset / height).clamp(0.0, 0.4)
        : 0.2;
    Scrollable.ensureVisible(ctx, alignment: alignment);
  }

  /// 대상 항목이 만들어지도록 대략의 스크롤 위치로 점프한다.
  ///
  /// 만들어져 있는 타일 하나의 크기로 한 줄 높이를 재고, 항목 순번으로 위치를
  /// 어림한다. 몇 줄 안쪽으로만 들어가면 다음 단계(ensureVisible)가 정확히 맞춘다.
  /// 실제로 이동했으면 true(아직 목록이 비었으면 false).
  bool _jumpNearHighlight(String target) {
    final int index = _visibleEntries.indexWhere(
      (GalleryEntry e) => e.path == target,
    );
    if (index < 0) return false;
    final ScrollController c = _scroll;
    if (!c.hasClients) return false;
    final bool horizontal =
        SettingsStore.instance.galleryAxis == GalleryAxis.horizontal;
    final EntryViewMode mode = SettingsStore.instance.entryViewMode;
    final bool listMode =
        mode == EntryViewMode.detail || mode == EntryViewMode.compact;
    final int perRow = listMode
        ? 1
        : _columnsFor(context, SettingsStore.instance);
    final double rowExtent = _rowExtent(horizontal);
    final double offset = (index ~/ perRow) * rowExtent;
    final double max = c.position.maxScrollExtent;
    if (offset <= 0 || max <= 0) return false;
    c.jumpTo(offset.clamp(0.0, max));
    return true;
  }

  /// 만들어져 있는 타일 하나로 한 줄 크기(px)를 어림한다.
  double _rowExtent(bool horizontal) {
    for (final GlobalKey key in _tileKeys.values) {
      final BuildContext? c = key.currentContext;
      if (c == null) continue;
      final RenderObject? ro = c.findRenderObject();
      if (ro is RenderBox && ro.hasSize) {
        final double extent = horizontal ? ro.size.width : ro.size.height;
        if (extent > 1) return extent + 8; // 타일 사이 여백 포함
      }
    }
    final Size vp = MediaQuery.sizeOf(context);
    return (horizontal ? vp.width : vp.height) * 0.5;
  }

  // --- 빌드 ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: SettingsStore.instance,
      builder: (BuildContext context, Widget? _) {
        final bool hasSource = _source != null;
        final List<GalleryEntry> visible = hasSource
            ? _visibleEntries
            : const <GalleryEntry>[];
        final Map<String, GalleryEntry> byId = <String, GalleryEntry>{
          for (final GalleryEntry e in visible) e.path: e,
        };
        // 본문은 앱바 뒤로 이어지므로(extendBodyBehindAppBar) 앱바가 먹은 상단
        // 여백까지 여기(스캐폴드 위)에서 읽어 둔다. 그래야 스크롤 영역의 위 여백이
        // 경로 줄(브레드크럼) 아래까지 내려와 내용이 경로 줄에 가리지 않는다.
        final EdgeInsets chromeBars = _barInsets(context);
        seedChromeInsets(
          topBarHeight: kToolbarHeight + (_navStack.isNotEmpty ? 36 : 0),
          bottomBarHeight: 48,
        );
        scheduleChromeMeasure();
        return Scaffold(
          // 스크롤할 내용이 있으면 바를 겹쳐 그린다(숨을 때 본문이 밀리지 않게).
          // 스크롤할 것이 없으면(항목 적은 폴더) 겹치지 않게 해 경로 줄이 내용을 가리지 않게 한다.
          extendBodyBehindAppBar: true,
          extendBody: true,
          appBar: _chromeAppBar(context, hasSource, visible),
          body: KeyedSubtree(
            key: chromeMetrics.bodyKey,
            child: NotificationListener<ScrollNotification>(
              onNotification: (ScrollNotification n) {
                widget.chrome.handle(n);
                return false;
              },
              child: NotificationListener<ScrollMetricsNotification>(
                // 스크롤할 것이 없으면 바를 다시 보여준다(숨으면 되돌릴 수 없으므로).
                // 레이아웃 도중 상태를 바꾸면 바가 겹쳐 보이므로 프레임 뒤로 미룬다.
                onNotification: (ScrollMetricsNotification n) {
                  _queueScrubberSync();
                  // 자동 표시는 폴더마다 한 번만(사용자가 숨긴 상태를 되돌리지 않게).
                  if (n.metrics.maxScrollExtent <= 0 && !_autoShownChrome) {
                    _autoShownChrome = true;
                    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
                      if (mounted) widget.chrome.show();
                    });
                  }
                  return false;
                },
                child: !hasSource
                    ? _Setup(
                        busy: _setupBusy,
                        onDirect: _enableDirect,
                        onSaf: _pickSafFolder,
                      )
                    : Column(
                        children: <Widget>[
                          if (_loading)
                            const LinearProgressIndicator(minHeight: 2),
                          if (_error != null)
                            Padding(
                              padding: const EdgeInsets.all(16),
                              child: Text(
                                _error!,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ),
                          Expanded(
                            // 빈 곳 탭으로 선택모드를 끝내는 일은 [Listener]가 직접
                            // 판정한다(겉도는 TapGestureRecognizer는 핀치 인식기에
                            // 아레나를 뺏겨 아예 불리지 않는다).
                            child: Stack(
                              children: <Widget>[
                                Positioned.fill(
                                  child: RawGestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    gestures: _holdGestures(),
                                    child: Listener(
                                      behavior: HitTestBehavior.translucent,
                                      onPointerDown: _onPointerDown,
                                      onPointerMove: _onPointerMove,
                                      onPointerUp: _onPointerUp,
                                      onPointerCancel: _onPointerUp,
                                      child: LayoutBuilder(
                                        builder:
                                            (
                                              BuildContext viewContext,
                                              BoxConstraints constraints,
                                            ) {
                                              final SettingsStore settings =
                                                  SettingsStore.instance;
                                              final EntryViewMode mode =
                                                  settings.entryViewMode;
                                              final int columns =
                                                  galleryColumnsFor(
                                                    windowClassOf(
                                                      MediaQuery.sizeOf(context)
                                                          .width,
                                                    ),
                                                    configured:
                                                        settings.entryColumns,
                                                  );
                                              final Axis axis =
                                                  settings.galleryAxis ==
                                                      GalleryAxis.horizontal
                                                  ? Axis.horizontal
                                                  : Axis.vertical;
                                              final StaggerKind kind =
                                                  settings.entryStaggerKind;
                                              // 스크롤 영역의 위 여백은 앱바(경로 줄 포함) 아래까지.
                                              final EdgeInsets bars =
                                                  chromeBars;
                                              // 스크롤할 것이 없으면(항목 적은 폴더) 내용 시작점을
                                              // 바 아래로 붙여 경로 줄이 내용을 가리지 않게 한다.
                                              final bool canScroll = _canScrub;
                                              final EdgeInsets padding =
                                                  canScroll
                                                  ? bars
                                                  : EdgeInsets.zero;
                                              final List<EntryItem> items =
                                                  _entryItems(visible);
                                              _captureScrubberIndex(
                                                entries: visible,
                                                items: items,
                                                mode: mode,
                                                columns: columns,
                                                staggerKind: kind,
                                                axis: axis,
                                                viewportSize:
                                                    constraints.biggest,
                                                scrollPadding: padding,
                                              );
                                              return Padding(
                                                padding: canScroll
                                                    ? EdgeInsets.zero
                                                    : bars,
                                                child: EntryView(
                                                  controller: _scroll,
                                                  scrollPadding: padding,
                                                  mode: mode,
                                                  columns: columns,
                                                  axis: axis,
                                                  staggerKind: kind,
                                                  aspectTiles: settings
                                                      .galleryAspectTiles,
                                                  labelFontScale: SettingsStore
                                                      .instance
                                                      .galleryLabelFontScale,
                                                  onZoomIn:
                                                      settings.zoomInEntries,
                                                  onZoomOut:
                                                      settings.zoomOutEntries,
                                                  empty: Center(
                                                    child: Text(
                                                      widget.mediaOnly
                                                          ? tr('미디어가 없습니다')
                                                          : tr('항목이 없습니다'),
                                                    ),
                                                  ),
                                                  tileRadius: 0,
                                                  scrollLocked: _scrubbing,
                                                  tileKey: _tileKeyOf,
                                                  invertLabelOnBright: settings
                                                      .invertLabelOnBright,
                                                  thumbBuilder:
                                                      (
                                                        EntryItem item,
                                                        double extent,
                                                      ) {
                                                        final GalleryEntry e =
                                                            byId[item.id] ??
                                                            GalleryEntry(
                                                              name: item.title,
                                                              path: item.id,
                                                              isDir: false,
                                                            );
                                                        return _thumb(
                                                          viewContext,
                                                          e,
                                                          extent,
                                                        );
                                                      },
                                                  items: items,
                                                ),
                                              );
                                            },
                                      ),
                                    ),
                                  ),
                                ),
                                // 빠른 이동용 스크러버(스크롤할 것이 있을 때만).
                                if (_canScrub && !_selecting)
                                  Builder(
                                    builder: (BuildContext context) {
                                      final bool horizontal =
                                          SettingsStore.instance.galleryAxis ==
                                          GalleryAxis.horizontal;
                                      return scrubberHost(
                                        key: const Key('gallery_scrubber_host'),
                                        axis: horizontal
                                            ? Axis.horizontal
                                            : Axis.vertical,
                                        context: context,
                                        // 레일 근처만 터치를 받게 해 그리드 아이템 클릭을
                                        // 가로막지 않는다(라벨은 그대로 그려진다).
                                        child: Align(
                                          alignment: horizontal
                                              ? Alignment.bottomCenter
                                              : Alignment.centerRight,
                                          child: SizedBox(
                                            width: horizontal ? null : 72,
                                            height: horizontal ? 72 : null,
                                            child: AnimatedBuilder(
                                              animation: _scroll,
                                              builder:
                                                  (
                                                    BuildContext context,
                                                    Widget? _,
                                                  ) => GalleryScrubber(
                                                    key: const Key(
                                                      'gallery_scrubber',
                                                    ),
                                                    axis: horizontal
                                                        ? Axis.horizontal
                                                        : Axis.vertical,
                                                    position: _scrollFraction,
                                                    minSpan: _scrollViewSpan,
                                                    unitLabels: _scrubUnits,
                                                    unitForSpan: _unitForSpan,
                                                    labelFor: _scrubLabel,
                                                    ticksFor: _scrubTicks,
                                                    onJump: _jumpToFraction,
                                                    onStep: _stepScreen,
                                                    railScrollController:
                                                        _scroll,
                                                    // 스크러버를 잡는 동안 탭 스와이프와
                                                    // 그리드 스크롤을 함께 잠근다(서로 밀어내며 떨리는 것 방지).
                                                    onSwipeBlock: _setScrubbing,
                                                  ),
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
          bottomNavigationBar: hasSource && !_selecting
              ? KeyedSubtree(
                  key: chromeMetrics.bottomKey,
                  child: _chromeToolbar(context, visible.length),
                )
              : null,
        );
      },
    );
  }

  /// 1.7초 꾹 누르기를 받아 두는 제스처.
  ///
  /// 이 인식기가 아레나를 가져가면 그 포인터로는 스크롤이 끌리지 않는다.
  /// 타일 위에서 시작했다면 타일의 꾹 누르기(0.5초)가 먼저 이겨 이 인식기는
  /// 밀려나지만, 그때는 이미 타일 쪽이 아레나를 가져가 스크롤이 막힌다.
  /// 선택모드가 아니면 아예 참가하지 않아 평소 스크롤을 방해하지 않는다.
  Map<Type, GestureRecognizerFactory> _holdGestures() =>
      <Type, GestureRecognizerFactory>{
        _SelectHoldRecognizer:
            GestureRecognizerFactoryWithHandlers<_SelectHoldRecognizer>(
              () => _SelectHoldRecognizer(
                duration: _holdDelay,
                canStart: () => _selecting,
              ),
              (_SelectHoldRecognizer r) {
                r.onLongPressStart = (LongPressStartDetails _) =>
                    _activateDragSelect();
              },
            ),
      };

  List<EntryItem> _entryItems(List<GalleryEntry> visible) {
    final SettingsStore s = SettingsStore.instance;
    final bool split = s.gallerySplitFolders;
    final bool detail = s.entryViewMode == EntryViewMode.detail;
    return <EntryItem>[
      for (final GalleryEntry e in visible)
        EntryItem(
          id: e.path,
          title: e.name,
          subtitle: e.isDir ? null : _fmtSize(e.size),
          // 스태거드가 실제로 엇갈리도록 종류별 비율을 준다(폴더는 정사각형).
          aspect: _tileAspect(e),
          group: split ? (e.isDir ? tr('폴더') : tr('파일')) : null,
          detail: detail ? _detailLine(e) : null,
          // 종류별 설정한 줌 단계를 넘으면 이름 라벨을 그리지 않는다(0 = 항상 표시).
          showLabel: _labelVisible(e.kind),
          // 라벨 배경 밝기 판단에 쓸 경로. 이미지가 아니면 넘기지 않는다
          // (APK 같은 큰 파일을 이미지로 디코드하려다 앱이 죽는 것을 막는다).
          thumbPath: e.kind == FileKind.image ? e.path : null,
          selected: _selected.contains(e.path),
          // 선택모드에서는 탭이 '열기' 대신 '고르기'가 된다.
          onTap: () => _selecting ? _toggleSelect(e) : _open(e, visible),
          onLongPress: () => _enterSelect(e),
        ),
    ];
  }

  /// 위/아래 바가 덮는 만큼의 스크롤 여백(바가 숨겨도 값은 그대로).
  ///
  /// 첫 프레임은 상수 근사값, 이후에는 실제 바/본문 사각형으로 잰 값을 쓴다.
  EdgeInsets _barInsets(BuildContext context) {
    if (!chromeInsets.isZero) return chromeInsets.padding;
    final EdgeInsets viewPadding = MediaQuery.viewPaddingOf(context);
    final double top =
        ShellInsets.stripOf(context) +
        viewPadding.top +
        kToolbarHeight +
        (_navStack.isNotEmpty ? 36 : 0);
    final double bottom = viewPadding.bottom + 48;
    return EdgeInsets.only(top: top, bottom: bottom);
  }

  /// 창 폭 구간에 맞춘 실제 열 수(기본 4열이면 medium 5·expanded 6).
  int _columnsFor(BuildContext context, SettingsStore settings) =>
      galleryColumnsFor(
        windowClassOf(MediaQuery.sizeOf(context).width),
        configured: settings.entryColumns,
      );

  /// 선택모드 상단 바: 선택 수 · 즐겨찾기 · 이름 변경 · 삭제 · 전체 선택.
  PreferredSizeWidget _selectionAppBar(
    BuildContext context,
    List<GalleryEntry> visible,
  ) {
    final List<GalleryEntry> list = _selectedEntries();
    final bool touchable = _canMutate;
    // 하나라도 빠져 있으면 채워진 별, 전부 들어 있으면 빈 별(누르면 해제).
    final bool allFavorite =
        list.isNotEmpty &&
        list.every(
          (GalleryEntry e) => FavoritesStore.instance.hasShortcut(e.path),
        );
    final bool allSelected =
        visible.isNotEmpty &&
        visible.every((GalleryEntry e) => _selected.contains(e.path));
    return AppBar(
      leading: IconButton(
        icon: const Icon(Icons.close),
        tooltip: tr('선택 해제'),
        onPressed: _exitSelect,
      ),
      title: Text(tr('{n}개 선택').replaceAll('{n}', '${_selected.length}')),
      actions: <Widget>[
        IconButton(
          tooltip: tr('즐겨찾기'),
          icon: Icon(allFavorite ? Icons.star : Icons.star_border),
          onPressed: list.isEmpty ? null : _actFavorite,
        ),
        IconButton(
          tooltip: tr('홈 화면에 바로가기'),
          icon: const Icon(Icons.add_to_home_screen),
          onPressed: list.isEmpty ? null : _actPinShortcut,
        ),
        // 로컬 저장공간에서만 이동/복사를 지원한다(네트워크는 이름 변경·삭제와 같다).
        if (touchable)
          IconButton(
            tooltip: tr('이동'),
            icon: const Icon(Icons.drive_file_move_outline),
            onPressed: list.isEmpty ? null : () => _actMoveOrCopy(move: true),
          ),
        if (touchable)
          IconButton(
            tooltip: tr('복사'),
            icon: const Icon(Icons.copy_all_outlined),
            onPressed: list.isEmpty ? null : () => _actMoveOrCopy(move: false),
          ),
        if (touchable)
          IconButton(
            tooltip: tr('공유'),
            icon: const Icon(Icons.share_outlined),
            onPressed: list.isEmpty ? null : _actShare,
          ),
        // 네트워크 저장공간은 이름 변경·삭제를 지원하지 않으므로 즐겨찾기만 보여준다.
        if (touchable)
          IconButton(
            tooltip: tr('이름 변경'),
            icon: const Icon(Icons.drive_file_rename_outline),
            onPressed: list.length == 1 ? _actRename : null,
          ),
        if (touchable)
          IconButton(
            tooltip: tr('삭제'),
            icon: const Icon(Icons.delete_outline),
            onPressed: list.isEmpty ? null : _actDelete,
          ),
        IconButton(
          tooltip: allSelected ? tr('전체 해제') : tr('전체 선택'),
          icon: Icon(allSelected ? Icons.deselect : Icons.select_all),
          onPressed: _toggleSelectAll,
        ),
      ],
    );
  }

  /// 스크롤로 숨겨질 때 위로 밀려 올라가는 앱바(레이아웃은 그대로).
  PreferredSizeWidget _chromeAppBar(
    BuildContext context,
    bool hasSource,
    List<GalleryEntry> visible,
  ) {
    final double strip = ShellInsets.stripOf(context);
    final bool showCrumb = hasSource && _navStack.isNotEmpty;
    final double height = kToolbarHeight + (showCrumb ? 36 : 0);
    // 선택 중에는 앱바가 선택 도구를 맡는다. 경로 줄은 그대로 두어
    // 선택모드에 들어갈 때 격자가 위로 밀리지 않게 한다(경로 이동은 막는다).
    final Widget bar = _selecting
        ? _selectionAppBar(context, visible)
        : AppBar(
            title: Text(hasSource ? _current.name : tr('갤러리모드')),
            leading: (hasSource && _canBack)
                ? IconButton(
                    icon: const Icon(Icons.arrow_back),
                    tooltip: tr('상위 폴더'),
                    onPressed: _back,
                  )
                : null,
            actions: <Widget>[
              if (hasSource && !_searching)
                IconButton(
                  icon: const Icon(Icons.arrow_forward),
                  tooltip: tr('앞으로'),
                  onPressed: _canForward ? _forward : null,
                ),
              if (hasSource)
                IconButton(
                  icon: const Icon(Icons.refresh),
                  tooltip: tr('새로고침'),
                  onPressed: _load,
                ),
            ],
          );
    return PreferredSize(
      key: chromeMetrics.barKey,
      // 탭 바(오버레이) 아래에서 시작하도록 높이를 더한다.
      preferredSize: Size.fromHeight(height + strip),
      child: Padding(
        padding: EdgeInsets.only(top: strip),
        // 제목 줄과 경로 줄이 함께 스크롤에 따라 숨는다. 본문은 앱바 뒤로
        // 이어지므로(extendBodyBehindAppBar) 숨어도 빈 띠가 남지 않는다.
        child: ClipRect(
          child: ListenableBuilder(
            listenable: widget.chrome,
            builder: (BuildContext context, Widget? child) => AnimatedSlide(
              // 선택 중에는 접지 않는다(도구를 잃지 않게).
              offset: (widget.chrome.visible || _selecting)
                  ? Offset.zero
                  : const Offset(0, -1),
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOut,
              child: child,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                bar,
                if (showCrumb)
                  Material(
                    key: const Key('gm_breadcrumb'),
                    color: Theme.of(context).colorScheme.surface,
                    child: SizedBox(
                      height: 36,
                      child: _Breadcrumb(
                        stack: _navStack,
                        index: _navIndex,
                        onGoTo: _selecting ? null : _goTo,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  ///
  /// 종류별로 설정값이 다르다(설정 > 탐색기 정보 라벨).
  int _labelLimitOf(FileKind kind) {
    final SettingsStore s = SettingsStore.instance;
    return switch (kind) {
      FileKind.folder => s.labelMinColumnsFolder,
      FileKind.book || FileKind.text => s.labelMinColumnsBook,
      FileKind.image || FileKind.video => s.labelMinColumnsSupported,
      FileKind.other => s.labelMinColumnsUnsupported,
    };
  }

  /// 지금 줌 단계에서 그 종류의 이름 라벨을 그릴지.
  bool _labelVisible(FileKind kind) {
    if (kind == FileKind.image || kind == FileKind.video) {
      // 하단 툴바의 라벨 토글이 우선한다.
      if (!SettingsStore.instance.galleryContentLabels) return false;
    }
    final int limit = _labelLimitOf(kind);
    if (limit <= 0) return true;
    return SettingsStore.instance.entryColumns < limit;
  }

  /// 종류별 타일 비율(스태거드 배치용). 사진은 실제 비율을 알면 그걸 쓴다.
  double _tileAspect(GalleryEntry e) {
    // 훑는 동안에는 얼려 둔 스냅샷을 쓴다(높이 변동으로 인한 진동 방지).
    final Map<String, double> live = _frozenAspects ?? _aspects;
    // 폴더도 표지 비율을 알면 그대로 쓴다(스태거드 배치 참여).
    if (e.isDir) {
      final double? known = live[e.path];
      if (known != null && known.isFinite && known > 0.05 && known < 20) {
        return known;
      }
      return tileAspectFor(FileKind.folder);
    }
    if (e.kind == FileKind.image) {
      final double? a = live[e.path];
      if (a != null && a.isFinite && a > 0.05 && a < 20) return a;
    }
    return tileAspectFor(e.kind);
  }

  /// 파일 앞부분만 받아 비율을 얻는다(네트워크 전용). 실패하면 null.
  Future<double?> _aspectFromHead(String id) async {
    final LocalFsSource? src = _source;
    if (src == null) return null;
    try {
      final Uint8List? head = await src.readRange(id, 0, 64 * 1024);
      if (head == null || head.isEmpty) return null;
      return await imageAspectOfBytes(head);
    } catch (_) {
      return null;
    }
  }

  /// 비율을 확인 중인 항목(같은 항목을 여러 번 재지 않게).
  final Set<String> _aspectProbing = <String>{};

  /// 받아 둔 로컬 사본에서 비율을 읽어 스태거드 배치에 반영한다.
  ///
  /// 로컬 폴더는 [_probeAspects]가 미리 채우고, 네트워크처럼 원격 id만 있는
  /// 항목은 썸네일용으로 받아 둔 사본을 쓴다(추가 다운로드 없음).
  Future<void> _probeAspectFromLocal(
    GalleryEntry e,
    Future<String?> local,
  ) async {
    if (e.kind != FileKind.image) return;
    // 지금 화면에 그리는 항목이므로, 큐에 밀려 있으면 맨 앞으로 당긴다.
    final double? knownFirst = AspectStore.instance.get(e.path);
    if (knownFirst == null) {
      ImageSizeProbe.instance.prioritizeKeys(<String>[
        ImageSizeProbe.instance.keyOf(e.path),
      ]);
    }
    if (_aspects.containsKey(e.path) || !_aspectProbing.add(e.path)) return;
    // 지난번에 잰 값이 있으면 그대로 쓴다(다운로드도 필요 없다).
    final double? saved = AspectStore.instance.get(e.path);
    if (saved != null) {
      _aspectProbing.remove(e.path);
      if (!mounted) return;
      // 빌드 중에 불릴 수 있으니 다음 프레임에 반영한다.
      WidgetsBinding.instance.addPostFrameCallback((Duration _) {
        if (mounted) _applyAspect(e.path, saved);
      });
      return;
    }
    // 네트워크는 파일 앞부분(63KB)만 받아 비율을 알 수 있다(전체 다운로드 없음).
    if (_source?.kind == 'net') {
      final double? fromHead = await _aspectFromHead(e.path);
      if (fromHead != null) {
        _aspectProbing.remove(e.path);
        if (!mounted) return;
        _aspects[e.path] = fromHead;
        AspectStore.instance.put(e.path, fromHead);
        _refreshAspects();
        return;
      }
    }
    String? p;
    try {
      p = await local;
    } catch (_) {
      p = null;
    }
    if (p == null || p.isEmpty) {
      _aspectProbing.remove(e.path);
      return;
    }
    final ImageSize? size = await ImageSizeProbe.instance.size(p);
    _aspectProbing.remove(e.path);
    if (!mounted || size == null || size.width <= 0 || size.height <= 0) return;
    _aspects[e.path] = size.aspect;
    AspectStore.instance.put(e.path, size.aspect);
    _refreshAspects();
  }

  /// 사진들의 실제 가로/세로 비를 백그라운드로 읽어 스태거드 배치에 반영한다.
  ///
  /// 한 폴더에서 너무 많이 읽지 않도록 상한을 두고, 조금씩(setState 배치)
  /// 반영해 스크롤이 끊기지 않게 한다.
  Future<void> _probeAspects() async {
    // 네트워크는 원격 id로 바로 잴 수 없고, 캐시 경로로 바꾸면 전부 내려받게 된다.
    if (_source?.kind == 'net') return;
    final List<GalleryEntry> images = <GalleryEntry>[
      for (final GalleryEntry e in _entries)
        if (e.kind == FileKind.image) e,
    ];
    if (images.isEmpty) return;
    const int cap = 400;
    final List<GalleryEntry> target = images.length > cap
        ? images.sublist(0, cap)
        : images;
    int done = 0;
    for (final GalleryEntry e in target) {
      if (!mounted) return;
      final ImageSize? size = await ImageSizeProbe.instance.size(
        e.path,
        sizeBytes: e.size,
        mtimeMs: e.mtimeMs,
      );
      done++;
      if (size != null && size.width > 0 && size.height > 0) {
        _aspects[e.path] = size.aspect;
      }
      if (done % 20 == 0 && mounted) setState(() {});
    }
    if (mounted) setState(() {});
  }

  /// 자세히 목록에 붙는 수정/생성 시각 줄.
  String _detailLine(GalleryEntry e) => formatTimesLine(
    modifiedMs: e.mtimeMs > 0 ? e.mtimeMs : null,
    createdMs: _createdMs[e.path],
  );

  /// 스크롤로 숨겨질 때 아래로 내려가는 하단 툴바(레이아웃은 그대로).
  Widget _chromeToolbar(BuildContext context, int count) {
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
      child: _toolbar(context, count),
    );
  }

  Widget _toolbar(BuildContext context, int count) {
    // 설정(보기 방식/스크롤 방향/정렬)이 바뀌면 아이콘도 바로 따라 바뀌어야 한다.
    return ListenableBuilder(
      listenable: SettingsStore.instance,
      builder: (BuildContext context, Widget? _) =>
          _toolbarContent(context, count),
    );
  }

  Widget _toolbarContent(BuildContext context, int count) {
    final SettingsStore s = SettingsStore.instance;
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _folderPrefBarSlot(context),
            if (_searching)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: TextField(
                  controller: _searchCtrl,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  onChanged: (String v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: tr('이 폴더에서 이름 검색'),
                    prefixIcon: const Icon(Icons.search),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            SizedBox(
              height: 52,
              child: Row(
                children: <Widget>[
                  // 버튼이 많아 좁은 화면에서 넘치므로 가로 스크롤로 둔다.
                  Expanded(
                    child: NotificationListener<ScrollNotification>(
                      // 툴바 가로 스크롤이 상하단 바 숨김을 건드리지 않게 막는다.
                      onNotification: (ScrollNotification _) => true,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: <Widget>[
                            _toolIcon(
                              label: tr('검색'),
                              icon: _searching ? Icons.close : Icons.search,
                              onPressed: () {
                                setState(() {
                                  _searching = !_searching;
                                  if (!_searching) {
                                    _searchCtrl.clear();
                                    _query = '';
                                  }
                                });
                              },
                            ),
                            // 로컬 소스(내 기기/SAF)에서만 폴더를 만들 수 있다.
                            if (_canMutate)
                              _toolIcon(
                                label: tr('새 폴더'),
                                icon: Icons.create_new_folder_outlined,
                                tooltip: tr('이 폴더에 새 폴더 만들기'),
                                onPressed: _actNewFolder,
                              ),
                            tileViewButton(
                              s,
                              onSelected: (_) => _syncFolderViewPrefs(),
                            ),
                            _toolIcon(
                              label: s.galleryAxis == GalleryAxis.vertical
                                  ? tr('세로 스크롤')
                                  : tr('가로 스크롤'),
                              icon: s.galleryAxis == GalleryAxis.vertical
                                  ? Icons.swap_vert
                                  : Icons.swap_horiz,
                              tooltip: s.galleryAxis == GalleryAxis.vertical
                                  ? tr('스크롤 방향: 세로 (누르면 가로)')
                                  : tr('스크롤 방향: 가로 (누르면 세로)'),
                              onPressed: () => s.setGalleryAxis(
                                s.galleryAxis == GalleryAxis.vertical
                                    ? GalleryAxis.horizontal
                                    : GalleryAxis.vertical,
                              ),
                            ),
                            PopupMenuButton<String>(
                              icon: const Icon(Icons.sort),
                              tooltip: tr('정렬'),
                              onSelected: (String v) {
                                if (v == 'asc' || v == 'desc') {
                                  _setSort(asc: v == 'asc');
                                } else {
                                  _setSort(by: _sortByForValue(v));
                                }
                              },
                              itemBuilder: (BuildContext context) =>
                                  <PopupMenuEntry<String>>[
                                    CheckedPopupMenuItem<String>(
                                      value: 'name',
                                      checked: _sortBy == LocalSortBy.name,
                                      child: Text(tr('이름')),
                                    ),
                                    CheckedPopupMenuItem<String>(
                                      value: 'size',
                                      checked: _sortBy == LocalSortBy.size,
                                      child: Text(tr('크기')),
                                    ),
                                    CheckedPopupMenuItem<String>(
                                      value: 'type',
                                      checked: _sortBy == LocalSortBy.type,
                                      child: Text(tr('종류')),
                                    ),
                                    CheckedPopupMenuItem<String>(
                                      value: 'date',
                                      checked: _sortBy == LocalSortBy.date,
                                      child: Text(tr('수정된 날짜')),
                                    ),
                                    CheckedPopupMenuItem<String>(
                                      value: 'created',
                                      checked: _sortBy == LocalSortBy.created,
                                      child: Text(tr('생성된 날짜')),
                                    ),
                                    const PopupMenuDivider(),
                                    CheckedPopupMenuItem<String>(
                                      value: 'asc',
                                      checked: _sortAsc,
                                      child: Text(tr('오름차순')),
                                    ),
                                    CheckedPopupMenuItem<String>(
                                      value: 'desc',
                                      checked: !_sortAsc,
                                      child: Text(tr('내림차순')),
                                    ),
                                  ],
                            ),
                            _toolIcon(
                              label: tr('줌 아웃'),
                              icon: Icons.zoom_out,
                              onPressed: () {
                                s.zoomOutEntries();
                                _syncFolderViewPrefs();
                              },
                            ),
                            _toolIcon(
                              label: tr('줌 인'),
                              icon: Icons.zoom_in,
                              onPressed: () {
                                s.zoomInEntries();
                                _syncFolderViewPrefs();
                              },
                            ),
                            _toolIcon(
                              label: s.galleryContentLabels
                                  ? tr('라벨 끄기')
                                  : tr('라벨 켜기'),
                              icon: s.galleryContentLabels
                                  ? Icons.label
                                  : Icons.label_off_outlined,
                              tooltip: s.galleryContentLabels
                                  ? tr('사진·동영상 라벨 끄기')
                                  : tr('사진·동영상 라벨 켜기'),
                              onPressed: () => s.setGalleryContentLabels(
                                !s.galleryContentLabels,
                              ),
                            ),
                            _toolIcon(
                              label: tr('폴더/파일 분리'),
                              icon: s.gallerySplitFolders
                                  ? Icons.folder_copy
                                  : Icons.folder_copy_outlined,
                              onPressed: () => s.setGallerySplitFolders(
                                !s.gallerySplitFolders,
                              ),
                            ),
                            _toolIcon(
                              label: _aspectTilesOn(s)
                                  ? tr('타일 모양: 원본 비율')
                                  : tr('타일 모양: 정사각형'),
                              icon: _aspectTilesOn(s)
                                  ? Icons.aspect_ratio
                                  : Icons.crop_square,
                              tooltip: _aspectTilesOn(s)
                                  ? tr('타일 모양: 정사각형으로')
                                  : tr('타일 모양: 원본 비율로'),
                              onPressed: () =>
                                  s.setGalleryAspectTiles(!_aspectTilesOn(s)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Text(
                      tr('{n}개').replaceAll('{n}', '$count'),
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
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

  /// 툴바 바로 위에 자리하는 안내 바(숨김일 때는 높이가 0으로 접힌다).
  Widget _folderPrefBarSlot(BuildContext context) {
    return AnimatedSize(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      alignment: Alignment.bottomCenter,
      child: _folderPrefBarVisible
          ? _folderPrefBar(context)
          : const SizedBox(width: double.infinity),
    );
  }

  /// '이 폴더는 {v}로 기억' 안내 바.
  Widget _folderPrefBar(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Material(
      key: const Key('folder_pref_bar'),
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 4, 0),
        child: Row(
          children: <Widget>[
            Icon(
              Icons.bookmark_added_outlined,
              size: 18,
              color: scheme.onSecondaryContainer,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                tr('이 폴더는 {v}로 기억').replaceAll('{v}', _folderPrefBarLabel),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: scheme.onSecondaryContainer,
                ),
              ),
            ),
            TextButton(
              key: const Key('folder_pref_global'),
              onPressed: _makeGlobalSort,
              child: Text(tr('전역 기본값으로도')),
            ),
            IconButton(
              key: const Key('folder_pref_close'),
              tooltip: tr('닫기'),
              icon: const Icon(Icons.close, size: 18),
              onPressed: _hideFolderPrefBar,
            ),
          ],
        ),
      ),
    );
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

/// 드래그 연속선택용 타일 사각형(화면 좌표).
class _TileRect {
  final String id;
  final Rect rect;

  const _TileRect(this.id, this.rect);
}

/// 선택모드일 때만 1.7초 꾹 누르기를 받아 두는 인식기.
///
/// 이 인식기가 아레나를 가져가면 그 포인터로는 스크롤(드래그)이 밀려
/// 끌리지 않는다. 선택모드가 아니면 아예 참가하지 않는다.
class _SelectHoldRecognizer extends LongPressGestureRecognizer {
  _SelectHoldRecognizer({required this.canStart, super.duration});

  /// 지금 아레나에 참가해도 되는지(선택모드인지).
  final bool Function() canStart;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      canStart() && super.isPointerAllowed(event);
}

String _fmtSize(int bytes) {
  if (bytes <= 0) return '';
  const List<String> units = <String>['B', 'KB', 'MB', 'GB', 'TB'];
  double v = bytes.toDouble();
  int i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  final String num = v >= 100 || i == 0
      ? v.round().toString()
      : v.toStringAsFixed(1);
  return '$num ${units[i]}';
}

/// 소스가 없을 때 보여주는 연결 안내.
class _Setup extends StatelessWidget {
  final bool busy;
  final VoidCallback onDirect;
  final VoidCallback onSaf;

  const _Setup({
    required this.busy,
    required this.onDirect,
    required this.onSaf,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
      children: <Widget>[
        const Icon(Icons.photo_library_outlined, size: 48),
        const SizedBox(height: 12),
        Text(
          tr('로컬 저장소 연결'),
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          tr('Android 11+ 보안 정책상 폴더 권한(SAF)을 부여하거나 전체 파일 접근을 허용해야 합니다.'),
          style: TextStyle(
            fontSize: 12,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: busy ? null : onDirect,
          icon: const Icon(Icons.sd_storage),
          label: Text(tr('전체 파일 접근 허용')),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: busy ? null : onSaf,
          icon: const Icon(Icons.folder_open),
          label: Text(tr('폴더 선택')),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
          ),
        ),
        if (busy)
          const Padding(
            padding: EdgeInsets.only(top: 16),
            child: Center(child: CircularProgressIndicator()),
          ),
      ],
    );
  }
}

/// 상단 경로 바. 각 세그먼트를 누르면 그 위치로 이동한다.
class _Breadcrumb extends StatelessWidget {
  final List<GalleryEntry> stack;
  final int index;

  /// 누르면 그 위치로 이동한다. null이면 이동하지 않는다(선택모드).
  final ValueChanged<int>? onGoTo;

  const _Breadcrumb({
    required this.stack,
    required this.index,
    required this.onGoTo,
  });

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<Widget> children = <Widget>[];
    for (int i = 0; i < stack.length; i++) {
      if (i > 0) {
        children.add(
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Text(
              '▸',
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        );
      }
      final bool current = i == index;
      final ValueChanged<int>? goTo = onGoTo;
      children.add(
        InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: goTo == null ? null : () => goTo(i),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Text(
              stack[i].name,
              style: TextStyle(
                fontSize: 12,
                fontWeight: current ? FontWeight.w700 : FontWeight.w400,
                color: current
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      );
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: children),
      ),
    );
  }
}

/// 폴더 타일: 내부 첫 이미지/책 표지를 배경으로, 없으면 폴더 아이콘.
class _FolderThumb extends StatelessWidget {
  final GalleryEntry entry;
  final Future<String?> cover;
  final double radius;
  final double extent;

  const _FolderThumb({
    required this.entry,
    required this.cover,
    required this.radius,
    required this.extent,
  });

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: FutureBuilder<String?>(
        future: cover,
        builder: (BuildContext context, AsyncSnapshot<String?> snap) {
          final String? path = snap.data;
          if (path == null) {
            return Container(
              color: scheme.surfaceContainerHighest,
              alignment: Alignment.center,
              child: const Icon(
                Icons.folder,
                size: 44,
                color: Color(0xFFFFB300),
              ),
            );
          }
          return Stack(
            fit: StackFit.expand,
            children: <Widget>[
              FileThumb(
                path: path,
                extent: extent,
                fit: BoxFit.cover,
                fallback: Container(
                  color: scheme.surfaceContainerHighest,
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.folder,
                    size: 44,
                    color: Color(0xFFFFB300),
                  ),
                ),
              ),
              const Positioned(
                left: 4,
                top: 4,
                child: Icon(Icons.folder, size: 18, color: Color(0xFFFFB300)),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 이미지/동영상 타일.
/// 사진 타일은 모서리 라운딩 없이 꽉 채운다(갤모드 사진 전용).
class _ImageThumb extends StatelessWidget {
  final Future<String?> path;
  final bool isVideo;
  final double radius;
  final IconData icon;
  final double extent;

  const _ImageThumb({
    required this.path,
    required this.isVideo,
    required this.radius,
    required this.icon,
    required this.extent,
  });

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    // 사진은 모서리를 깎지 않는다(설정값과 무관하게 0).
    return ClipRRect(
      borderRadius: BorderRadius.zero,
      child: ColoredBox(
        color: scheme.surfaceContainerHighest,
        child: FutureBuilder<String?>(
          future: path,
          builder: (BuildContext context, AsyncSnapshot<String?> snap) {
            final String? p = snap.data;
            if (p == null) return _placeholder(scheme);
            // 일반 사진은 [FileThumb]가 버킷 크기로 디코드하고,
            // GIF/WebP는 [FileThumb]가 AnimatedThumb에 위임해 재생 정책을 그대로 쓴다.
            return FileThumb(
              path: p,
              extent: extent,
              // 잘림 없이 원본 전체가 보이게.
              fit: BoxFit.contain,
              fallback: _placeholder(scheme),
              overlay: isVideo
                  ? const Center(
                      child: Icon(
                        Icons.play_circle_outline,
                        size: 40,
                        color: Colors.white,
                      ),
                    )
                  : null,
            );
          },
        ),
      ),
    );
  }

  Widget _placeholder(ColorScheme scheme) => Container(
    color: scheme.surfaceContainerHighest,
    alignment: Alignment.center,
    child: Icon(icon, size: 32, color: scheme.onSurfaceVariant),
  );
}

/// 책파일 타일: 첫장 표지 + 우하단 형식 라벨.
class _CoverThumb extends StatelessWidget {
  final Future<String?> cover;
  final String label;
  final double radius;
  final double extent;
  final IconData icon;

  const _CoverThumb({
    required this.cover,
    required this.label,
    required this.radius,
    required this.extent,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          FutureBuilder<String?>(
            future: cover,
            builder: (BuildContext context, AsyncSnapshot<String?> snap) {
              final String? p = snap.data;
              if (p == null) {
                return Container(
                  color: scheme.surfaceContainerHighest,
                  alignment: Alignment.center,
                  child: Icon(icon, size: 36, color: scheme.onSurfaceVariant),
                );
              }
              return FileThumb(
                path: p,
                extent: extent,
                fit: BoxFit.cover,
                fallback: Container(
                  color: scheme.surfaceContainerHighest,
                  alignment: Alignment.center,
                  child: Icon(icon, size: 36, color: scheme.onSurfaceVariant),
                ),
              );
            },
          ),
          // 확장자는 왼쪽 위에(아래쪽은 이름 라벨 자리라 겹친다).
          if (label.isNotEmpty)
            Positioned(left: 4, top: 4, child: _LabelChip(text: label)),
        ],
      ),
    );
  }
}

/// 텍스트 파일 타일: 앞부분을 고정폭으로 그린다.
class _TextThumb extends StatelessWidget {
  final Future<TextPreviewData?> text;
  final String label;
  final double radius;

  const _TextThumb({
    required this.text,
    required this.label,
    required this.radius,
  });

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        color: scheme.surfaceContainerHighest,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.all(6),
              child: FutureBuilder<TextPreviewData?>(
                future: text,
                builder:
                    (
                      BuildContext context,
                      AsyncSnapshot<TextPreviewData?> snap,
                    ) {
                      final String body = snap.data?.text ?? '';
                      if (body.trim().isEmpty) {
                        return Align(
                          alignment: Alignment.topLeft,
                          child: Text(
                            label,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        );
                      }
                      return Align(
                        alignment: Alignment.topLeft,
                        child: Text(
                          body,
                          maxLines: 12,
                          overflow: TextOverflow.clip,
                          style: TextStyle(
                            fontSize: 8,
                            height: 1.2,
                            fontFamily: 'monospace',
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      );
                    },
              ),
            ),
            if (label.isNotEmpty)
              Positioned(right: 4, bottom: 24, child: _LabelChip(text: label)),
          ],
        ),
      ),
    );
  }
}

/// APK 런처 아이콘 타일. 아이콘을 못 읽으면 기존 확장자 타일로 돌아간다.
class _ApkThumb extends StatelessWidget {
  final String path;
  final String label;
  final double radius;
  final double extent;

  const _ApkThumb({
    required this.path,
    required this.label,
    required this.radius,
    required this.extent,
  });

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: FutureBuilder<Uint8List?>(
        future: ApkIcon.load(path),
        builder: (BuildContext context, AsyncSnapshot<Uint8List?> snap) {
          final Uint8List? bytes = snap.data;
          if (bytes == null) return _OtherThumb(label: label);
          return Stack(
            fit: StackFit.expand,
            children: <Widget>[
              ColoredBox(
                color: scheme.surfaceContainerHigh,
                child: Padding(
                  padding: EdgeInsets.all(extent * 0.12),
                  child: Image.memory(
                    bytes,
                    fit: BoxFit.contain,
                    filterQuality: FilterQuality.low,
                    gaplessPlayback: true,
                    errorBuilder: (
                      BuildContext context,
                      Object error,
                      StackTrace? stack,
                    ) => _OtherThumb(label: label),
                  ),
                ),
              ),
              Positioned(left: 4, top: 4, child: _LabelChip(text: label)),
            ],
          );
        },
      ),
    );
  }
}

/// 그 밖의 파일 타일: 회색 블록 + 확장자.
class _OtherThumb extends StatelessWidget {
  final String label;

  const _OtherThumb({required this.label});

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      color: scheme.surfaceContainerHigh,
      alignment: Alignment.center,
      child: Text(
        label.isEmpty ? 'FILE' : label,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          letterSpacing: 1,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _LabelChip extends StatelessWidget {
  final String text;

  const _LabelChip({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 9,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// 옮기거나 복사할 대상 폴더를 고르는 대화상자(현재 위치에서 시작).
class _FolderPicker extends StatefulWidget {
  const _FolderPicker({
    required this.source,
    required this.startId,
    required this.title,
    this.minId,
  });

  final LocalFsSource source;
  final String startId;
  final String title;

  /// 이 폴더 위로는 올라가지 않는다(갤러리 루트).
  final String? minId;

  @override
  State<_FolderPicker> createState() => _FolderPickerState();
}

class _FolderPickerState extends State<_FolderPicker> {
  late String _cur = widget.startId;
  List<LocalEntry> _dirs = <LocalEntry>[];
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _load(_cur);
  }

  Future<void> _load(String id) async {
    setState(() {
      _cur = id;
      _busy = true;
    });
    List<LocalEntry> dirs = <LocalEntry>[];
    try {
      dirs = (await widget.source.list(id))
          .where((LocalEntry e) => e.isDir)
          .toList();
    } catch (_) {
      dirs = <LocalEntry>[];
    }
    if (!mounted) return;
    setState(() {
      _dirs = dirs;
      _busy = false;
    });
  }

  /// 한 단계 위로(루트보다 위로는 못 간다).
  String? get _upId {
    if (_cur.isEmpty) return null;
    final String up = parentOf(_cur);
    if (up.isEmpty || up == _cur) return null;
    final String? min = widget.minId;
    if (min != null && (up == min || up.length < min.length)) return min;
    return up;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 380,
        height: 380,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                IconButton(
                  key: const Key('picker_up'),
                  tooltip: tr('위로'),
                  icon: const Icon(Icons.arrow_upward),
                  onPressed: _upId == null ? null : () => _load(_upId!),
                ),
                Expanded(
                  child: Text(
                    _cur,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
            const Divider(height: 1),
            Expanded(
              child: _busy
                  ? const Center(child: CircularProgressIndicator())
                  : _dirs.isEmpty
                  ? Center(child: Text(tr('하위 폴더가 없습니다')))
                  : ListView.builder(
                      itemCount: _dirs.length,
                      itemBuilder: (BuildContext c, int i) {
                        final LocalEntry d = _dirs[i];
                        return ListTile(
                          dense: true,
                          leading: const Icon(Icons.folder_outlined),
                          title: Text(
                            d.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => _load(d.id),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('취소')),
        ),
        FilledButton(
          key: const Key('picker_ok'),
          onPressed: _cur.isEmpty
              ? null
              : () => Navigator.of(context).pop(_cur),
          child: Text(tr('여기에 두기')),
        ),
      ],
    );
  }
}
