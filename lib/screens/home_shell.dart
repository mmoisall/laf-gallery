import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_text.dart';
import '../data/gallery_request.dart';
import '../data/settings_store.dart';
import '../widgets.dart';
import '../widgets/breakpoints.dart';
import '../widgets/shell_insets.dart';
import '../widgets/tab_stack.dart';
import 'explorer_tab_root.dart';
import 'custom_screen.dart';
import 'favorites_screen.dart';
import 'history_screen.dart';
import 'home_screen.dart';

/// 상단 탭 바의 내용 높이(상태바 제외).
const double kTopTabBarHeight = 50;

/// 앱의 뼈대.
///
/// 상단에 탭 바(설정에 따라 표시되는 탭, 스와이프로 이동), 각 탭은 자기만의 화면 스택을
/// 들고 있어 뒤로가기/앞으로가기가 탭 안에서 움직인다. 안드로이드
/// 뒤로가기는 활성 탭의 스택을 먼저 되돌리고, 탭 루트에서는 직전에 보던
/// 탭으로 돌아간다.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  /// 스크롤 방향에 따라 상단 탭 바를 감추는 공용 컨트롤러.
  final ScrollChromeController _chrome = ScrollChromeController();

  late final PageController _pages;

  /// 탭별 화면 스택.
  final Map<String, TabStack> _stacks = <String, TabStack>{};

  /// 홈에서 탐색기(갤러리모드)로 보내는 열기 요청.
  GalleryRequest? _explorerRequest;

  /// 앱 종료 안내를 띄운 시각(두 번 누르면 종료).
  int _exitArmedAt = 0;

  List<String> get _tabs => SettingsStore.instance.visibleTabs;

  String get _currentTabId {
    final List<String> tabs = _tabs;
    if (_index < 0 || _index >= tabs.length) return AppTab.home;
    return tabs[_index];
  }

  @override
  void initState() {
    super.initState();
    _index = _initialIndex();
    _pages = PageController(initialPage: _index);
    SettingsStore.instance.addListener(_onSettings);
    // 스크롤로 탭 바가 숨겨지면 셸도 다시 그려야 한다.
    _chrome.addListener(_onChromeChanged);
    // 브라우저처럼: 하드웨어 앞으로/뒤로 키(삼성 기본 입력·마우스 앞뒤 버튼·
    // Alt+←/→)를 지금 탭의 스택으로 보낸다.
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
  }

  /// 하드웨어 키에서 브라우저식 앞/뒤 이동을 처리한다.
  bool _onHardwareKey(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return false;
    final LogicalKeyboardKey key = event.logicalKey;
    final bool alt = HardwareKeyboard.instance.isAltPressed;
    final bool isForward =
        key == LogicalKeyboardKey.browserForward ||
        (alt && key == LogicalKeyboardKey.arrowRight);
    if (isForward) {
      _handleForward();
      return true;
    }
    if (key == LogicalKeyboardKey.browserBack ||
        (alt && key == LogicalKeyboardKey.arrowLeft)) {
      unawaited(
        _handleBack().then((bool exitApp) {
          if (exitApp) unawaited(SystemNavigator.pop());
        }),
      );
      return true;
    }
    return false;
  }

  /// 앞으로가기: 화면이 자기 내부 이동을 먼저 처리하고, 아니면 탭 스택을 쓴다.
  void _handleForward() {
    if (_tabs.isEmpty) return;
    final TabStack stack = _stackFor(_currentTabId);
    if (stack.interceptForward?.call() ?? false) return;
    stack.forward();
  }

  void _onChromeChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    SettingsStore.instance.setLastTabId(_currentTabId);
    SettingsStore.instance.removeListener(_onSettings);
    for (final TabStack s in _stacks.values) {
      s.dispose();
    }
    _pages.dispose();
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    _chrome.removeListener(_onChromeChanged);
    _chrome.dispose();
    super.dispose();
  }

  int _initialIndex() {
    final List<String> tabs = _tabs;
    final SettingsStore s = SettingsStore.instance;
    final String wanted = s.startWithLastTab ? s.lastTabId : s.startTabId;
    final int i = tabs.indexOf(wanted);
    return i < 0 ? 0 : i;
  }

  void _onSettings() {
    final List<String> tabs = _tabs;
    // 사라진 탭의 스택은 정리한다.
    final Set<String> alive = tabs.toSet();
    for (final String id in _stacks.keys.toList()) {
      if (!alive.contains(id)) {
        _stacks.remove(id)?.dispose();
      }
    }
    final int max = tabs.length - 1;
    final int next = _index.clamp(0, max < 0 ? 0 : max);
    if (next != _index) {
      setState(() => _index = next);
    } else if (mounted) {
      setState(() {});
    }
  }

  TabStack _stackFor(String tabId) {
    final TabStack? existing = _stacks[tabId];
    if (existing != null) return existing;
    final TabStack stack = TabStack(_rootScreen(tabId));
    // 스택이 바뀌면(밀어 넣기/되돌리기) 상단 탭 바 노출 여부가 달라진다.
    stack.addListener(_onStackChanged);
    _stacks[tabId] = stack;
    return stack;
  }

  void _onStackChanged() {
    if (mounted) setState(() {});
  }

  /// 탭 버튼 더블클릭: 그 탭으로 넘어가면서 겹쳐 있는 화면을 모두 닫는다.
  ///
  /// 이미 그 탭이면 스택만 기본화면까지 되돌리고, 스택이 이미 비어 있으면
  /// 아무 일도 하지 않는다.
  void _resetTab(int i) {
    final List<String> tabs = _tabs;
    if (i < 0 || i >= tabs.length) return;
    if (i != _index) _selectTab(i);
    final TabStack stack = _stackFor(tabs[i]);
    while (stack.pop()) {
      // 루트까지 되돌린다.
    }
  }

  void _selectTab(int i) {
    final List<String> tabs = _tabs;
    if (i < 0 || i >= tabs.length) return;
    _chrome.show();
    setState(() => _index = i);
    SettingsStore.instance.setLastTabId(tabs[i]);
    if (_pages.hasClients) {
      _pages.animateToPage(
        i,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    }
  }

  void _onPageChanged(int i) {
    if (i == _index) return;
    _chrome.show();
    setState(() => _index = i);
    SettingsStore.instance.setLastTabId(_tabs[i]);
  }

  void _openInExplorer(GalleryRequest request) {
    final int i = _tabs.indexOf(AppTab.explorer);
    if (i < 0) return;
    // 새 위치에서 시작하도록 스택을 루트로 되돌리고, 그 루트가 요청을 받는다.
    _explorerRequest = request;
    final Widget root = _rootScreen(AppTab.explorer);
    _stackFor(AppTab.explorer).resetTo(root);
    _selectTab(i);
  }

  /// 활성 탭에서 뒤로가기 한 번을 처리한다. 앱을 닫아야 하면 true.
  Future<bool> _handleBack() async {
    final TabStack stack = _stackFor(_currentTabId);
    if (stack.interceptBack?.call() ?? false) return false;
    // 탭 루트일 때만 루트 화면의 내부 이동(폴더 상위 등)을 되돌린다.
    if (stack.isAtRoot && (stack.rootBack?.call() ?? false)) return false;
    if (stack.pop()) return false;

    // 더 뒤로 갈 곳이 없으면 홈 탭으로 돌아간다(설정, 기본 켜짐).
    if (SettingsStore.instance.backToHome &&
        _currentTabId != AppTab.home &&
        _tabs.contains(AppTab.home)) {
      _selectTab(_tabs.indexOf(AppTab.home));
      return false;
    }

    final NavigatorState nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
      return false;
    }

    final int now = DateTime.now().millisecondsSinceEpoch;
    if (now - _exitArmedAt < 2000) return true;
    _exitArmedAt = now;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(tr('한 번 더 누르면 종료합니다')),
        duration: const Duration(seconds: 2),
      ),
    );
    return false;
  }

  Widget _rootScreen(String tabId) {
    switch (tabId) {
      case AppTab.home:
        return HomeScreen(onOpenInExplorer: _openInExplorer);
      case AppTab.explorer:
        final GalleryRequest? request = _explorerRequest;
        if (request != null) _explorerRequest = null;
        return ExplorerTabRoot(
          // 요청이 바뀌면 상태도 새로 만들어야 한다(폴더 갤러리 ↔ 기기 사진).
          key: ValueKey<String>(
            'explorer-root:${request?.scope.name}:${request?.path ?? ''}',
          ),
          chrome: _chrome,
          initial: request,
        );
      case AppTab.history:
        return const HistoryScreen();
      case AppTab.favorites:
        return const FavoritesScreen();
      case AppTab.custom:
        return const CustomScreen();
      default:
        return const FavoritesScreen();
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<String> tabs = _tabs;
    final int index = _index.clamp(0, tabs.isEmpty ? 0 : tabs.length - 1);
    final TabStack? activeStack = tabs.isEmpty ? null : _stackFor(tabs[index]);
    final bool rootOnly = activeStack == null || activeStack.isAtRoot;
    final bool rail =
        tabs.length > 1 &&
        windowClassOf(MediaQuery.sizeOf(context).width).isExpanded;
    // 가로 스크롤 갤러리에서는 탭 스와이프를 끈다. 가로 스크롤을 끝(offset 0)
    // 까지 민 뒤 한 번 더 오른쪽으로 밀면 PageView가 그 제스처를 가져가 탭이
    // 바뀌던 문제를 막는다(탭 이동은 탭 바/레일로).
    final bool horizontalGallery =
        tabs.isNotEmpty &&
        tabs[index] == AppTab.explorer &&
        SettingsStore.instance.galleryAxis == GalleryAxis.horizontal;
    final bool swipeEnabled =
        tabs.isNotEmpty &&
        rootOnly &&
        !_chrome.swipeBlocked &&
        !horizontalGallery;

    final Widget tabArea = NotificationListener<ScrollNotification>(
      onNotification: (ScrollNotification n) {
        // 탭 스와이프(PageView 자신, depth 0)는 바 상태에 영향을 주지 않는다.
        if (n.depth == 0) return false;
        return _chrome.handle(n);
      },
      child: Stack(
        children: <Widget>[
          // 각 화면은 탭 바 높이를 스스로 여백으로 잡는다(ShellInsets).
          // 바는 오버레이라 레이아웃 공간을 차지하지 않으므로 화면이
          // 밀리거나 빈 띠가 남지 않는다.
          Positioned.fill(
            child: PageView(
              controller: _pages,
              physics: swipeEnabled
                  ? const PageScrollPhysics()
                  : const NeverScrollableScrollPhysics(),
              onPageChanged: _onPageChanged,
              children: <Widget>[
                for (final String id in tabs)
                  _TabPage(
                    stack: _stackFor(id),
                    openInExplorer: _openInExplorer,
                    stripHeight: rail ? 0 : kTopTabBarHeight,
                  ),
              ],
            ),
          ),
          // 탭 바는 화면 위에 겹쳐 그리고, 숨을 때는 위로 밀어 올린다.
          if (rootOnly && !rail)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: _TopTabBar(
                tabs: tabs,
                index: index,
                onSelect: _selectTab,
                onDoubleTap: _resetTab,
                chrome: _chrome,
              ),
            ),
        ],
      ),
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) async {
        if (didPop) return;
        if (await _handleBack()) {
          await SystemNavigator.pop();
        }
      },
      child: Scaffold(
        body: rail
            ? Row(
                children: <Widget>[
                  _TabRail(tabs: tabs, index: index, onSelect: _selectTab),
                  Expanded(child: tabArea),
                ],
              )
            : tabArea,
      ),
    );
  }
}

