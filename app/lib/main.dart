import 'package:deepin_ports_installer/app.dart';
import 'package:deepin_ports_installer/core/logging/app_logging.dart';
import 'package:deepin_ports_installer/core/state/app_provider_observer.dart';
import 'package:deepin_ports_installer/rust/rust_bridge.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:result_dart/result_dart.dart';
import 'package:window_manager/window_manager.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  setupAppLogging();
  await ensureRustBridgeInitialized().onFailure(logAppError);
  _configureDesktopWindow();
  runApp(
    ProviderScope(
      observers: const [AppProviderObserver()],
      retry: noProviderRetry,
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
  window.title = 'deepin Ports Installer';
  window.titleBarStyle = TitleBarStyle.hidden;
  window.isWindowControlButtonsVisible = false;
  window.contentSize = fixedSize.toNative();
  window.isResizable = false;
  window.isMaximizable = false;
  window.isFullScreenable = false;
  window.center();
}
