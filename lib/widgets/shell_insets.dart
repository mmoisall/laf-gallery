import 'package:flutter/widgets.dart';

import '../data/gallery_request.dart';

/// 셸이 화면 위에 겹쳐 그리는 상단 탭 바의 높이를 알려 준다.
///
/// 탭 바는 레이아웃 공간을 차지하지 않으므로(오버레이), 각 화면은
/// - 자기 앱바를 이 높이만큼 아래에 두고
/// - 스크롤 내용의 위 여백에 이 높이를 더해
/// 바 아래로 내용이 자연스럽게 흐르게 한다. 값은 항상 같아서 바가
/// 숨거나 나타나도 화면이 밀리지 않는다.
class ShellInsets extends InheritedWidget {
  final double stripHeight;

  const ShellInsets({
    super.key,
    required this.stripHeight,
    required super.child,
  });

  static double stripOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellInsets>()?.stripHeight ??
      0;

  @override
  bool updateShouldNotify(ShellInsets oldWidget) =>
      oldWidget.stripHeight != stripHeight;
}

/// 셸이 제공하는 화면 이동 도구.
///
/// 미리보기처럼 셸 밖(루트 라우트)에 뜨는 화면은 셸의 탭을 직접 움직일 수
/// 없으므로, 띄우는 쪽이 이 도구를 찾아 넘겨 준다.
class ShellNavigator extends InheritedWidget {
  /// 탐색기 탭으로 전환하며 그 위치를 연다.
  final void Function(GalleryRequest request) openInExplorer;

  const ShellNavigator({
    super.key,
    required this.openInExplorer,
    required super.child,
  });

  static ShellNavigator? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellNavigator>();

  @override
  bool updateShouldNotify(ShellNavigator oldWidget) => false;
}
