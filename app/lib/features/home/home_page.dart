import 'package:deepin_ports_installer/core/models/flash_state.dart';
import 'package:deepin_ports_installer/core/models/target.dart';
import 'package:deepin_ports_installer/core/state/installer_providers.dart';
import 'package:deepin_ports_installer/features/device_identify/device_identify_dialog.dart';
import 'package:deepin_ports_installer/features/home/widgets/cancel_flash_dialog.dart';
import 'package:deepin_ports_installer/features/home/widgets/confetti_launcher.dart';
import 'package:deepin_ports_installer/features/home/widgets/flash_error_dialog.dart';
import 'package:deepin_ports_installer/features/home/widgets/flash_progress_bar.dart';
import 'package:deepin_ports_installer/features/home/widgets/flash_wizard.dart';
import 'package:deepin_ports_installer/features/home/widgets/manifest_loading_view.dart';
import 'package:deepin_ports_installer/features/home/widgets/mounted_target_dialog.dart';
import 'package:deepin_ports_installer/features/home/widgets/window_close_guard.dart';
import 'package:deepin_ports_installer/features/settings/settings_dialog.dart';
import 'package:deepin_ports_installer/features/target_select/target_select_dialog.dart';
import 'package:deepin_ports_installer/l10n/catalog_l10n.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/widgets/app_header_bar.dart';
import 'package:deepin_ports_installer/widgets/async_state_switcher.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

/// Main three-step flashing wizard replicating `origin/legacy` Home.tsx.
class HomePage extends ConsumerStatefulWidget {
  // Non-const: holds an optional `ffi.Finalizable` Window override.
  // ignore: prefer_const_constructors_in_immutables
  HomePage({super.key, this.window});

  final Window? window;

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  final _targetShakeKey = GlobalKey<ShakeBoxState>();
  final _flashShakeKey = GlobalKey<ShakeBoxState>();
  final _confetti = SuccessConfettiLauncher();
  bool _isExiting = false;
  bool _isCancelDialogOpen = false;
  bool _isMountedDialogOpen = false;
  bool _isErrorDialogOpen = false;
  bool _isSettingsDialogOpen = false;
  bool _isSnackBarVisible = false;
  bool _hasRetriedManifest = false;
  int _snackBarToken = 0;

  @override
  void dispose() {
    _confetti.dispose();
    super.dispose();
  }

  Future<void> _openDeviceDialog() async {
    final selected = await showDeviceIdentifyDialog(context);
    if (!mounted || selected == null) return;
    if (ref.read(flashProvider)?.phase.isActive ?? false) return;
    ref.read(selectionProvider.notifier).selectDevice(selected);
  }

  Future<void> _openTargetDialog() async {
    final selection = ref.read(selectionProvider);
    if (selection.selectedDevice == null) {
      _targetShakeKey.currentState?.shake();
      _showMessage(context.l10n.selectDeviceFirstMessage);
      return;
    }
    final selected = await showTargetSelectDialog(context);
    if (!mounted || selected == null) return;
    if (ref.read(flashProvider)?.phase.isActive ?? false) return;
    ref.read(selectionProvider.notifier).selectTarget(selected);
  }

  Future<void> _handleFlashTap() async {
    final selection = ref.read(selectionProvider);
    final device = selection.selectedDevice;
    final target = selection.selectedTarget;
    if (device == null) {
      _flashShakeKey.currentState?.shake();
      _showMessage(context.l10n.selectDeviceFirstMessage);
      return;
    }
    if (target == null) {
      _flashShakeKey.currentState?.shake();
      _showMessage(context.l10n.selectTargetFirstMessage);
      return;
    }
    if (target.isMounted) {
      if (_isMountedDialogOpen || _isExiting) return;
      _isMountedDialogOpen = true;
      bool? confirmed;
      try {
        confirmed = await showMountedTargetDialog(context, target: target);
      } finally {
        _isMountedDialogOpen = false;
      }
      if (confirmed != true || !mounted || _isExiting) return;
    }
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    final result = await ref.read(flashProvider.notifier).startFlash();
    if (!mounted || _isExiting) return;
    result.fold((status) {
      if (status.phase == FlashPhase.completed) {
        _confetti.launch(context);
      }
      final l10n = context.l10n;
      final message = switch (status.phase) {
        FlashPhase.completed when status.message.isEmpty =>
          l10n.flashCompletedMessage(
            l10n.deviceModelLabel(device.model),
            target.name,
          ),
        FlashPhase.cancelled when status.message.isEmpty =>
          l10n.flashCancelledMessage,
        _ => status.message,
      };
      if (message.isNotEmpty) {
        _showMessage(message);
      }
    }, (error) => _showMessage(error.message));
  }

