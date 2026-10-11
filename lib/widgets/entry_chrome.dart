import 'package:flutter/material.dart';

import '../data/app_text.dart';
import '../data/settings_store.dart';

/// 사용자가 고를 수 있는 목록 보기 키(자세히/간결은 줌으로만 들어간다).
///
/// 갤러리모드와 앨범 화면이 같은 하단 툴바(보기 방식)를 쓰도록 공유한다.
String tileViewKey(SettingsStore s) {
  if (s.entryViewMode != EntryViewMode.staggered) return 'grid';
  return switch (s.entryStaggerKind) {
    StaggerKind.horizontal => 'staggered-h',
    StaggerKind.both => 'staggered-b',
    StaggerKind.vertical => 'staggered-v',
  };
}

/// 보기 방식 버튼 아이콘.
///
/// 엇갈림은 '어느 쪽으로 흐르는 물결인지'를 그대로 그린다.
/// - 세로 흐름(열마다 높이가 다름) → 세로 막대
/// - 가로 흐름(행마다 높이가 다름) → 가로 막대
/// - 양방(가로·세로 섞인 모자이크) → 모자이크
IconData tileViewIcon(SettingsStore s) => switch (tileViewKey(s)) {
      'staggered-v' => Icons.view_week,
      'staggered-h' => Icons.view_day,
      'staggered-b' => Icons.view_quilt,
      _ => Icons.grid_view,
    };

/// 보기 방식 메뉴 항목(아이콘 + 이름).
CheckedPopupMenuItem<String> tileViewItem({
  required String value,
  required IconData icon,
  required String label,
  required bool checked,
}) {
  return CheckedPopupMenuItem<String>(
    value: value,
    checked: checked,
    child: Row(
      children: <Widget>[
        Icon(icon, size: 18, color: Colors.white70),
        const SizedBox(width: 10),
        Text(label),
      ],
    ),
  );
}

/// 보기 방식 선택 값을 설정에 반영한다(그리드/엇갈림 가로·세로·양방).
void applyTileView(SettingsStore s, String value) {
  switch (value) {
    case 'grid':
      s.setTileView(staggered: false);
    case 'staggered-h':
      s.setTileView(staggered: true, kind: StaggerKind.horizontal);
    case 'staggered-v':
      s.setTileView(staggered: true, kind: StaggerKind.vertical);
    case 'staggered-b':
      s.setTileView(staggered: true, kind: StaggerKind.both);
  }
}

/// 보기 방식 팝업 메뉴(그리드/엇갈림 가로·세로·양방)를 만든다.
///
/// [child]를 주면 아이콘 대신 그 위젯을 버튼으로 쓴다(툴바가 이름을 함께
/// 그리는 경우).
PopupMenuButton<String> tileViewButton(
  SettingsStore s, {
  Widget? child,
  ValueChanged<String>? onSelected,
}) {
  return PopupMenuButton<String>(
    icon: child == null ? Icon(tileViewIcon(s)) : null,
    tooltip: tr('보기 방식'),
    onSelected: (String v) {
      applyTileView(s, v);
      onSelected?.call(v);
    },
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
  );
}