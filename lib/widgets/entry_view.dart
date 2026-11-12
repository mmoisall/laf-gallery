import 'package:flutter/material.dart';

import '../data/app_text.dart';
import '../data/settings_store.dart';
import '../widgets.dart';
import 'label_contrast_scope.dart';

/// 경로에서 바로 위 조상 폴더 이름을 뽑는다(예: '/a/b/c.jpg' → 'b').
///
/// 조상이 없으면 빈 문자열. 구분자는 `/`와 `\` 모두 허용한다.
String ancestorLabel(String path) {
  final List<String> parts = path
      .replaceAll('\\', '/')
      .split('/')
      .where((String p) => p.isNotEmpty)
      .toList(growable: false);
  if (parts.length < 2) return '';
  return parts[parts.length - 2];
}

/// 목록에 표시할 항목.
class EntryItem {
  final String id;
  final String title;
  final String? subtitle;

  /// 그리드 타일 안에 넣을 썸네일/아이콘(옵션).
  final Widget? thumb;

  /// 스태거드 배치용 세로/가로 비(기본 1).
  final double aspect;

  /// 같은 값끼리 그룹 헤더로 묶인다(예: 조상 폴더 이름). null이면 그룹 없음.
  final String? group;

  /// 자세히 목록에서 [subtitle] 아래에 작게 붙는 줄(예: 수정/생성 시각).
  final String? detail;
  final bool selected;

  /// 타일 위에 이름/날짜 라벨을 그릴지(줌이 깊으면 끈다).
  final bool showLabel;

  /// 라벨 배경 밝기를 재는 데 쓸 파일 경로(없으면 반전 판단을 건너뛴다).
  final String? thumbPath;

  /// 자세히/간결 목록에서 행 오른쪽에 붙는 위젯(예: 메뉴 버튼).
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const EntryItem({
    required this.id,
    required this.title,
    this.subtitle,
    this.thumb,
    this.aspect = 1,
    this.group,
    this.detail,
    this.selected = false,
    this.showLabel = true,
    this.thumbPath,
    this.trailing,
    this.onTap,
    this.onLongPress,
  });
}

const double _kGap = 3;
const EdgeInsets _kGridPadding = EdgeInsets.all(3);

/// 격자 기본 여백에 바가 덮는 만큼([scrollPadding])을 더한다.
EdgeInsets _gridPad(EdgeInsets extra) => EdgeInsets.fromLTRB(
      extra.left + _kGridPadding.left,
      extra.top + _kGridPadding.top,
      extra.right + _kGridPadding.right,
      extra.bottom + _kGridPadding.bottom,
    );

/// 미로딩 자리 항목의 id 접두사(썸네일 대신 빈 칸으로 그린다).
const String _kPendingIdPrefix = '\u0000pending:';

bool _isPendingId(String id) => id.startsWith(_kPendingIdPrefix);

/// 목록 끝에 미로딩 자리를 덧붙인다(정사각·그룹 없음 → 마지막 실행에 붙는다).
List<EntryItem> _withPending(List<EntryItem> items, int count) {
  if (count <= 0) return items;
  return <EntryItem>[
    ...items,
    for (int i = 0; i < count; i++)
      EntryItem(id: '$_kPendingIdPrefix$i', title: '', aspect: 1, showLabel: false),
  ];
}

/// 비율을 1(정사각)로 고정한 사본. 이미 정사각이면 그대로 돌려준다.
EntryItem _squared(EntryItem it) {
  if (it.aspect == 1) return it;
  return EntryItem(
    id: it.id,
    title: it.title,
    subtitle: it.subtitle,
    thumb: it.thumb,
    aspect: 1,
    group: it.group,
    detail: it.detail,
    selected: it.selected,
    showLabel: it.showLabel,
    thumbPath: it.thumbPath,
    trailing: it.trailing,
    onTap: it.onTap,
    onLongPress: it.onLongPress,
  );
}

/// 모든 항목의 비율을 1로 맞춘 목록(이미 정사각뿐이면 원본을 그대로 돌려준다).
///
/// 팩커는 [flowAspect]로 항목의 비율을 읽으므로, 팩커 내부를 건드리지 않고
/// 입력 비율만 통제하는 지점이 여기다.
List<EntryItem> _squaredAspects(List<EntryItem> items) {
  if (items.every((EntryItem e) => e.aspect == 1)) return items;
  return <EntryItem>[for (final EntryItem e in items) _squared(e)];
}

/// 보기 모드에 따라 목록을 그리는 공용 위젯.
class EntryView extends StatelessWidget {
  final List<EntryItem> items;
  final EntryViewMode mode;
  final int columns; // 1..24

  final Widget? empty;

  /// 타일(그리드/스태거드) 안에 그릴 썸네일. extent는 타일 한 변(논리 px).
  final Widget Function(EntryItem item, double extent)? thumbBuilder;

  /// 아직 불러오지 않은 항목 수. 목록 끝에 같은 크기의 빈 자리로 깔아둔다.
  final int pendingCount;

  final VoidCallback? onZoomOut;
  final VoidCallback? onZoomIn;

  /// 부모 스크롤 안에 넣을 때 true로 둔다(자체 스크롤 비활성).
  final bool shrinkWrap;

  /// 스크러버를 잡는 동안처럼 사용자 스크롤을 잠글지.
  final bool scrollLocked;

  /// 타일 모서리 라운딩(0이면 각진 모양).
  final double tileRadius;

  /// 라벨(이름/부제) 글자 크기 배율(1 = 기본).
  final double labelFontScale;

  /// 타일이 밝으면 라벨 글자색을 뒤집을지(옵션).
  final bool invertLabelOnBright;

  /// 스크롤 내용 안쪽 여백(위/아래 바가 덮는 만큼).
  ///
  /// 레이아웃이 아니라 스크롤 내용의 여백이라, 바가 숨겨져도 스크롤 위치나
  /// 내용 위치가 밀리지 않는다(스크롤과 함께 사라진다).
  final EdgeInsets scrollPadding;

  /// 스크롤 컨트롤러(특정 항목으로 이동할 때 쓴다). 없으면 스스로 만든다.
  final ScrollController? controller;

  /// 목록 스크롤 방향(사진 갤러리와 같은 설정을 쓴다).
  final Axis axis;

  /// 엇갈림 배치 방식.
  final StaggerKind staggerKind;

