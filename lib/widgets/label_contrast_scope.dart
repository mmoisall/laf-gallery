import 'package:flutter/material.dart';

import '../data/label_contrast.dart';

/// 타일 라벨의 배경 밝기를 보고 글자색을 뒤집을지 결정해 주는 위젯.
///
/// [enabled]가 false면 항상 [builder]에 false(어두운 배경 기준)를 넘긴다.
/// 밝기를 모르는 동안에도 false로 그려 두고, 계산이 끝나면 다시 그린다
/// (캐시에 있으면 첫 프레임부터 정확하다).
class LabelContrastScope extends StatefulWidget {
  /// 밝기를 조회할 파일 경로(있으면 이걸 먼저 쓴다).
  final String? path;

  /// 경로를 나중에 얻어야 할 때(예: 기기 사진) 쓰는 리졸버.
  final Future<String?> Function()? resolvePath;

  final bool enabled;
  final Widget Function(BuildContext context, bool bright) builder;

  const LabelContrastScope({
    super.key,
    this.path,
    this.resolvePath,
    required this.enabled,
    required this.builder,
  });

  /// 밝기 임계값(이 이상이면 밝은 배경으로 본다).
  static const double brightThreshold = 0.62;

  @override
  State<LabelContrastScope> createState() => _LabelContrastScopeState();
}

class _LabelContrastScopeState extends State<LabelContrastScope> {
  bool _bright = false;
  String? _resolved;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(covariant LabelContrastScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path ||
        oldWidget.enabled != widget.enabled ||
        oldWidget.resolvePath != widget.resolvePath) {
      _resolved = null;
      _start();
    }
  }

  void _start() {
    if (!widget.enabled) {
      _bright = false;
      return;
    }
    final int token = ++_token;
    final String? cachedPath = widget.path;
    if (cachedPath != null && cachedPath.isNotEmpty) {
      final double? known = LabelContrast.instance.cached(cachedPath);
      if (known != null) {
        _bright = known >= LabelContrastScope.brightThreshold;
        return;
      }
    }
    _resolveAndProbe(token);
  }

  Future<void> _resolveAndProbe(int token) async {
    String? path = widget.path;
    if (path == null || path.isEmpty) {
      path = await widget.resolvePath?.call();
      _resolved = path;
    }
    if (path == null || path.isEmpty) return;
    final double? value = await LabelContrast.instance.luminance(path);
    if (!mounted || token != _token || value == null) return;
    setState(() => _bright = value >= LabelContrastScope.brightThreshold);
  }

  @override
  Widget build(BuildContext context) {
    // 리졸버로 얻은 경로는 다음 빌드에서 캐시 히트로 바로 반영된다.
    final String? p = widget.path ?? _resolved;
    if (widget.enabled && p != null && p.isNotEmpty && !_bright) {
      final double? known = LabelContrast.instance.cached(p);
      if (known != null) {
        _bright = known >= LabelContrastScope.brightThreshold;
      }
    }
    return widget.builder(context, _bright);
  }
}
