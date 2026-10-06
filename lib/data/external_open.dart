import 'dart:async';

import 'package:flutter/services.dart';

import 'native_channel.dart';

/// An installed app that can open a given mime type via `ACTION_VIEW`.
class OpenWithTarget {
  final String package;
  final String label;

  const OpenWithTarget(this.package, this.label);

  @override
  String toString() => 'OpenWithTarget($package, $label)';
}

/// Native bridge (`laf/io`) for opening files with other apps, sharing files
/// through the app's FileProvider and pinning home-screen shortcuts.
class ExternalOpen {
  static const MethodChannel channel = MethodChannel('laf/io');

  static final StreamController<String> _pinned =
      StreamController<String>.broadcast();

  static bool _listenerAdded = false;

  /// Apps that can view the given mime type (label localized). Empty when none.
  static Future<List<OpenWithTarget>> resolveOpeners(String mimeType) async {
    final List<Object?>? raw = await channel.invokeMethod<List<Object?>>(
      'resolveOpeners',
      <String, dynamic>{'mimeType': mimeType},
    );
    if (raw == null) return const <OpenWithTarget>[];
    final List<OpenWithTarget> out = <OpenWithTarget>[];
    for (final Object? entry in raw) {
      if (entry is! Map) continue;
      final String pkg = entry['package']?.toString() ?? '';
      if (pkg.isEmpty) continue;
      out.add(OpenWithTarget(pkg, entry['label']?.toString() ?? pkg));
    }
    return out;
  }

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
  /// [target] `'laf'` opens LAF reading mode for the path; `'external'` opens
  /// the file with [packageName] directly.
  static Future<bool> pinShortcut({
    required String filePath,
    required String label,
    required String target,
    String? packageName,
    String? mimeType,
  }) async {
    final bool? ok = await channel.invokeMethod<bool>('pinShortcut', <String, dynamic>{
      'filePath': filePath,
      'label': label,
      'target': target,
      'packageName': ?packageName,
      'mimeType': ?mimeType,
    });
    return ok ?? false;
  }

  /// Path opened from a pinned shortcut (cold start or `onNewIntent`).
  static Stream<String> get pinnedOpens {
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

  static void _onPinnedOpen(String path) {
    if (!_pinned.isClosed) _pinned.add(path);
  }
}