  /// 타일 모양을 항목의 원본 비율([EntryItem.aspect])에 따라 바꿀지.
  ///
  /// - `true`: 모든 모드에서 비율을 따른다(grid 모드도 정사각 격자 대신
  ///   비율을 따르는 세로 메이슨리로 배치).
  /// - `false`: 모든 모드를 정사각(1:1)으로 그린다.
  /// - `null`(기본): **자동** — 기존 동작 그대로. grid는 정사각, 나머지
  ///   (staggered/detail/compact)는 비율을 따른다.
  final bool? aspectTiles;

  /// 타일(목록 모드에서는 한 줄)에 붙일 키. 없으면 [EntryItem.id] 키를 쓴다.
  ///
  /// 부모가 항목별 [GlobalKey]를 넘기면 그 키로 타일의 화면 사각형을 얻을 수
  /// 있다(드래그 연속선택의 히트테스트, 특정 항목으로 스크롤에 쓴다).
  final Key? Function(EntryItem item)? tileKey;

  const EntryView({
    super.key,
    required this.items,
    required this.mode,
    this.columns = 4,
    this.empty,
    this.thumbBuilder,
    this.pendingCount = 0,
    this.tileKey,
    this.onZoomOut,
    this.onZoomIn,
    this.shrinkWrap = false,
    this.scrollLocked = false,
    this.tileRadius = 6,
    this.labelFontScale = 1,
    this.invertLabelOnBright = false,
    this.scrollPadding = EdgeInsets.zero,
    this.controller,
    this.axis = Axis.vertical,
    this.staggerKind = StaggerKind.vertical,
    this.aspectTiles,
  });

