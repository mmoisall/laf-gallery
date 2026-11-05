import 'package:flutter/widgets.dart';

/// 화면 폭 구간(머터리얼 3 창 크기 구분과 같은 경계).
///
/// - [compact]  : 폰 세로(폭 < 600dp)
/// - [medium]   : 작은 태블릿·폰 가로(600~899dp)
/// - [expanded] : 태블릿 가로·데스크톱(≥ 900dp)
enum WindowClass { compact, medium, expanded }

/// 폭으로 창 구간을 고른다.
WindowClass windowClassOf(double width) => width < 600
    ? WindowClass.compact
    : width < 900
    ? WindowClass.medium
    : WindowClass.expanded;

extension WindowClassX on WindowClass {
  bool get isCompact => this == WindowClass.compact;
  bool get isExpanded => this == WindowClass.expanded;
}

/// 설정·목록처럼 한 줄이 길어지면 읽기 어려운 화면의 최대 내용 폭.
const double kContentMaxWidth = 840;

/// 설정 화면의 최대 내용 폭(2열 배치와 함께 쓴다).
const double kSettingsMaxWidth = 720;

/// 홈 대시보드의 최대 내용 폭.
const double kHomeMaxWidth = 1200;

/// 확장 폭에서 옆에 붙는 내비게이션 레일 폭.
const double kNavigationRailWidth = 80;

/// 가로로 긴 목록을 읽기 좋은 폭으로 가운데 정렬한다.
Widget centeredContent(
  Widget child, {
  double maxWidth = kContentMaxWidth,
}) => Center(
  child: ConstrainedBox(
    constraints: BoxConstraints(maxWidth: maxWidth),
    child: child,
  ),
);

/// 홈 카드 그리드의 열 수(전체 화면 폭 기준).
int homeColumnsFor(WindowClass windowClass) => switch (windowClass) {
  WindowClass.compact => 2,
  WindowClass.medium => 3,
  WindowClass.expanded => 4,
};

/// 갤러리 기본 열 수(사용자가 밀도를 건드리지 않았을 때의 기준값).
///
/// 기본 설정 4열을 compact 4, medium 5, expanded 6으로 확장한다.
/// 사용자가 4가 아닌 값을 고르면 그 값을 그대로 쓴다(임의 변경 금지).
int galleryColumnsFor(
  WindowClass windowClass, {
  int configured = 4,
  int defaultColumns = 4,
}) {
  if (configured != defaultColumns) return configured;
  return switch (windowClass) {
    WindowClass.compact => 4,
    WindowClass.medium => 5,
    WindowClass.expanded => 6,
  };
}
