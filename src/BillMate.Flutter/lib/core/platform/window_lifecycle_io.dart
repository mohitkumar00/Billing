import 'dart:io';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';
import 'backend_supervisor.dart';

class _BillMateWindowListener with WindowListener {
  @override
  Future<void> onWindowClose() async {
    await BackendSupervisor.shutdown();
    await windowManager.setPreventClose(false);
    await windowManager.close();
  }
}

abstract final class WindowLifecycle {
  static final _listener = _BillMateWindowListener();

  static Future<void> init() async {
    if (!Platform.isWindows) return;
    await windowManager.ensureInitialized();
    await windowManager.setMinimumSize(const Size(960, 640));
    await windowManager.setPreventClose(true);
    windowManager.addListener(_listener);
  }
}
