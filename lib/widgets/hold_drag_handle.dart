import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// 길게 눌러 잡은 뒤에만 드래그가 시작되는 손잡이.
///
/// 평소에는 포인터를 아래(스크롤 영역)로 흘려보내므로 손잡이 위에서
/// 시작한 스크롤도 그대로 동작한다. [holdDelay] 동안 누르고 있으면 잡힌
/// 것으로 보고 [onStart]/[onUpdate]/[onEnd]를 부른다(실수로 스치는 점프 방지).
class HoldDragHandle extends StatefulWidget {
  final Widget child;

  /// 잡히기까지 필요한 누름 시간.
  final Duration holdDelay;

  /// 잡힌 순간(전역 좌표).
  final void Function(Offset globalPosition) onStart;

  /// 잡은 채 움직일 때(전역 좌표).
  final void Function(Offset globalPosition) onUpdate;

  /// 놓았을 때.
  final VoidCallback onEnd;

  final VoidCallback? onDoubleTap;

  const HoldDragHandle({
    super.key,
    required this.child,
    required this.onStart,
    required this.onUpdate,
    required this.onEnd,
    this.holdDelay = const Duration(milliseconds: 300),
    this.onDoubleTap,
  });

  @override
  State<HoldDragHandle> createState() => _HoldDragHandleState();
}

class _HoldDragHandleState extends State<HoldDragHandle> {
  late final LongPressGestureRecognizer _hold;

  /// 실제로 잡힌 상태인지(잡히기 전 취소로 onEnd가 불리는 것 방지).
  bool _grabbed = false;

  @override
  void initState() {
    super.initState();
    _hold = LongPressGestureRecognizer(duration: widget.holdDelay);
    _hold.onLongPressStart = (LongPressStartDetails d) {
      _grabbed = true;
      widget.onStart(d.globalPosition);
    };
    _hold.onLongPressMoveUpdate = (LongPressMoveUpdateDetails d) {
      if (!_grabbed) return;
      widget.onUpdate(d.globalPosition);
    };
    _hold.onLongPressEnd = (LongPressEndDetails _) {
      if (!_grabbed) return;
      _grabbed = false;
      widget.onEnd();
    };
    _hold.onLongPressCancel = () {
      if (!_grabbed) return;
      _grabbed = false;
      widget.onEnd();
    };
  }

  @override
  void dispose() {
    _hold.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RawGestureDetector(
      // 아래 스크롤 영역도 포인터를 받도록 통과시킨다.
      behavior: HitTestBehavior.translucent,
      gestures: <Type, GestureRecognizerFactory>{
        LongPressGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
          () => _hold,
          (LongPressGestureRecognizer _) {},
        ),
        if (widget.onDoubleTap != null)
          DoubleTapGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<DoubleTapGestureRecognizer>(
          () => DoubleTapGestureRecognizer()..onDoubleTap = widget.onDoubleTap,
          (DoubleTapGestureRecognizer _) {},
        ),
      },
      child: widget.child,
    );
  }
}
