import 'dart:async';

import 'package:flutter/material.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

import '../app.dart';
import '../screens/open_file.dart';
import 'external_open.dart';

/// Handles files shared/opened from other apps (SEND / VIEW intents) and
/// files opened from a pinned home-screen shortcut.
class ShareIntentHandler {
  static StreamSubscription<List<SharedMediaFile>>? _sub;
  static StreamSubscription<PinnedOpenRequest>? _pinSub;
  static bool _opening = false;

  static Future<void> setup() async {
    try {
      final List<SharedMediaFile> initial =
          await ReceiveSharingIntent.instance.getInitialMedia();
      await _openAll(initial);
    } catch (_) {}

    _sub?.cancel();
    _sub = ReceiveSharingIntent.instance
        .getMediaStream()
        .listen(_openAll, onError: (Object _) {});

    // 홈 화면 바로가기로 들어온 경로(콜드 스타트 포함).
    _pinSub?.cancel();
    _pinSub = ExternalOpen.pinnedOpens.listen(_openPinned, onError: (Object _) {});
  }

  static Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
    await _pinSub?.cancel();
    _pinSub = null;
  }

  static Future<void> _openPinned(PinnedOpenRequest request) async {
    if (_opening || request.path.isEmpty) return;
    _opening = true;
    try {
      final BuildContext? ctx = lafNavigatorKey.currentContext;
      if (ctx == null || !ctx.mounted) return;
      await openPinnedPath(ctx, request.path, mode: request.mode);
    } finally {
      _opening = false;
    }
  }

  static Future<void> _openAll(List<SharedMediaFile> files) async {
    if (_opening || files.isEmpty) return;
    _opening = true;
    try {
      for (final SharedMediaFile f in files) {
        if (f.path.isEmpty) continue;
        final BuildContext? ctx = lafNavigatorKey.currentContext;
        if (ctx == null || !ctx.mounted) continue;
        await openLocalFile(ctx, f.path, fromExternal: true);
      }
    } finally {
      _opening = false;
    }
  }
}
