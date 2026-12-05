import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import 'app.dart';
import 'core/rust/rust_bridge.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final initResult = await ensureRustBridgeInitialized();
  initResult.onFailure((error) {
    debugPrint(error.message);
  });
  _configureDesktopWindow();
  runApp(
    ProviderScope(
      child: DeepinPortsInstallerApp(),
    ),
  );
}

void _configureDesktopWindow() {
  if (kIsWeb) return;
  final Window? window;
  try {
    window = WindowManager.instance.getCurrent();
  } on ArgumentError {
    return;
  }
  if (window == null) return;

  const fixedSize = Size(800, 480);
  window.title = 'Deepin Ports Installer';
  window.titleBarStyle = TitleBarStyle.hidden;
  window.isWindowControlButtonsVisible = false;
  window.contentSize = fixedSize.toNative();
  window.isResizable = false;
  window.isMaximizable = false;
  window.center();
}
