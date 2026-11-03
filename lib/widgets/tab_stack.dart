import 'package:flutter/material.dart';

/// 탭 하나가 들고 있는 화면 스택.
///
/// 뒤로가기/앞으로가기가 이 스택 위에서 움직이므로, 화면을 밀어 넣을 때
/// [push]를 쓰면 탭 안에서 되돌아올 수 있다. 스택에 쌓인 화면은 모두
/// 살아 있는 상태로 유지된다(되돌아왔을 때 입력/스크롤 위치가 그대로).
class TabStack extends ChangeNotifier {
  TabStack(Widget root) {
    _entries.add(root);
  }

  final List<Widget> _entries = <Widget>[];
  int _index = 0;

  /// 밀어 넣은 화면마다 고유 키를 줘서, 되돌아갔다 다시 열 때 이전 화면의
  /// 상태(예: 이전에 보던 사진)가 재사용되지 않게 한다.
  int _seq = 0;

  /// 몰입형 화면이 뒤로가기를 먼저 가로챌 때 쓴다. true를 돌려주면 소비된 것이다.
  bool Function()? interceptBack;

  /// 화면이 자기 내부 이동(폴더/그룹 앞으로)을 처리할 때 쓴다.
  ///
  /// [interceptBack]과 대칭이다. true를 돌려주면 소비된 것이다.
  bool Function()? interceptForward;

  /// 탭 루트 화면이 자기 내부 이동(폴더 상위 등)을 되돌릴 때 쓴다.
  ///
  /// [interceptBack]이 다른 화면에 넘어가 있어도 이 훅은 남아 있으므로,
  /// 탭 루트에서 뒤로가기가 곧바로 앱 종료로 이어지지 않는다.
  bool Function()? rootBack;

  List<Widget> get entries => List<Widget>.unmodifiable(_entries);
  int get index => _index;
  Widget get current => _entries[_index];
  bool get canPop => _index > 0;
  bool get canForward => _index < _entries.length - 1;
  bool get isAtRoot => _index == 0;

  /// 새 화면을 올린다. 앞으로가기 기록은 버린다.
  void push(Widget screen) {
    if (_index < _entries.length - 1) {
      _entries.removeRange(_index + 1, _entries.length);
    }
    _entries.add(
      KeyedSubtree(key: ValueKey<String>('tab-entry-${_seq++}'), child: screen),
    );
    _index = _entries.length - 1;
    notifyListeners();
  }

  /// 뒤로 한 칸. 더 없으면 false.
  bool pop() {
    if (!canPop) return false;
    _index -= 1;
    notifyListeners();
    return true;
  }

  /// 앞으로 한 칸. 더 없으면 false.
  bool forward() {
    if (!canForward) return false;
    _index += 1;
    notifyListeners();
    return true;
  }

  /// 스택을 루트 하나로 되돌린다(다른 탭에서 새 위치로 진입할 때).
  void resetTo(Widget root) {
    _entries
      ..clear()
      ..add(root);
    _index = 0;
    notifyListeners();
  }

  /// 루트 화면만 교체한다(설정 변경 등으로 루트를 다시 만들 때).
  void replaceRoot(Widget root) {
    if (_entries.isEmpty) {
      _entries.add(root);
      _index = 0;
    } else {
      _entries[0] = root;
      if (_index > _entries.length - 1) _index = _entries.length - 1;
    }
    notifyListeners();
  }
}

/// 현재 탭의 [TabStack]을 화면 트리 어디서나 꺼내 쓰게 해 준다.
class TabStackScope extends InheritedNotifier<TabStack> {
  const TabStackScope({
    super.key,
    required TabStack stack,
    required super.child,
  }) : super(notifier: stack);

  static TabStack? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<TabStackScope>()
      ?.notifier;

  static TabStack of(BuildContext context) {
    final TabStack? stack = maybeOf(context);
    assert(stack != null, 'TabStackScope가 위에 없습니다');
    return stack!;
  }
}

/// [TabStack]이 있으면 그 탭 안에 화면을 쌓고, 없으면 일반 라우트로 push한다.
void pushIntoTab(BuildContext context, Widget screen) {
  final TabStack? stack = TabStackScope.maybeOf(context);
  if (stack != null) {
    stack.push(screen);
    return;
  }
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (BuildContext _) => screen),
  );
}

/// [TabStack]이면 한 칸 되돌리고, 없으면 [Navigator]로 pop한다.
void popTab(BuildContext context) {
  final TabStack? stack = TabStackScope.maybeOf(context);
  if (stack != null && stack.canPop) {
    stack.pop();
    return;
  }
  Navigator.of(context).maybePop();
}
