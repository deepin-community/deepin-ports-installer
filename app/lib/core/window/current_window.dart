import 'package:window_manager/window_manager.dart';

/// Returns the current native window, or `null` when it is unavailable.
///
/// [WindowManager.getCurrent] throws an [ArgumentError] when window_manager's
/// native library is not loaded, as in widget tests; that is treated as no
/// window being available.
Window? tryGetCurrentWindow() {
  try {
    return WindowManager.instance.getCurrent();
    // ignore: avoid_catching_errors
  } on ArgumentError {
    return null;
  }
}