  int get _cols => columns < 1 ? 1 : (columns > 24 ? 24 : columns);

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return _maybePinch(
        empty ?? Center(child: Text(tr('항목이 없습니다'))),
      );
    }
    return _maybePinch(
      LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final bool horizontal = axis == Axis.horizontal;
          // 가로 스크롤에서 위/아래 바 여백은 '스크롤 내용 여백'이 아니라
          // 뷰포트(교차축)를 줄여야 한다. 그래야 열 높이가 실제 가용 높이에
          // 맞고, 첫 행이 앱바 밑으로 숨거나 하단 바를 넘지 않는다.
          final EdgeInsets crossPad = horizontal
              ? EdgeInsets.only(
                  top: scrollPadding.top,
                  bottom: scrollPadding.bottom,
                )
              : EdgeInsets.zero;
          final EdgeInsets contentPad = horizontal
              ? EdgeInsets.only(
                  left: scrollPadding.left,
                  right: scrollPadding.right,
                )
              : scrollPadding;
          final double crossExtent = horizontal
              ? constraints.maxHeight - crossPad.vertical
              : constraints.maxWidth;
          final Widget view = switch (mode) {
            EntryViewMode.grid => _buildGrid(
              context,
              contentPad,
              crossExtent,
            ),
            EntryViewMode.staggered => _buildStaggered(
              context,
              contentPad,
              crossExtent,
            ),
            EntryViewMode.detail => _buildDetail(context, contentPad),
            EntryViewMode.compact => _buildCompact(context, contentPad),
          };
          return crossPad == EdgeInsets.zero
              ? view
              : Padding(padding: crossPad, child: view);
        },
      ),
    );
  }

  Widget _maybePinch(Widget child) {
    if (onZoomIn == null && onZoomOut == null) return child;
    return _PinchZoom(
      onZoomIn: onZoomIn,
      onZoomOut: onZoomOut,
      child: child,
    );
  }

  // --- grid ---------------------------------------------------------------

  Widget _buildGrid(
    BuildContext context,
    EdgeInsets pad,
    double crossExtent,
  ) {
    // 원본 비율 타일이면 정사각 격자 대신 비율을 따르는 세로 메이슨리로 그린다.
    if (aspectTiles == true) {
      return _buildStaggered(
        context,
        pad,
        crossExtent,
        kind: StaggerKind.vertical,
      );
    }
    final List<EntryItem> listed = _withPending(items, pendingCount);
    final List<_GroupRun> runs = _groupRuns(listed);
    final bool grouped = runs.any((_GroupRun r) => r.label != null);
    if (!grouped) {
      return CustomScrollView(
        controller: controller,
        scrollDirection: axis,
        shrinkWrap: shrinkWrap,
        physics: (shrinkWrap || scrollLocked)
            ? const NeverScrollableScrollPhysics()
            : null,
        slivers: <Widget>[
          SliverPadding(
            padding: _gridPad(pad),
            sliver: SliverGrid.builder(
              gridDelegate: _gridDelegate(_cols),
              itemCount: listed.length,
              itemBuilder: (BuildContext c, int i) => _tile(
                context,
                listed[i],
                _approxExtent(crossExtent, pad),
              ),
            ),
          ),
        ],
      );
    }
    return CustomScrollView(
      controller: controller,
      scrollDirection: axis,
      shrinkWrap: shrinkWrap,
      physics: (shrinkWrap || scrollLocked)
            ? const NeverScrollableScrollPhysics()
            : null,
      slivers: <Widget>[
        if (pad.top > 0)
          SliverToBoxAdapter(
              child: SizedBox(height: pad.top)),
        for (final _GroupRun run in runs) ...<Widget>[
          if (run.label != null)
            SliverToBoxAdapter(child: _GroupHeader(label: run.label!)),
          SliverPadding(
            padding: EdgeInsets.zero,
            sliver: SliverGrid.builder(
              gridDelegate: _gridDelegate(_cols),
              itemCount: run.items.length,
              itemBuilder: (BuildContext c, int i) => _tile(
                context,
                run.items[i],
                _approxExtent(crossExtent, pad),
              ),
            ),
          ),
        ],
        if (pad.bottom > 0)
          SliverToBoxAdapter(
              child: SizedBox(height: pad.bottom)),
      ],
    );
  }

  /// 화면 교차축 기준 타일 한 변(논리 px). 썸네일 디코드 크기 힌트로 쓴다.
  double _approxExtent(double crossExtent, EdgeInsets pad) {
    final bool vertical = axis == Axis.vertical;
    final double crossPad = vertical ? pad.horizontal : pad.vertical;
    final double gridPad =
        vertical ? _kGridPadding.horizontal : _kGridPadding.vertical;
    final double w =
        crossExtent - crossPad - gridPad - _kGap * (_cols - 1);
    return w <= 0 ? 1 : w / _cols;
  }

  SliverGridDelegate _gridDelegate(int cols) =>
      SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: cols,
        mainAxisSpacing: _kGap,
        crossAxisSpacing: _kGap,
        childAspectRatio: 1,
      );

  // --- staggered ----------------------------------------------------------

  Widget _buildStaggered(
    BuildContext context,
    EdgeInsets pad,
    double crossExtent, {
    StaggerKind? kind,
  }) {
    final StaggerKind flowKind = kind ?? staggerKind;
    // 정사각 모드면 비율을 1로 맞춰 엇갈려도 모양이 정사각이 되게 한다.
    List<EntryItem> listed = _withPending(items, pendingCount);
    if (aspectTiles == false) listed = _squaredAspects(listed);
    final List<_GroupRun> runs = _groupRuns(listed);
    final bool grouped = runs.any((_GroupRun r) => r.label != null);
    final double flowWidth = _flowWidth(crossExtent, pad);
    if (!grouped) {
      return CustomScrollView(
        controller: controller,
        scrollDirection: axis,
        shrinkWrap: shrinkWrap,
        physics: (shrinkWrap || scrollLocked)
            ? const NeverScrollableScrollPhysics()
            : null,
        slivers: <Widget>[
          SliverPadding(
            padding: _gridPad(pad),
            sliver: _StaggeredSliver(
              items: listed,
              columns: _cols,
              flowWidth: flowWidth,
              axis: axis,
              kind: flowKind,
              buildTile: (EntryItem it, double extent) => _tile(context, it, extent),
            ),
          ),
        ],
      );
    }
    return CustomScrollView(
      controller: controller,
      scrollDirection: axis,
      shrinkWrap: shrinkWrap,
      physics: (shrinkWrap || scrollLocked)
            ? const NeverScrollableScrollPhysics()
            : null,
      slivers: <Widget>[
        if (pad.top > 0)
          SliverToBoxAdapter(
              child: SizedBox(height: pad.top)),
        for (final _GroupRun run in runs) ...<Widget>[
          if (run.label != null)
            SliverToBoxAdapter(child: _GroupHeader(label: run.label!)),
          SliverPadding(
            padding: _kGridPadding,
            sliver: _StaggeredSliver(
              items: run.items,
              columns: _cols,
              flowWidth: flowWidth,
              axis: axis,
              kind: flowKind,
              buildTile: (EntryItem it, double extent) => _tile(context, it, extent),
            ),
          ),
        ],
        if (pad.bottom > 0)
          SliverToBoxAdapter(
              child: SizedBox(height: pad.bottom)),
      ],
    );
  }

  /// 흐름 공간의 교차축 길이(스크롤 축과 수직 방향의 여유 px).
  ///
  /// 세로 스크롤이면 화면 폭, 가로 스크롤이면 바 사이의 실제 가용 높이에서
  /// 패딩을 뺀 값이다(이미 줄어든 뷰포트가 기준).
  double _flowWidth(double crossExtent, EdgeInsets pad) {
    final bool vertical = axis == Axis.vertical;
    final double crossPad = vertical ? pad.horizontal : pad.vertical;
    final double gridPad =
        vertical ? _kGridPadding.horizontal : _kGridPadding.vertical;
    final double v = crossExtent - crossPad - gridPad;
    return v > 0 ? v : 1;
  }

  // --- detail -------------------------------------------------------------

  Widget _buildDetail(BuildContext context, EdgeInsets pad) {
    // 행 목록(헤더+항목)만 먼저 만들고 위젯은 보이는 행만 만든다.
    final List<_Row> rows = _rows();
    final bool horizontal = axis == Axis.horizontal;
    final double rowWidth = MediaQuery.sizeOf(context).width;
    return ListView.builder(
      controller: controller,
      scrollDirection: axis,
      shrinkWrap: shrinkWrap,
      padding: pad,
      physics: (shrinkWrap || scrollLocked)
            ? const NeverScrollableScrollPhysics()
            : null,
      itemCount: rows.length,
      itemBuilder: (BuildContext context, int i) {
        final _Row row = rows[i];
        final String? label = row.label;
        if (label != null) {
          return horizontal
              ? SizedBox(width: rowWidth, child: _GroupHeader(label: label))
              : _GroupHeader(label: label);
        }
        final EntryItem it = row.item!;
        final Widget tile = _keyed(it, ListTile(
          dense: true,
          leading: _listThumb(context, it, 48,
              const Icon(Icons.insert_drive_file_outlined)),
          title: Text(it.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: (it.subtitle == null && it.detail == null)
              ? null
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (it.subtitle != null)
                      Text(it.subtitle!,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                    if (it.detail != null)
                      Text(
                        it.detail!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
          trailing: it.trailing ??
              (it.selected
                  ? Icon(Icons.check_circle,
                      size: 20, color: Theme.of(context).colorScheme.primary)
                  : null),
          onTap: it.onTap,
          onLongPress: it.onLongPress,
        ));
        return horizontal ? SizedBox(width: rowWidth, child: tile) : tile;
      },
    );
  }

  // --- compact ------------------------------------------------------------

  Widget _buildCompact(BuildContext context, EdgeInsets pad) {
    final ThemeData theme = Theme.of(context);
    final List<_Row> rows = _rows();
    final bool horizontal = axis == Axis.horizontal;
    final double rowWidth = MediaQuery.sizeOf(context).width;
    return ListView.builder(
      controller: controller,
      scrollDirection: axis,
      shrinkWrap: shrinkWrap,
      padding: pad,
      physics: (shrinkWrap || scrollLocked)
            ? const NeverScrollableScrollPhysics()
            : null,
      itemCount: rows.length,
      itemBuilder: (BuildContext context, int i) {
        final _Row row = rows[i];
        final String? label = row.label;
        if (label != null) {
          return horizontal
              ? SizedBox(width: rowWidth, child: _GroupHeader(label: label))
              : _GroupHeader(label: label);
        }
        final EntryItem it = row.item!;
        final Widget tile = _keyed(it, SizedBox(
          height: 40,
          child: InkWell(
            onTap: it.onTap,
            onLongPress: it.onLongPress,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: <Widget>[
                  _listThumb(context, it, 24,
                      const Icon(Icons.insert_drive_file_outlined, size: 16)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      it.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  if (it.subtitle != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Text(
                        it.subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  if (it.selected)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Icon(Icons.check,
                          size: 16, color: theme.colorScheme.primary),
                    ),
                  if (it.trailing != null) it.trailing!,
                ],
              ),
            ),
          ),
        ));
        return horizontal ? SizedBox(width: rowWidth, child: tile) : tile;
      },
    );
  }

  /// 헤더/항목을 섞은 행 목록(자세히·간결 목록용).
  List<_Row> _rows() {
    final List<_Row> rows = <_Row>[];
    String? last;
    bool first = true;
    for (final EntryItem it in items) {
      if (first || it.group != last) {
        first = false;
        last = it.group;
        if (it.group != null) rows.add(_Row.header(it.group!));
      }
      rows.add(_Row.item(it));
    }
    return rows;
  }

  // --- 공통 ---------------------------------------------------------------

  /// 항목 타일(또는 목록 한 줄)에 부모가 준 키([tileKey])를 붙인다.
  ///
  /// 키가 없으면 그대로 둔다(기본 키는 각 모드에서 이미 붙인다).
  Widget _keyed(EntryItem item, Widget tile) {
    // 항목 id 키는 항상 유지한다(테스트·기존 호출부가 이 키로 타일을 찾는다).
    final Widget inner = KeyedSubtree(key: ValueKey<String>(item.id), child: tile);
    final Key? key = tileKey?.call(item);
    return key == null ? inner : KeyedSubtree(key: key, child: inner);
  }

  /// 타일 본체에 부모가 준 키(있으면)를 바깥에 씌운다.
  ///
  /// 항목 id 키는 타일 자체에 남으므로 둘 다로 찾을 수 있다.
  Widget _withTileKey(EntryItem item, Widget tile) {
    final Key? tk = tileKey?.call(item);
    return tk == null ? tile : KeyedSubtree(key: tk, child: tile);
  }

  Widget _tile(BuildContext context, EntryItem item, double extent) {
    if (_isPendingId(item.id)) {
      return _withTileKey(item, _pendingTile(context));
    }
    return _withTileKey(item, _tileInner(context, item, extent));
  }

  /// 아직 불러오지 않은 자리(회색 빈칸).
  Widget _pendingTile(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: ColoredBox(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
      ),
    );
  }

  Widget _tileInner(BuildContext context, EntryItem item, double extent) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Widget? thumb = thumbBuilder?.call(item, extent) ?? item.thumb;
    final bool showLabel = item.showLabel;
    final Widget body;
    if (thumb != null) {
      body = Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.hardEdge,
        children: <Widget>[
          thumb,
          if (showLabel)
            Positioned(
              left: 4,
              right: 4,
              bottom: 3,
              child: LabelContrastScope(
                path: item.thumbPath,
                enabled: invertLabelOnBright,
                builder: (BuildContext context, bool bright) {
                  // 전체 갤러리(사진) 라벨과 같은 표준 스타일을 쓴다:
                  // 배경 없이 글자 그림자만, 9px, w600.
                  final Color titleColor =
                      bright ? Colors.black87 : Colors.white;
                  final Color subColor =
                      bright ? Colors.black54 : Colors.white70;
                  final List<Shadow> titleShadows = bright
                      ? const <Shadow>[
                          Shadow(blurRadius: 3, color: Colors.white70),
                        ]
                      : const <Shadow>[Shadow(blurRadius: 3)];
                  final List<Shadow> subShadows = bright
                      ? const <Shadow>[
                          Shadow(blurRadius: 3, color: Colors.white70),
                        ]
                      : const <Shadow>[Shadow(blurRadius: 3)];
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: titleColor,
                          fontSize: 9 * labelFontScale,
                          fontWeight: FontWeight.w600,
                          shadows: titleShadows,
                        ),
                      ),
                      if (item.subtitle != null)
                        Text(
                          item.subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: subColor,
                            fontSize: 9 * labelFontScale,
                            shadows: subShadows,
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          if (item.selected)
            Positioned(
              top: 4,
              right: 4,
              child: Icon(Icons.check_circle, size: 18, color: scheme.primary),
            ),
        ],
      );
    } else {
      body = Container(
        color: scheme.surfaceContainerHighest,
        padding: const EdgeInsets.all(6),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(Icons.insert_drive_file_outlined,
                size: 22, color: scheme.onSurfaceVariant),
            const SizedBox(height: 4),
            Text(
              item.title,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 10),
            ),
          ],
        ),
      );
    }
    final Widget clippedBody = ClipRect(child: body);
    if (tileRadius <= 0) {
      return GestureDetector(
        key: ValueKey<String>(item.id),
        behavior: HitTestBehavior.opaque,
        onTap: item.onTap,
        onLongPress: item.onLongPress,
        child: clippedBody,
      );
    }
    return ClipRRect(
      key: ValueKey<String>(item.id),
      borderRadius: BorderRadius.circular(tileRadius),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: item.onTap,
        onLongPress: item.onLongPress,
        child: clippedBody,
      ),
    );
  }

  Widget _listThumb(BuildContext context, EntryItem item, double size, Widget fallback) {
    final Widget? thumb = thumbBuilder?.call(item, size) ?? item.thumb;
    return SizedBox(
      width: size,
      height: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.15),
        child: thumb ?? Center(child: fallback),
      ),
    );
  }

  List<_GroupRun> _groupRuns(List<EntryItem> list) {
    final List<_GroupRun> runs = <_GroupRun>[];
    for (final EntryItem it in list) {
      if (runs.isNotEmpty && runs.last.label == it.group) {
        runs.last.items.add(it);
      } else {
        runs.add(_GroupRun(it.group, <EntryItem>[it]));
      }
    }
    return runs;
  }
}

