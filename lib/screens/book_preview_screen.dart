import 'dart:io';

import 'package:flutter/material.dart';

import '../data/archive_utils.dart';
import '../data/cover_cache.dart';
import '../data/external_open.dart';
import '../data/text_preview.dart';
import '../widgets/tab_stack.dart';

/// How many preview lines are shown for a text file.
const int kTextPreviewLines = 20;

/// 갤러리모드에서 책파일/텍스트를 눌렀을 때 나오는 미리보기 화면.
///
/// 책파일(zip/cbz/rar/cbr/7z/pdf)은 첫장 썸네일을 카드로 보여주고,
/// 텍스트 파일은 앞부분 몇 줄을 고정폭으로 보여준다. 하단 버튼으로
/// 갤러리모드/리딩모드로 열거나 연결프로그램·바로가기를 쓸 수 있다.
class BookPreviewScreen extends StatefulWidget {
  /// 로컬 파일 경로(캐시 복사본 가능).
  final String path;

  /// 표시 이름.
  final String name;

  final int sizeBytes;
  final int mtimeMs;

  /// 없으면 이름(확장자)으로 추정한다.
  final String? mimeType;

  /// 갤러리모드로 열기(책 내용 페이지들을 그리드로).
  final Future<void> Function(BuildContext context)? onOpenGallery;

  /// 리딩모드로 열기.
  final Future<void> Function(BuildContext context)? onOpenReading;

  const BookPreviewScreen({
    super.key,
    required this.path,
    required this.name,
    this.sizeBytes = 0,
    this.mtimeMs = 0,
    this.mimeType,
    this.onOpenGallery,
    this.onOpenReading,
  });

  @override
  State<BookPreviewScreen> createState() => _BookPreviewScreenState();
}

class _BookPreviewScreenState extends State<BookPreviewScreen> {
  Future<TextPreviewData?>? _textFuture;
  Future<String?>? _coverFuture;

  bool get _isText => TextPreview.isTextName(widget.name);
  bool get _isBook => CoverCache.isBookName(widget.name);

  @override
  void initState() {
    super.initState();
    _loadPreview();
  }