  Future<bool> _confirmCancelFlash({
    required FlashPhase phase,
    required bool exitApp,
  }) async {
    if (_isCancelDialogOpen || _isExiting) return false;
    _isCancelDialogOpen = true;
    try {
      final confirmed = await showCancelFlashDialog(
        context,
        phase: phase,
        exitApp: exitApp,
      );
      return confirmed == true;
    } finally {
      _isCancelDialogOpen = false;
    }
  }

  Future<void> _handleCancelTap() async {
    final status = ref.read(flashProvider);
    if (status == null ||
        !status.phase.isActive ||
        status.phase == FlashPhase.cancelling) {
      return;
    }
    final shouldCancel = await _confirmCancelFlash(
      phase: status.phase,
      exitApp: false,
    );
    if (!shouldCancel || !mounted || _isExiting) return;
    await ref.read(flashProvider.notifier).cancelFlash();
  }

  Future<void> _openErrorDialog(FlashStatus status) async {
    if (_isErrorDialogOpen || _isExiting) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    _isErrorDialogOpen = true;
    try {
      await showFlashErrorDialog(context, status: status);
    } finally {
      _isErrorDialogOpen = false;
    }
  }

  Future<void> _openSettingsDialog() async {
    if (_isSettingsDialogOpen || _isExiting) return;
    _isSettingsDialogOpen = true;
    try {
      await showSettingsDialog(context);
    } finally {
      _isSettingsDialogOpen = false;
    }
  }

  void _showMessage(String message) {
    final token = ++_snackBarToken;
    setState(() => _isSnackBarVisible = true);
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    final feature = messenger.showSnackBar(SnackBar(content: Text(message)));
    feature.closed.then((_) {
      if (mounted && _snackBarToken == token) {
        setState(() => _isSnackBarVisible = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final asyncManifest = ref.watch(manifestProvider);
    final selection = ref.watch(selectionProvider);
    final isFlashing = ref.watch(
      flashProvider.select((s) => s?.phase.isActive ?? false),
    );
    final isCancelling = ref.watch(
      flashProvider.select((s) => s?.phase == FlashPhase.cancelling),
    );

    return FlashWindowCloseGuard(
      window: widget.window,
      onExitStarted: () => _isExiting = true,
      confirmExit: (phase) => _confirmCancelFlash(phase: phase, exitApp: true),
      child: Scaffold(
        body: Stack(
          children: [
            Column(
              children: [
                AppHeaderBar(
                  window: widget.window,
                  onOpenSettings: _openSettingsDialog,
                ),
                Expanded(
                  child: AsyncValueSwitcher<ManifestState>(
                    value: asyncManifest,
                    minLoadingDuration: _hasRetriedManifest
                        ? const Duration(milliseconds: 280)
                        : Duration.zero,
                    loading: (_) => const ManifestLoadingView(),
                    error: (_, error) => ManifestErrorView(
                      error: error,
                      onRetry: () {
                        setState(() => _hasRetriedManifest = true);
                        ref.read(manifestProvider.notifier).retry();
                      },
                      onContinueOffline: () {
                        ref.read(manifestProvider.notifier).continueOffline();
                      },
                    ),
                    data: (_, _) => FlashWizard(
                      device: selection.selectedDevice,
                      target: selection.selectedTarget,
                      isFlashing: isFlashing,
                      isCancelling: isCancelling,
                      targetShakeKey: _targetShakeKey,
                      flashShakeKey: _flashShakeKey,
                      onSelectDevice: _openDeviceDialog,
                      onSelectTarget: _openTargetDialog,
                      onFlash: _handleFlashTap,
                      onCancel: _handleCancelTap,
                    ),
                  ),
                ),
              ],
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Consumer(
                builder: (context, ref, _) {
                  final flashStatus = ref.watch(flashProvider);
                  final canInspectError =
                      flashStatus != null &&
                      flashStatus.phase == FlashPhase.failed &&
                      flashStatus.message.trim().isNotEmpty;
                  return FlashProgressBar(
                    status: flashStatus,
                    suppressBubble: _isSnackBarVisible,
                    onTap: canInspectError
                        ? () => _openErrorDialog(flashStatus)
                        : null,
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