/// 확장 폭(≥900dp)에서 상단 탭 바를 대신하는 내비게이션 레일.
class _TabRail extends StatelessWidget {
  final List<String> tabs;
  final int index;
  final ValueChanged<int> onSelect;

  const _TabRail({
    required this.tabs,
    required this.index,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    // 프리셋 배경(라이트/다크·색 틴트)을 따라간다. 기본 프리셋은 surface와 같다.
    final Color background = Theme.of(context).scaffoldBackgroundColor;
    return SafeArea(
      right: false,
      child: Material(
        color: background,
        child: SizedBox(
          width: kNavigationRailWidth,
          child: NavigationRail(
            selectedIndex: index,
            labelType: NavigationRailLabelType.all,
            backgroundColor: background,
            onDestinationSelected: onSelect,
            destinations: <NavigationRailDestination>[
              for (final String id in tabs)
                NavigationRailDestination(
                  icon: Icon(_tabMeta(id).icon),
                  selectedIcon: Icon(_tabMeta(id).selected),
                  label: Text(_tabMeta(id).label),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 탭 하나의 화면 스택을 그린다. 스택에 쌓인 화면은 모두 살려 둔다.
class _TabPage extends StatefulWidget {
  final TabStack stack;

  /// 셸이 위에 겹치는 탭 바(또는 레일 모드면 0) 높이.
  final double stripHeight;

  /// 셸의 탐색기 탭으로 위치를 넘기는 도구(미리보기가 받아 쓴다).
  final void Function(GalleryRequest request) openInExplorer;

  const _TabPage({
    required this.stack,
    required this.openInExplorer,
    required this.stripHeight,
  });

  @override
  State<_TabPage> createState() => _TabPageState();
}

class _TabPageState extends State<_TabPage>
    with AutomaticKeepAliveClientMixin<_TabPage> {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return TabStackScope(
      stack: widget.stack,
      child: ListenableBuilder(
        listenable: widget.stack,
        builder: (BuildContext context, Widget? _) => ShellNavigator(
          openInExplorer: widget.openInExplorer,
          child: ShellInsets(
            // 탭 루트 화면만 탭 바 아래에서 시작한다. 밀려 올라간 화면은
            // 전체 화면을 쓴다(바도 숨겨져 있다).
            stripHeight: widget.stack.isAtRoot ? widget.stripHeight : 0,
            child: IndexedStack(
              index: widget.stack.index,
              children: widget.stack.entries,
            ),
          ),
        ),
      ),
    );
  }
}

/// 화면 위에 겹쳐 그리는 탭 바. 스크롤로 숨을 때 위로 밀어 올린다.
class _TopTabBar extends StatelessWidget {
  final List<String> tabs;
  final int index;
  final ValueChanged<int> onSelect;
  final ValueChanged<int> onDoubleTap;
  final ScrollChromeController chrome;

  const _TopTabBar({
    required this.tabs,
    required this.index,
    required this.onSelect,
    required this.onDoubleTap,
    required this.chrome,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: chrome,
      builder: (BuildContext context, Widget? child) => ClipRect(
        child: AnimatedSlide(
          offset: chrome.visible ? Offset.zero : const Offset(0, -1),
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          child: child,
        ),
      ),
      child: Material(
        // 프리셋 배경(틴트·최밝 등)이 탭 바에도 적용되게 스캐폴드 색을 따른다.
        color: Theme.of(context).scaffoldBackgroundColor,
        child: SafeArea(
          bottom: false,
          child: SizedBox(
            height: kTopTabBarHeight,
            child: Row(
              children: <Widget>[
                for (int i = 0; i < tabs.length; i++)
                  Expanded(
                    child: _TabButton(
                      meta: _tabMeta(tabs[i]),
                      selected: i == index,
                      onTap: () => onSelect(i),
                      onDoubleTap: () => onDoubleTap(i),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TabButton extends StatefulWidget {
  final _TabMeta meta;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;

  const _TabButton({
    required this.meta,
    required this.selected,
    required this.onTap,
    required this.onDoubleTap,
  });

  @override
  State<_TabButton> createState() => _TabButtonState();
}

class _TabButtonState extends State<_TabButton> {
  /// 두 번 누름으로 볼 시간(ms). GestureDetector의 더블탭을 쓰면 탭이 그만큼
  /// 늦게 처리되므로(탭 인식 경합), 포인터 입력만 보고 직접 판단한다.
  ///
  /// 시각은 이벤트의 timeStamp를 쓴다(테스트에서도 결정적으로 동작).
  static const Duration _doubleTapWindow = Duration(milliseconds: 400);

  Duration? _lastTap;

  void _onPointerDown(PointerDownEvent e) {
    final Duration? last = _lastTap;
    final Duration t = e.timeStamp;
    final Duration gap = last == null ? Duration.zero : t - last;
    final bool isDouble =
        last != null && gap >= Duration.zero && gap <= _doubleTapWindow;
    _lastTap = isDouble ? null : t;
    if (isDouble) widget.onDoubleTap();
  }

  @override
  Widget build(BuildContext context) {
    final _TabMeta meta = widget.meta;
    final bool selected = widget.selected;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Color color = selected ? scheme.primary : scheme.onSurfaceVariant;
    return Listener(
      onPointerDown: _onPointerDown,
      child: InkWell(
        onTap: widget.onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(selected ? meta.selected : meta.icon, size: 22, color: color),
            const SizedBox(height: 2),
            Text(
              meta.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                // 설정의 탭 라벨 크기 배율을 반영한다(1.0이 기본 = 현재 모습).
                fontSize: 11 * SettingsStore.instance.tabLabelScale,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TabMeta {
  final IconData icon;
  final IconData selected;
  final String label;

  const _TabMeta(this.icon, this.selected, this.label);
}

_TabMeta _tabMeta(String id) => switch (id) {
  AppTab.home => _TabMeta(Icons.home_outlined, Icons.home, tr('홈')),
  AppTab.explorer => _TabMeta(Icons.folder_outlined, Icons.folder, tr('탐색기')),
  AppTab.history => _TabMeta(Icons.history_outlined, Icons.history, tr('히스토리')),
  AppTab.favorites => _TabMeta(Icons.star_border, Icons.star, tr('즐겨찾기')),
  _ => _TabMeta(Icons.tune_outlined, Icons.tune, tr('커스텀')),
};
