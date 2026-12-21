import 'package:deepin_ports_installer/core/models/flash_state.dart';
import 'package:deepin_ports_installer/core/state/installer_providers.dart';
import 'package:deepin_ports_installer/features/home/widgets/cancel_flash_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

/// Intercepts desktop window close requests during active flashes and prompts
/// confirmation before cancelling the in-flight operation.
class FlashWindowCloseGuard extends ConsumerStatefulWidget {
  // Non-const: holds an optional `ffi.Finalizable` Window override.
  // ignore: prefer_const_constructors_in_immutables
  FlashWindowCloseGuard({
    super.key,
    this.window,
    this.onExitStarted,
    this.confirmExit,
    required this.child,
  });

  final Window? window;
  final VoidCallback? onExitStarted;
  final Future<bool> Function(FlashPhase phase)? confirmExit;
  final Widget child;

  @override
  ConsumerState<FlashWindowCloseGuard> createState() =>
      _FlashWindowCloseGuardState();
}

class _FlashWindowCloseGuardState extends ConsumerState<FlashWindowCloseGuard> {
  Window? _window;
  ListenerId? _windowListenerId;
  bool _isCloseDialogOpen = false;
  bool _isExiting = false;

  @override
  void initState() {
    super.initState();
    _attachWindowListener();
  }

  @override
  void didUpdateWidget(covariant FlashWindowCloseGuard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.window == widget.window) return;
    _detachWindowListener();
    _attachWindowListener();
  }

  Window? _resolveWindow() {
    if (widget.window != null) return widget.window;
    try {
      return WindowManager.instance.getCurrent();
    } on ArgumentError {
      return null;
    }
  }

  void _attachWindowListener() {
    _window = _resolveWindow();
    _windowListenerId = _window?.addListener(_handleWindowEvent);
  }

  void _detachWindowListener() {
    final listenerId = _windowListenerId;
    if (listenerId == null) return;
    _window?.removeListener(listenerId);
    _windowListenerId = null;
  }

  Future<void> _handleWindowEvent(WindowEvent event) async {
    if (event is! WindowCloseRequestedEvent) return;
    final request = event.request;
    if (!mounted) return;
    final status = ref.read(flashProvider);
    if (status == null || !status.phase.isActive) return;
    if (_isCloseDialogOpen || _isExiting) {
      request.cancel();
      return;
    }

    _isCloseDialogOpen = true;
    bool? shouldExit;
    try {
      final confirm = widget.confirmExit;
      if (confirm != null) {
        shouldExit = await confirm(status.phase);
      } else {
        shouldExit =
            await showCancelFlashDialog(
              context,
              phase: status.phase,
              exitApp: true,
            ) ==
            true;
      }
    } finally {
      _isCloseDialogOpen = false;
    }

    if (shouldExit != true || !mounted) {
      request.cancel();
      return;
    }

    _isExiting = true;
    widget.onExitStarted?.call();
    await ref.read(flashProvider.notifier).cancelFlash();
  }

  @override
  void dispose() {
    _detachWindowListener();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
