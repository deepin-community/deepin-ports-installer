import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import '../../../core/models/flash_state.dart';
import '../../../core/state/installer_providers.dart';
import '../../../l10n/flash_l10n.dart';

/// Intercepts desktop window close requests during active flashes and prompts
/// confirmation before cancelling the in-flight operation.
class FlashWindowCloseGuard extends ConsumerStatefulWidget {
  // Non-const: holds an optional `ffi.Finalizable` Window override.
  // ignore: prefer_const_constructors_in_immutables
  FlashWindowCloseGuard({
    super.key,
    this.window,
    this.onExitStarted,
    required this.child,
  });

  final Window? window;
  final VoidCallback? onExitStarted;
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
    if (oldWidget.window != widget.window) {
      _detachWindowListener();
      _attachWindowListener();
    }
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
    if (listenerId != null) {
      _window?.removeListener(listenerId);
      _windowListenerId = null;
    }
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
    final phase = status.phase;
    final isWriting =
        phase == FlashPhase.writing || phase == FlashPhase.syncing;
    bool? shouldExit;
    try {
      shouldExit = await showDialog<bool>(
        context: context,
        barrierDismissible: true,
        builder: (dialogContext) {
          final l10n = dialogContext.l10n;
          return AlertDialog(
            title: Text(l10n.exitConfirmTitle),
            content: Text(
              isWriting
                  ? l10n.exitConfirmWritingMessage
                  : l10n.exitConfirmMessage,
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(l10n.exitConfirmKeepFlashing),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(l10n.exitConfirmStopAndExit),
              ),
            ],
          );
        },
      );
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
