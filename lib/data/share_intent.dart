import 'dart:async';

import 'package:flutter/material.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

import '../app.dart';
import '../screens/open_file.dart';

/// Handles files shared/opened from other apps (SEND / VIEW intents).
class ShareIntentHandler {
  static StreamSubscription<List<SharedMediaFile>>? _sub;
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
  }

  static Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
  }

  static Future<void> _openAll(List<SharedMediaFile> files) async {
    if (_opening || files.isEmpty) return;
    _opening = true;
    try {
      for (final SharedMediaFile f in files) {
        if (f.path.isEmpty) continue;
        final BuildContext? ctx = lafNavigatorKey.currentContext;
        if (ctx == null || !ctx.mounted) continue;
        await openLocalFile(ctx, f.path);
      }
    } finally {
      _opening = false;
    }
  }
}