  @override
  void didUpdateWidget(BookPreviewScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path ||
        oldWidget.mtimeMs != widget.mtimeMs ||
        oldWidget.sizeBytes != widget.sizeBytes ||
        oldWidget.name != widget.name) {
      _loadPreview();
    }
  }

  void _loadPreview() {
    if (_isText) {
      _textFuture = TextPreview.load(widget.path);
      _coverFuture = null;
    } else {
      _coverFuture = CoverCache.instance.coverFor(
        widget.path,
        mtimeMs: widget.mtimeMs,
        sizeBytes: widget.sizeBytes,
      );
      _textFuture = null;
    }
  }

  /// 뒤로가기: 탭 스택이 있으면 그 안에서, 없으면 네비게이터에서 되돌린다.
  void _goBack() {
    final TabStack? stack = TabStackScope.maybeOf(context);
    if (stack != null && stack.pop()) return;
    Navigator.maybePop(context);
  }

  void _say(String message) {
    if (!mounted) return;
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
    messenger
      ?..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _runOpen(
    Future<void> Function(BuildContext context)? action,
    String label,
  ) async {
    if (action == null) {
      _say('$label 기능이 아직 연결되어 있지 않습니다.');
      return;
    }
    try {
      await action(context);
    } catch (_) {
      _say('$label 중 오류가 발생했습니다.');
    }
  }

  /// 연결프로그램: 설치된 앱 목록을 보여주고 선택한 앱으로 연다.
  Future<void> _openWith() async {
    final String mime = _guessMime(widget.name, widget.mimeType);
    List<OpenWithTarget> targets;
    try {
      targets = await ExternalOpen.resolveOpeners(mime);
    } catch (_) {
      targets = const <OpenWithTarget>[];
    }
    if (!mounted) return;
    if (targets.isEmpty) {
      _say('이 파일을 열 수 있는 앱을 찾지 못했습니다.');
      return;
    }
    final OpenWithTarget? picked = await showModalBottomSheet<OpenWithTarget>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: <Widget>[
            const ListTile(
              dense: true,
              title: Text('연결프로그램', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
            for (final OpenWithTarget target in targets)
              ListTile(
                leading: const Icon(Icons.apps_rounded),
                title: Text(target.label),
                subtitle: Text(target.package),
                onTap: () => Navigator.of(sheetContext).pop(target),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    bool ok;
    try {
      ok = await ExternalOpen.openWith(
        widget.path,
        mimeType: mime,
        packageName: picked.package,
      );
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    if (!ok) _say('연결프로그램을 실행하지 못했습니다.');
  }

  /// 바로가기: 홈 화면 바로가기를 만든다(LAF 리딩모드 / 다른앱).
  Future<void> _pinShortcut() async {
    bool supported;
    try {
      supported = await ExternalOpen.canPinShortcut();
    } catch (_) {
      supported = false;
    }
    if (!mounted) return;
    if (!supported) {
      _say('이 기기에서는 홈 화면 바로가기를 지원하지 않습니다.');
      return;
    }
    final String? target = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => SimpleDialog(
        title: const Text('바로가기 추가'),
        children: <Widget>[
          SimpleDialogOption(
            onPressed: () => Navigator.of(dialogContext).pop('laf'),
            child: const Text('LAF 리딩모드로 열기'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(dialogContext).pop('external'),
            child: const Text('다른앱으로 열기'),
          ),
        ],
      ),
    );
    if (target == null || !mounted) return;
    final String mime = _guessMime(widget.name, widget.mimeType);
    String? packageName;
    if (target == 'external') {
      List<OpenWithTarget> targets;
      try {
        targets = await ExternalOpen.resolveOpeners(mime);
      } catch (_) {
        targets = const <OpenWithTarget>[];
      }
      if (!mounted) return;
      if (targets.isEmpty) {
        _say('바로가기로 연결할 앱을 찾지 못했습니다.');
        return;
      }
      packageName = targets.first.package;
    }
    bool ok;
    try {
      ok = await ExternalOpen.pinShortcut(
        filePath: widget.path,
        label: widget.name,
        target: target,
        packageName: packageName,
        mimeType: mime,
      );
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    _say(ok ? '홈 화면에 바로가기를 추가했습니다.' : '바로가기를 추가하지 못했습니다.');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: '뒤로',
          onPressed: _goBack,
        ),
        title: Text(widget.name, overflow: TextOverflow.ellipsis),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _isText ? _buildTextPreview() : _buildCoverPreview(),
              const SizedBox(height: 18),
              _buildMeta(),
              const SizedBox(height: 22),
              _buildActions(),
            ],
          ),
        ),
      ),
    );
  }

  // ── 미리보기 카드 ─────────────────────────────────────────────

  Widget _buildTextPreview() {
    return FutureBuilder<TextPreviewData?>(
      future: _textFuture,
      builder: (BuildContext context, AsyncSnapshot<TextPreviewData?> snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return _previewCard(
            const SizedBox(height: 220, child: Center(child: CircularProgressIndicator())),
          );
        }
        final TextPreviewData? data = snapshot.data;
        if (data == null) {
          return _previewCard(_placeholderCard(Icons.description_outlined, '미리보기를 표시할 수 없습니다.'));
        }
        final int total = data.text.isEmpty ? 0 : data.text.split('\n').length;
        final int shown = total > kTextPreviewLines ? kTextPreviewLines : total;
        final String body = data.text.isEmpty
            ? '(빈 파일)'
            : data.text.split('\n').take(kTextPreviewLines).join('\n');
        return _previewCard(
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  body,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12.5,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '${_encodingLabel(data.encoding)} · ${data.lineCount}줄'
                  '${shown < data.lineCount ? ' 중 $shown줄 표시' : ''}'
                  '${data.truncated ? ' · 앞부분만' : ''}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCoverPreview() {
    return FutureBuilder<String?>(
      future: _coverFuture,
      builder: (BuildContext context, AsyncSnapshot<String?> snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return _previewCard(
            const AspectRatio(
              aspectRatio: 2 / 3,
              child: Center(child: CircularProgressIndicator()),
            ),
          );
        }
        final String? coverPath = snapshot.data;
        if (coverPath == null) {
          return _previewCard(
            AspectRatio(
              aspectRatio: 2 / 3,
              child: _placeholderCard(Icons.menu_book_rounded, '첫장 미리보기를 만들 수 없습니다.'),
            ),
          );
        }
        return _previewCard(
          AspectRatio(
            aspectRatio: 2 / 3,
            child: Image.file(
              File(coverPath),
              fit: BoxFit.cover,
              errorBuilder: (BuildContext context, Object error, StackTrace? stack) =>
                  _placeholderCard(Icons.menu_book_rounded, '첫장 미리보기를 표시할 수 없습니다.'),
            ),
          ),
        );
      },
    );
  }

  /// 중앙 카드: 좌우 여백 + 16px 라운딩 + 2겹 soft 그림자.
  Widget _previewCard(Widget child, {double width = 260}) {
    final ThemeData theme = Theme.of(context);
    return Center(
      child: SizedBox(
        width: width,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(16),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.20),
                blurRadius: 34,
                spreadRadius: -6,
                offset: const Offset(0, 14),
              ),
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.10),
                blurRadius: 8,
                spreadRadius: -2,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: child,
          ),
        ),
      ),
    );
  }

  Widget _placeholderCard(IconData icon, String message) {
    final ThemeData theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 64, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }

  // ── 라벨 / 버튼 ───────────────────────────────────────────────

  Widget _buildMeta() {
    final ThemeData theme = Theme.of(context);
    final List<String> parts = <String>[
      _kindLabel(widget.name),
      if (widget.sizeBytes > 0) _formatBytes(widget.sizeBytes),
      _guessMime(widget.name, widget.mimeType),
    ];
    return Column(
      children: <Widget>[
        Text(
          widget.name,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall,
        ),
        const SizedBox(height: 4),
        Text(
          parts.join('  ·  '),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _buildActions() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (_isBook)
          _actionButton(
            '갤러리모드로 열기',
            Icons.grid_view_rounded,
            () => _runOpen(widget.onOpenGallery, '갤러리모드로 열기'),
          ),
        _actionButton(
          '리딩모드로 열기',
          Icons.menu_book_rounded,
          () => _runOpen(widget.onOpenReading, '리딩모드로 열기'),
        ),
        _actionButton('연결프로그램', Icons.open_in_new_rounded, _openWith),
        if (_isBook)
          _actionButton(
            '바로가기',
            Icons.add_to_home_screen_rounded,
            _pinShortcut,
            outlined: true,
          ),
      ],
    );
  }

  Widget _actionButton(
    String label,
    IconData icon,
    VoidCallback onPressed, {
    bool outlined = false,
  }) {
    final Widget child = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        Icon(icon, size: 18),
        const SizedBox(width: 8),
        Text(label),
      ],
    );
    final EdgeInsets margin = const EdgeInsets.only(bottom: 10);
    if (outlined) {
      return Padding(
        padding: margin,
        child: OutlinedButton(onPressed: onPressed, child: child),
      );
    }
    return Padding(
      padding: margin,
      child: FilledButton(onPressed: onPressed, child: child),
    );
  }
}