/// One item and its main-axis geometry in an [EntryView] scroll view.
class EntryViewScrollPosition {
  final String id;
  final double offset;
  final double extent;

  const EntryViewScrollPosition(this.id, this.offset, this.extent);
}

/// Sorted item positions and the measured scrollable content extents.
class EntryViewScrollMetrics {
  final List<EntryViewScrollPosition> items;
  final double contentExtent;
  final double viewportExtent;

  const EntryViewScrollMetrics({
    required this.items,
    required this.contentExtent,
    required this.viewportExtent,
  });

  double get maxScrollExtent =>
      (contentExtent - viewportExtent).clamp(0.0, double.infinity).toDouble();

  double offsetForId(String id, {double fallback = 0}) {
    for (final EntryViewScrollPosition item in items) {
      if (item.id == id) return item.offset;
    }
    return fallback;
  }

  EntryViewScrollPosition? itemAtOffset(double offset) {
    if (items.isEmpty) return null;
    final double target = offset.isFinite ? offset : 0;
    EntryViewScrollPosition nearest = items.first;
    double distance = (nearest.offset - target).abs();
    for (int i = 1; i < items.length; i++) {
      final EntryViewScrollPosition candidate = items[i];
      final double candidateDistance = (candidate.offset - target).abs();
      if (candidateDistance < distance) {
        nearest = candidate;
        distance = candidateDistance;
      }
    }
    return nearest;
  }

