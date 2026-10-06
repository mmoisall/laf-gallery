import 'package:flutter/widgets.dart';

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