// ── 작은 헬퍼(다른 파일을 건드리지 않기 위해 이 파일 안에 둔다) ──────

/// 사람이 읽기 쉬운 인코딩 이름.
String _encodingLabel(String encoding) {
  if (encoding.isEmpty) return '텍스트';
  return encoding.toUpperCase();
}

/// 바이트 크기를 읽기 쉬운 문자열로.
String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  const List<String> units = <String>['KB', 'MB', 'GB', 'TB'];
  double value = bytes / 1024;
  int unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit += 1;
  }
  final String text = value >= 100 || value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(1);
  return '$text ${units[unit]}';
}

/// 파일 종류 라벨.
String _kindLabel(String name) {
  final String ext = lowerExtension(name);
  if (CoverCache.isBookName(name)) {
    return '${ext.substring(1).toUpperCase()} 책파일';
  }
  if (TextPreview.isTextName(name)) {
    return '${ext.substring(1).toUpperCase()} 텍스트';
  }
  return ext.isEmpty ? '파일' : ext.substring(1).toUpperCase();
}

/// mime 추정: 주어진 값 우선, 없으면 확장자로.
String _guessMime(String name, String? mimeType) {
  if (mimeType != null && mimeType.isNotEmpty) return mimeType;
  switch (lowerExtension(name)) {
    case '.zip':
      return 'application/zip';
    case '.cbz':
      return 'application/vnd.comicbook+zip';
    case '.rar':
      return 'application/vnd.rar';
    case '.cbr':
      return 'application/vnd.comicbook-rar';
    case '.7z':
      return 'application/x-7z-compressed';
    case '.pdf':
      return 'application/pdf';
    case '.txt':
    case '.text':
    case '.log':
      return 'text/plain';
    case '.md':
    case '.markdown':
      return 'text/markdown';
    case '.csv':
      return 'text/csv';
    case '.tsv':
      return 'text/tab-separated-values';
    case '.json':
      return 'application/json';
    case '.xml':
      return 'application/xml';
    case '.html':
    case '.htm':
      return 'text/html';
    case '.css':
      return 'text/css';
    case '.js':
      return 'text/javascript';
    default:
      return 'application/octet-stream';
  }
}