  EntryViewScrollPosition? itemAtFraction(double fraction) {
    final double value = fraction.isFinite ? fraction.clamp(0.0, 1.0) : 0;
    return itemAtOffset(value * contentExtent);
  }
}

/// Measures item positions for the supplied visible (already sorted) order.
///
/// The index follows the active EntryView layout, including group headers,
/// sliver band packing, and scroll padding. It creates no item widgets.
EntryViewScrollMetrics measureEntryViewScroll({
  required List<EntryItem> items,
  required EntryViewMode mode,
  required int columns,
  required StaggerKind staggerKind,
  required Axis axis,
  required Size viewportSize,
  required EdgeInsets scrollPadding,
  int pendingCount = 0,
  bool? aspectTiles,
}) {
  if (pendingCount > 0) {
    items = _withPending(items, pendingCount);
  }
  final bool vertical = axis == Axis.vertical;
  final double viewportExtent = _nonNegativeFinite(
    vertical ? viewportSize.height : viewportSize.width,
  );
  if (items.isEmpty) {
    return EntryViewScrollMetrics(
      items: const <EntryViewScrollPosition>[],
      contentExtent: 0,
      viewportExtent: viewportExtent,
    );
  }

  final double viewportCrossExtent = _nonNegativeFinite(
    vertical ? viewportSize.width : viewportSize.height,
  );
  final double padStart = _nonNegativeFinite(
    vertical ? scrollPadding.top : scrollPadding.left,
  );
  final double padEnd = _nonNegativeFinite(
    vertical ? scrollPadding.bottom : scrollPadding.right,
  );
  final List<double> offsets = List<double>.filled(items.length, 0);
  final List<double> extents = List<double>.filled(items.length, 0);
  double contentExtent;

  if (mode == EntryViewMode.detail || mode == EntryViewMode.compact) {
    double cursor = padStart;
    final double horizontalRowExtent = viewportExtent;
    String? lastGroup;
    bool first = true;
    for (int i = 0; i < items.length; i++) {
      final EntryItem item = items[i];
      if (first || item.group != lastGroup) {
        first = false;
        lastGroup = item.group;
        if (item.group != null) {
          cursor = _safeExtentAdd(
            cursor,
            vertical
                ? _entryHeaderExtent(item.group!, axis)
                : horizontalRowExtent,
          );
        }
      }
      offsets[i] = cursor;
      final double rowExtent = mode == EntryViewMode.compact
          ? (vertical ? 40 : horizontalRowExtent)
          : (vertical
              ? 48 + (item.subtitle == null ? 0 : 16) +
                  (item.detail == null ? 0 : 16)
              : horizontalRowExtent);
      extents[i] = rowExtent;
      cursor = _safeExtentAdd(cursor, rowExtent);
    }
    contentExtent = _safeExtentAdd(cursor, padEnd);
  } else if (mode == EntryViewMode.grid && aspectTiles != true) {
    final int cols = columns.clamp(1, 24);
    final bool grouped = items.any((EntryItem item) => item.group != null);
    final double crossPadding = grouped
        ? 0
        : _nonNegativeFinite(
            vertical
                ? scrollPadding.horizontal + _kGridPadding.horizontal
                : scrollPadding.vertical + _kGridPadding.vertical,
          );
    final double crossExtent =
        (viewportCrossExtent - crossPadding).clamp(0.0, double.infinity);
    final double cellExtent =
        ((crossExtent - _kGap * (cols - 1)) / cols).clamp(0.0, double.infinity);
    double cursor = grouped ? padStart : _safeExtentAdd(padStart, 3);
    int runStart = 0;
    while (runStart < items.length) {
      int runEnd = runStart + 1;
      while (runEnd < items.length &&
          items[runEnd].group == items[runStart].group) {
        runEnd++;
      }
      final String? group = items[runStart].group;
      if (group != null) {
        cursor = _safeExtentAdd(cursor, _entryHeaderExtent(group, axis));
      }
      final int runLength = runEnd - runStart;
      final int rowCount = (runLength + cols - 1) ~/ cols;
      for (int i = runStart; i < runEnd; i++) {
        final int row = (i - runStart) ~/ cols;
        offsets[i] = _safeExtentAdd(cursor, row * (cellExtent + _kGap));
        extents[i] = cellExtent;
      }
      final double runExtent = rowCount == 0
          ? 0
          : rowCount * cellExtent + (rowCount - 1) * _kGap;
      cursor = _safeExtentAdd(cursor, runExtent);
      runStart = runEnd;
    }
    contentExtent = grouped
        ? _safeExtentAdd(cursor, padEnd)
        : _safeExtentAdd(_safeExtentAdd(cursor, padEnd), 3);
  } else {
    // 엇갈림 모드(또는 비율을 따르는 그리드)는 모두 세로/가로 팩킹 배치를 쓴다.
    final StaggerKind kind = mode == EntryViewMode.grid
        ? StaggerKind.vertical
        : staggerKind;
    // 정사각 모드면 그리는 쪽과 같은 방식으로 비율을 1로 맞춘다.
    final List<EntryItem> flowItems =
        aspectTiles == false ? _squaredAspects(items) : items;
    final int cols = columns.clamp(1, 24);
    final bool grouped = flowItems.any((EntryItem item) => item.group != null);
    // 그리는 쪽과 같게: 가로 스크롤은 위/아래 여백이 뷰포트(교차축)를 줄인다.
    final double flowCrossPadding =
        _nonNegativeFinite(vertical
            ? scrollPadding.horizontal + _kGridPadding.horizontal
            : scrollPadding.vertical + _kGridPadding.vertical);
    final double flowWidth = (viewportCrossExtent - flowCrossPadding).clamp(
      1.0,
      double.infinity,
    );
    double cursor = grouped ? padStart : _safeExtentAdd(padStart, 3);
    int runStart = 0;
    while (runStart < flowItems.length) {
      int runEnd = runStart + 1;
      while (runEnd < flowItems.length &&
          flowItems[runEnd].group == flowItems[runStart].group) {
        runEnd++;
      }
      final String? group = flowItems[runStart].group;
      if (group != null) {
        cursor = _safeExtentAdd(cursor, _entryHeaderExtent(group, axis));
      }
      if (grouped) cursor = _safeExtentAdd(cursor, _kGridPadding.top);

      final List<EntryItem> run = flowItems.sublist(runStart, runEnd);
      final List<PlacedTile> placed = layoutFlow(
        run,
        kind: kind,
        columns: cols,
        width: flowWidth,
        invertAspect: !vertical,
      );
      final List<TileBand> bands = bandTiles(placed);
      final Map<PlacedTile, int> placedIndexes =
          Map<PlacedTile, int>.identity();
      for (int i = 0; i < placed.length; i++) {
        placedIndexes[placed[i]] = i;
      }
      final List<double> runOffsets = List<double>.filled(run.length, 0);
      final List<double> runExtents = List<double>.filled(run.length, 0);
      double bandCursor = 0;
      for (int bandIndex = 0; bandIndex < bands.length; bandIndex++) {
        final TileBand band = bands[bandIndex];
        for (final PlacedTile tile in band.tiles) {
          final int localIndex = placedIndexes[tile]!;
          final PlacedTile axisTile = vertical ? tile : transpose(tile);
          final double itemStart = vertical ? axisTile.top : axisTile.left;
          final double itemExtent = vertical ? axisTile.height : axisTile.width;
          runOffsets[localIndex] = _safeExtentAdd(
            bandCursor,
            _nonNegativeFinite(itemStart - band.top),
          );
          runExtents[localIndex] = _nonNegativeFinite(itemExtent);
        }
        bandCursor = _safeExtentAdd(bandCursor, band.extent);
        if (bandIndex + 1 < bands.length) {
          bandCursor = _safeExtentAdd(
            bandCursor,
            (bands[bandIndex + 1].top - band.bottom).clamp(0.0, double.infinity),
          );
        }
      }
      for (int i = 0; i < run.length; i++) {
        offsets[runStart + i] = _safeExtentAdd(cursor, runOffsets[i]);
        extents[runStart + i] = runExtents[i];
      }
      cursor = _safeExtentAdd(cursor, bandCursor);
      if (grouped) cursor = _safeExtentAdd(cursor, _kGridPadding.bottom);
      runStart = runEnd;
    }
    contentExtent = grouped
        ? _safeExtentAdd(cursor, padEnd)
        : _safeExtentAdd(_safeExtentAdd(cursor, padEnd), 3);
  }

  final List<EntryViewScrollPosition> positions = <EntryViewScrollPosition>[
    for (int i = 0; i < items.length; i++)
      EntryViewScrollPosition(
        items[i].id,
        _nonNegativeFinite(offsets[i]),
        _nonNegativeFinite(extents[i]),
      ),
  ];
  return EntryViewScrollMetrics(
    items: positions,
    contentExtent: _nonNegativeFinite(contentExtent),
    viewportExtent: viewportExtent,
  );
}

