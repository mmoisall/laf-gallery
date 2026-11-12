import 'dart:async';

import 'package:flutter/services.dart';

import 'native_channel.dart';

/// How a pinned home-screen shortcut opens its target.
enum PinnedOpenMode { read, preview, gallery, external }

/// A shortcut launch request forwarded by the native side.
class PinnedOpenRequest {
  const PinnedOpenRequest({
    required this.path,
    this.mode = PinnedOpenMode.read,
  });

  final String path;
  final PinnedOpenMode mode;

  /// Parse the native `pinnedOpen` payload.
  ///
  /// Older builds sent a bare path string; newer builds send
  /// `{path, mode}` so each shortcut can use its own open mode.
  static PinnedOpenRequest? tryParse(Object? payload) {
    if (payload is String) {
      return payload.isEmpty ? null : PinnedOpenRequest(path: payload);
    }
    if (payload is Map) {
      final Object? rawPath = payload['path'] ?? payload['filePath'];
      if (rawPath is! String || rawPath.isEmpty) return null;
      final Object? rawMode = payload['mode'];
      final PinnedOpenMode mode = switch (rawMode) {
        'preview' => PinnedOpenMode.preview,
        'gallery' => PinnedOpenMode.gallery,
        'external' => PinnedOpenMode.external,
        _ => PinnedOpenMode.read,
      };
      return PinnedOpenRequest(path: rawPath, mode: mode);
    }
    return null;
  }
}

/// Native bridge (`laf/io`) for opening files with other apps, sharing files
/// through the app's FileProvider and pinning home-screen shortcuts.
class ExternalOpen {
  static const MethodChannel channel = MethodChannel('laf/io');

  static final StreamController<PinnedOpenRequest> _pinned =
      StreamController<PinnedOpenRequest>.broadcast();

  static bool _listenerAdded = false;

  /// Launch `ACTION_VIEW` (chooser, or a specific [packageName]) for a local
  /// file path. Returns false when nothing could handle it (and shows nothing).
  static Future<bool> openWith(
    String filePath, {
    String? mimeType,
    String? packageName,
  }) async {
    final bool? ok = await channel.invokeMethod<bool>('openWith', <String, dynamic>{
      'filePath': filePath,
      'mimeType': ?mimeType,
      'packageName': ?packageName,
    });
    return ok ?? false;
  }

  /// Copy [filePath] into the app-private cache and return the FileProvider
  /// `content://` uri string, or null when the copy failed.
  static Future<String?> shareUri(String filePath, {String? mimeType}) {
    return channel.invokeMethod<String>('shareUri', <String, dynamic>{
      'filePath': filePath,
      'mimeType': ?mimeType,
    });
  }

  /// Pin a home-screen shortcut.
  ///
  /// [mode] is stored in the shortcut intent, so every pinned shortcut can
  /// choose its own open behavior. [target] is kept for compatibility:
  /// `'external'` forces [PinnedOpenMode.external].
  static Future<bool> pinShortcut({
    required String filePath,
    required String label,
    required String target,
    PinnedOpenMode mode = PinnedOpenMode.read,
    String? packageName,
    String? mimeType,
  }) async {
    final PinnedOpenMode effectiveMode = target == 'external'
        ? PinnedOpenMode.external
        : mode;
    final bool? ok = await channel.invokeMethod<bool>('pinShortcut', <String, dynamic>{
      'filePath': filePath,
      'label': label,
      'target': effectiveMode == PinnedOpenMode.external ? 'external' : target,
      'mode': effectiveMode.name,
      'packageName': ?packageName,
      'mimeType': ?mimeType,
    });
    return ok ?? false;
  }

  /// Shortcut opened from a pinned shortcut (cold start or `onNewIntent`).
  static Stream<PinnedOpenRequest> get pinnedOpens {
    _ensureListener();
    return _pinned.stream;
  }

  /// Whether the device supports pinning
  /// (`ShortcutManager.isRequestPinShortcutSupported`).
  static Future<bool> canPinShortcut() async {
    final bool? ok = await channel.invokeMethod<bool>('canPinShortcut');
    return ok ?? false;
  }

  static void _ensureListener() {
    if (_listenerAdded) return;
    _listenerAdded = true;
    // `NativeChannel` owns the single `laf/io` method-call handler; on first
    // install it also asks native to flush pinned intents that arrived during
    // cold start, before this listener existed.
    NativeChannel.addPinnedListener(_onPinnedOpen);
  }

  static void _onPinnedOpen(Object? payload) {
    final PinnedOpenRequest? request = PinnedOpenRequest.tryParse(payload);
    if (request != null && !_pinned.isClosed) _pinned.add(request);
  }
}