double _nonNegativeFinite(double value) =>
    value.isFinite && value > 0 ? value : 0;

double _safeExtentAdd(double a, double b) {
  final double sum = a + b;
  return sum.isFinite ? _nonNegativeFinite(sum) : double.maxFinite;
}

double _entryHeaderExtent(String label, Axis axis) {
  if (axis == Axis.vertical) return 30;
  final TextPainter painter = TextPainter(
    text: TextSpan(
      text: label,
      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  return _nonNegativeFinite(painter.width + 4);
}

class _GroupRun {
  final String? label;
  final List<EntryItem> items;
  _GroupRun(this.label, this.items);
}

class _GroupHeader extends StatelessWidget {
  final String label;
  const _GroupHeader({required this.label});

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Padding(
      // 가장자리에 붙지 않게 좌우 여백을 주고, 타일 위에서도 읽히도록
      // 배경 pill을 쓴다(가로 스크롤에서는 위쪽에 붙인다).
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      child: Align(
        alignment: AlignmentDirectional.topStart,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 배치가 끝난 타일 하나(흐름 공간 좌표, 논리 px).
///
/// 흐름 공간은 항상 '위에서 아래로' 흐르는 세로 기준이다. 스크롤 축이
/// 가로이면 [transpose]로 좌표를 맞바꿔 그린다.
class PlacedTile {
  final EntryItem item;
  final double left;
  final double top;
  final double width;
  final double height;

  const PlacedTile({
    required this.item,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });
}

/// 흐름 주축(세로) 구간이 겹치지 않게 잘라낸 띠 하나.
class TileBand {
  /// 흐름 주축 시작 좌표.
  final double top;

  /// 흐름 주축 길이.
  final double extent;

  /// 이 띠에 속한 타일들.
  final List<PlacedTile> tiles;

  const TileBand({
    required this.top,
    required this.extent,
    required this.tiles,
  });

  double get bottom => top + extent;
}

/// 항목의 세로/가로 비(높이/너비). 비정상 값은 1, 극단값은 0.1~10으로 자른다.
double flowAspect(EntryItem item) {
  final double a = item.aspect;
  if (!a.isFinite || a <= 0) return 1;
  return a.clamp(0.1, 10);
}

/// 배치에 쓸 비율. 스크롤 축이 가로면 흐름 좌표를 전치해 그리므로
/// ([transpose]) 타일 프레임이 사진과 같은 방향을 유지하도록 비를 뒤집는다.
///
/// 전치만 하고 비를 뒤집지 않으면 높이/너비 `a`인 사진이 화면에서 너비/높이
/// `a`로 그려져 세로 사진이 가로로, 가로 사진이 세로로 보인다.
double _flowAspect(EntryItem item, bool invert) {
  final double a = flowAspect(item);
  return invert ? 1 / a : a;
}

/// 세로 물결: 열(lane)별로 가장 낮은 곳에 쌓는다. 타일 높이 = 타일폭 * 비.
///
/// 같은 열에 놓인 타일은 같은 [PlacedTile.left]를 갖는다.
List<PlacedTile> packVertical(
  List<EntryItem> items, {
  required int columns,
  required double width,
  double gap = _kGap,
  bool invertAspect = false,
}) {
  if (items.isEmpty) return const <PlacedTile>[];
  final int cols = columns < 1 ? 1 : columns;
  final double w = width.isFinite && width > 0 ? width : 1;
  final double usable = w - gap * (cols - 1);
  final double tileW = usable > 0 ? usable / cols : 1;

  final List<double> lanes = List<double>.filled(cols, 0);
  final List<PlacedTile> out = <PlacedTile>[];
  for (final EntryItem it in items) {
    int lane = 0;
    for (int i = 1; i < cols; i++) {
      if (lanes[i] < lanes[lane]) lane = i;
    }
    final double h = tileW * _flowAspect(it, invertAspect);
    out.add(PlacedTile(
      item: it,
      left: lane * (tileW + gap),
      top: lanes[lane],
      width: tileW,
      height: h,
    ));
    lanes[lane] += h + gap;
  }
  return out;
}

/// 가로 엇갈림: 행(justified rows)을 폭에 꽉 채운다.
///
/// 행 안에서는 행 높이 [h]를 공통으로 두고 너비 = h / 비를 유지한다. 행이
/// 폭을 채우면 h = (폭 - 간격) / Σ(1/비)로 확정되고, 행마다 Σ가 달라 h가
/// 달라져 높이가 제각각인 가로 물결이 된다.
List<PlacedTile> packJustifiedRows(
  List<EntryItem> items, {
  required double width,
  required int columns,
  double gap = _kGap,
  bool invertAspect = false,
}) {
  if (items.isEmpty) return const <PlacedTile>[];
  final double w = width.isFinite && width > 0 ? width : 1;
  final double target = (w / (columns < 1 ? 1 : columns)).clamp(1.0, w);

  final List<PlacedTile> out = <PlacedTile>[];
  List<EntryItem> row = <EntryItem>[];
  double sumInv = 0;
  double y = 0;

  void flush(bool fill) {
    if (row.isEmpty) return;
    final double avail = w - gap * (row.length - 1);
    double h = avail > 0 ? avail / sumInv : target;
    if (!fill && h > target) h = target;
    h = h.clamp(1.0, target * 4);
    double x = 0;
    for (final EntryItem it in row) {
      final double tw = h / _flowAspect(it, invertAspect);
      out.add(PlacedTile(item: it, left: x, top: y, width: tw, height: h));
      x += tw + gap;
    }
    y += h + gap;
    row = <EntryItem>[];
    sumInv = 0;
  }

  for (final EntryItem it in items) {
    final double inv = 1 / _flowAspect(it, invertAspect);
    final int n = row.length + 1;
    final double candH = (w - gap * (n - 1)) / (sumInv + inv);
    row.add(it);
    sumInv += inv;
    if (row.length > 1 && candH <= target) flush(true);
  }
  flush(false);
  return out;
}

/// 양방 엇갈림(모자이크): 열 packing을 하되 5개 중 2·4번째가 2칸 폭을 차지한다.
///
/// 2칸 항목은 인접한 두 열의 바닥 중 높은 곳에 놓아 빈틈을 만들지 않는다.
List<PlacedTile> packMosaic(
  List<EntryItem> items, {
  required int columns,
  required double width,
  double gap = _kGap,
  bool invertAspect = false,
}) {
  if (items.isEmpty) return const <PlacedTile>[];
  final int cols = columns < 1 ? 1 : columns;
  final double w = width.isFinite && width > 0 ? width : 1;
  final double usable = w - gap * (cols - 1);
  final double tileW = usable > 0 ? usable / cols : 1;

  final List<double> lanes = List<double>.filled(cols, 0);
  final List<PlacedTile> out = <PlacedTile>[];
  for (int i = 0; i < items.length; i++) {
    final EntryItem it = items[i];
    final double a = _flowAspect(it, invertAspect);
    final bool span = cols >= 2 && (i % 5 == 1 || i % 5 == 3);
    if (span) {
      int best = 0;
      double bestTop = double.infinity;
      for (int l = 0; l + 1 < cols; l++) {
        final double t = lanes[l] > lanes[l + 1] ? lanes[l] : lanes[l + 1];
        if (t < bestTop) {
          bestTop = t;
          best = l;
        }
      }
      final double cw = tileW * 2 + gap;
      final double h = cw * a;
      out.add(PlacedTile(
        item: it,
        left: best * (tileW + gap),
        top: bestTop,
        width: cw,
        height: h,
      ));
      lanes[best] = bestTop + h + gap;
      lanes[best + 1] = lanes[best];
    } else {
      int lane = 0;
      for (int l = 1; l < cols; l++) {
        if (lanes[l] < lanes[lane]) lane = l;
      }
      final double h = tileW * a;
      out.add(PlacedTile(
        item: it,
        left: lane * (tileW + gap),
        top: lanes[lane],
        width: tileW,
        height: h,
      ));
      lanes[lane] += h + gap;
    }
  }
  return out;
}

/// 흐름 좌표를 맞바꾼다(스크롤 축이 가로일 때 사용).
PlacedTile transpose(PlacedTile p) => PlacedTile(
      item: p.item,
      left: p.top,
      top: p.left,
      width: p.height,
      height: p.width,
    );

/// 종류에 맞는 배치 함수로 보낸다(모두 흐름 공간 좌표).
///
/// [invertAspect]는 스크롤 축이 가로일 때 쓴다. 좌표를 [transpose]해 그리므로
/// 비율도 뒤집어야 타일 프레임이 사진과 같은 방향을 유지한다.
List<PlacedTile> layoutFlow(
  List<EntryItem> items, {
  required StaggerKind kind,
  required int columns,
  required double width,
  double gap = _kGap,
  bool invertAspect = false,
}) {
  return switch (kind) {
    StaggerKind.vertical => packVertical(
        items,
        columns: columns,
        width: width,
        gap: gap,
        invertAspect: invertAspect,
      ),
    StaggerKind.horizontal => packJustifiedRows(
        items,
        width: width,
        columns: columns,
        gap: gap,
        invertAspect: invertAspect,
      ),
    StaggerKind.both => packMosaic(
        items,
        columns: columns,
        width: width,
        gap: gap,
        invertAspect: invertAspect,
      ),
  };
}

/// 흐름 주축(위→아래) 기준으로 겹치지 않는 띠로 자른다.
List<TileBand> bandTiles(List<PlacedTile> placed) {
  if (placed.isEmpty) return const <TileBand>[];
  final List<PlacedTile> sorted = List<PlacedTile>.of(placed)
    ..sort((PlacedTile a, PlacedTile b) {
      final int c = a.top.compareTo(b.top);
      return c != 0 ? c : a.left.compareTo(b.left);
    });

  final List<TileBand> bands = <TileBand>[];
  List<PlacedTile> current = <PlacedTile>[];
  double bandTop = 0;
  double bandBottom = 0;
  for (final PlacedTile p in sorted) {
    final double bottom = p.top + p.height;
    if (current.isEmpty) {
      bandTop = p.top;
      bandBottom = bottom;
    } else if (p.top >= bandBottom) {
      bands.add(TileBand(
        top: bandTop,
        extent: bandBottom - bandTop,
        tiles: current,
      ));
      current = <PlacedTile>[];
      bandTop = p.top;
      bandBottom = bottom;
    } else if (bottom > bandBottom) {
      bandBottom = bottom;
    }
    current.add(p);
  }
  if (current.isNotEmpty) {
    bands.add(TileBand(
      top: bandTop,
      extent: bandBottom - bandTop,
      tiles: current,
    ));
  }
  return bands;
}

/// 배치(좌표)만 먼저 계산한 뒤, 화면에 들어오는 띠만 실제 위젯으로 만든다.
///
/// 항목이 수천 개여도 전체 위젯을 한 번에 만들지 않는다. 스크롤 축이
/// 가로이면 좌표를 전치해 띠를 '열' 단위 항목으로 가로 SliverList에 그린다.
class _StaggeredSliver extends StatelessWidget {
  final List<EntryItem> items;
  final int columns;

  /// 흐름 공간의 교차축 길이(스크롤 축과 수직 방향 여유 px).
  final double flowWidth;
  final Axis axis;
  final StaggerKind kind;
  final Widget Function(EntryItem item, double extent) buildTile;

  const _StaggeredSliver({
    required this.items,
    required this.columns,
    required this.flowWidth,
    required this.axis,
    required this.kind,
    required this.buildTile,
  });

  @override
  Widget build(BuildContext context) {
    final bool horizontal = axis == Axis.horizontal;
    final List<TileBand> bands = bandTiles(layoutFlow(
      items,
      kind: kind,
      columns: columns,
      width: flowWidth,
      invertAspect: horizontal,
    ));
    // 총 길이를 정확히 알려 준다.
    //
    // 기본 동작은 지금까지 지은 항목들의 평균으로 최대 스크롤 길이를 **추정**한다.
    // 가변 높이(스태거드)에서는 스크롤할 때마다 그 추정치가 달라지고, 스크러버가
    // '진행도 × 최대길이'로 점프할 때 픽셀이 왔다갔다해 화면이 번갈아 보인다.
    final double totalExtent = bands.isEmpty ? 0 : bands.last.bottom;
    return SliverList(
      delegate: _BandedChildDelegate(
        totalExtent: totalExtent,
        childCount: bands.length,
        builder: (BuildContext context, int i) {
          final TileBand band = bands[i];
          final double gap = i + 1 < bands.length
              ? (bands[i + 1].top - band.bottom).clamp(0.0, double.infinity)
              : 0;
          final double bandExtent = band.extent + gap;
          return SizedBox(
            width: horizontal ? bandExtent : null,
            height: horizontal ? null : bandExtent,
            child: Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                for (final PlacedTile p in band.tiles)
                  Positioned(
                    left: horizontal ? p.top - band.top : p.left,
                    top: horizontal ? p.left : p.top - band.top,
                    width: horizontal ? p.height : p.width,
                    height: horizontal ? p.width : p.height,
                    child: buildTile(p.item, horizontal ? p.height : p.width),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// 총 길이를 아는 자식 델리게이트(추정 대신 정확한 값을 돌려준다).
class _BandedChildDelegate extends SliverChildBuilderDelegate {
  _BandedChildDelegate({
    required NullableIndexedWidgetBuilder builder,
    required int childCount,
    required this.totalExtent,
  }) : super(builder, childCount: childCount);

  final double totalExtent;

  @override
  double? estimateMaxScrollOffset(
    int firstIndex,
    int lastIndex,
    double leadingScrollOffset,
    double trailingScrollOffset,
  ) => totalExtent;
}

/// 목록 한 줄(그룹 헤더 또는 항목).
class _Row {
  final String? label;
  final EntryItem? item;

  const _Row.header(String this.label) : item = null;
  const _Row.item(EntryItem this.item) : label = null;
}

/// 두 손가락 스케일을 임계값까지 누적해 확대/축소 콜백으로 바꾼다.
class _PinchZoom extends StatefulWidget {
  final Widget child;
  final VoidCallback? onZoomIn;
  final VoidCallback? onZoomOut;

  const _PinchZoom({required this.child, this.onZoomIn, this.onZoomOut});

  @override
  State<_PinchZoom> createState() => _PinchZoomState();
}

class _PinchZoomState extends State<_PinchZoom> {
  static const double _threshold = 0.08;
  double _accum = 0;

  /// 임계값마다 한 단계씩, 핀치를 계속하면 연달아 이동한다.
  void _onScale(double scale) {
    final double delta = scale - 1;
    if (delta == 0) return;
    _accum += delta;
    while (_accum >= _threshold) {
      _accum -= _threshold;
      widget.onZoomIn?.call();
    }
    while (_accum <= -_threshold) {
      _accum += _threshold;
      widget.onZoomOut?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    return TwoFingerPinchHost(
      // 항목이 없는 빈 공간에서도 줌이 되도록 전체 영역에서 받는다.
      behavior: HitTestBehavior.opaque,
      onScale: _onScale,
      child: widget.child,
    );
  }
}
