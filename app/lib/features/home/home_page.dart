import 'package:flutter_confetti/flutter_confetti.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/models/flash_state.dart';
import '../../core/models/target.dart';
import '../../core/state/installer_providers.dart';
import '../../l10n/catalog_l10n.dart';
import '../../l10n/flash_l10n.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_header_bar.dart';
import '../device_identify/device_identify_dialog.dart';
import '../target_select/target_select_dialog.dart';
import 'widgets/dashed_pill_button.dart';
import 'widgets/flash_progress_bar.dart';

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
  final _targetShakeKey = GlobalKey<_ShakeBoxState>();
  final _flashShakeKey = GlobalKey<_ShakeBoxState>();
  final List<OverlayEntry> _confettiEntries = [];
  final List<ConfettiController> _confettiControllers = [];
  bool _isSnackBarVisible = false;
  int _snackBarToken = 0;

  @override
  void dispose() {
    for (final controller in _confettiControllers) {
      controller.kill();
    }
    _confettiControllers.clear();
    for (final entry in _confettiEntries) {
      if (entry.mounted) {
        entry.remove();
      }
    }
    _confettiEntries.clear();
    super.dispose();
  }

  Future<void> _openDeviceDialog() async {
    final selected = await showDeviceIdentifyDialog(context);
    if (selected != null) {
      ref.read(installerStateProvider.notifier).selectDevice(selected);
    }
  }

  Future<void> _openTargetDialog() async {
    final state = ref.read(installerStateProvider);
    if (state.selectedSource == null) {
      _targetShakeKey.currentState?.shake();
      _showMessage(context.l10n.selectDeviceFirstMessage);
      return;
    }
    final selected = await showTargetSelectDialog(context);
    if (selected != null) {
      ref.read(installerStateProvider.notifier).selectTarget(selected);
    }
  }

  Future<void> _handleFlashTap() async {
    final state = ref.read(installerStateProvider);
    final source = state.selectedSource;
    final target = state.selectedTarget;
    if (source == null) {
      _flashShakeKey.currentState?.shake();
      _showMessage(context.l10n.selectDeviceFirstMessage);
      return;
    }
    if (target == null) {
      _flashShakeKey.currentState?.shake();
      _showMessage(context.l10n.selectTargetFirstMessage);
      return;
    }
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    final result = await ref
        .read(installerStateProvider.notifier)
        .startFlash();
    if (!mounted) return;
    result.fold((status) {
      if (status.phase == FlashPhase.completed) {
        _launchSuccessConfetti();
      }
      final l10n = context.l10n;
      final message =
          status.phase == FlashPhase.completed && status.message.isEmpty
          ? l10n.flashCompletedMessage(
              source.localizedLabel(l10n),
              target.name,
            )
          : status.message;
      _showMessage(message);
    }, (error) => _showMessage(error.message));
  }

  void _launchSuccessConfetti() {
    final overlay = Overlay.maybeOf(context);
    if (overlay == null) return;

    const baseOptions = ConfettiOptions(
      particleCount: 45,
      spread: 55,
      startVelocity: 40,
      gravity: 0.9,
      y: 0.88,
      particleDuration: Duration(milliseconds: 2400),
    );

    final cannons = [
      baseOptions.copyWith(angle: 60, x: 0.08),
      baseOptions.copyWith(angle: 120, x: 0.92),
    ];

    for (final options in cannons) {
      late final ConfettiController controller;
      controller = Confetti.launch(
        context,
        options: options,
        insertInOverlay: (entry) {
          _confettiEntries.add(entry);
          overlay.insert(entry);
        },
        onFinished: (entry) {
          _confettiEntries.remove(entry);
          _confettiControllers.remove(controller);
          if (entry.mounted) {
            entry.remove();
          }
        },
      );
      _confettiControllers.add(controller);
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
    final palette = context.palette;
    final l10n = context.l10n;
    final state = ref.watch(installerStateProvider);
    final source = state.selectedSource;
    final target = state.selectedTarget;
    final isFlashing = state.isFlashing;
    final targetIcon = target == null
        ? Icons.storage_rounded
        : (target.busType == 'MMC'
              ? Icons.sd_storage_rounded
              : (target.kind.isUsb || target.busType == 'USB'
                    ? Icons.usb_rounded
                    : Icons.storage_rounded));

    return Scaffold(
      body: Stack(
        children: [
          Column(
            children: [
              AppHeaderBar(window: widget.window),
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 40),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 760),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final columnWidth = constraints.maxWidth / 3;
                          const connectorGapFromCenter = 46.0;
                          final lineWidth =
                              (columnWidth - connectorGapFromCenter * 2).clamp(
                                0.0,
                                double.infinity,
                              );

                          return Stack(
                            children: [
                              if (lineWidth > 0) ...[
                                Positioned(
                                  top: 39,
                                  left:
                                      columnWidth * 0.5 +
                                      connectorGapFromCenter,
                                  width: lineWidth,
                                  height: 2,
                                  child: ColoredBox(color: palette.border),
                                ),
                                Positioned(
                                  top: 39,
                                  left:
                                      columnWidth * 1.5 +
                                      connectorGapFromCenter,
                                  width: lineWidth,
                                  height: 2,
                                  child: ColoredBox(color: palette.border),
                                ),
                              ],
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: _WizardStep(
                                      icon: Icons.add_circle,
                                      iconColor: source != null
                                          ? palette.primary
                                          : palette.textMuted,
                                      semanticsLabel:
                                          l10n.selectDeviceSemantics,
                                      child: _StepSelectButton(
                                        label:
                                            source?.localizedLabel(l10n) ??
                                            l10n.selectDeviceButtonLabel,
                                        isSelected: source != null,
                                        onPressed: isFlashing
                                            ? null
                                            : _openDeviceDialog,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: _WizardStep(
                                      icon: targetIcon,
                                      iconColor: target != null
                                          ? palette.primary
                                          : (source != null
                                                ? palette.textMuted
                                                : palette.surfaceStrong),
                                      semanticsLabel:
                                          l10n.selectTargetSemantics,
                                      child: _ShakeBox(
                                        key: _targetShakeKey,
                                        child: source == null
                                            ? DashedPillButton(
                                                label: l10n
                                                    .selectTargetButtonLabel,
                                                isDisabled: true,
                                                onPressed: _openTargetDialog,
                                              )
                                            : _StepSelectButton(
                                                label:
                                                    target?.name ??
                                                    l10n.selectTargetButtonLabel,
                                                isSelected: target != null,
                                                onPressed: isFlashing
                                                    ? null
                                                    : _openTargetDialog,
                                              ),
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: _WizardStep(
                                      icon: Icons.bolt_rounded,
                                      iconColor: palette.warning,
                                      semanticsLabel:
                                          l10n.startFlashingSemantics,
                                      child: _ShakeBox(
                                        key: _flashShakeKey,
                                        child: SizedBox(
                                          width: 172,
                                          height: 40,
                                          child: FilledButton.icon(
                                            onPressed: isFlashing
                                                ? null
                                                : _handleFlashTap,
                                            icon: isFlashing
                                                ? const SizedBox(
                                                    width: 14,
                                                    height: 14,
                                                    child:
                                                        CircularProgressIndicator(
                                                          strokeWidth: 2,
                                                        ),
                                                  )
                                                : const Icon(
                                                    Icons.bolt_rounded,
                                                    size: 16,
                                                  ),
                                            label: Text(
                                              isFlashing
                                                  ? l10n.flashingButtonLabel
                                                  : l10n.flashButtonLabel,
                                            ),
                                            style: FilledButton.styleFrom(
                                              shape: const StadiumBorder(),
                                              elevation: 2,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: FlashProgressBar(
              status: state.lastFlashStatus,
              suppressBubble: _isSnackBarVisible,
            ),
          ),
        ],
      ),
    );
  }
}

class _ShakeBox extends StatefulWidget {
  const _ShakeBox({super.key, required this.child});

  final Widget child;

  @override
  State<_ShakeBox> createState() => _ShakeBoxState();
}

class _ShakeBoxState extends State<_ShakeBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _offset;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
    );
    _offset = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0, end: -8), weight: 1),
      TweenSequenceItem(tween: Tween(begin: -8, end: 8), weight: 2),
      TweenSequenceItem(tween: Tween(begin: 8, end: -6), weight: 2),
      TweenSequenceItem(tween: Tween(begin: -6, end: 6), weight: 2),
      TweenSequenceItem(tween: Tween(begin: 6, end: -3), weight: 2),
      TweenSequenceItem(tween: Tween(begin: -3, end: 0), weight: 1),
    ]).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void shake() {
    _controller.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _offset,
      builder: (context, child) =>
          Transform.translate(offset: Offset(_offset.value, 0), child: child),
      child: widget.child,
    );
  }
}

class _StepSelectButton extends StatelessWidget {
  const _StepSelectButton({
    required this.label,
    required this.isSelected,
    required this.onPressed,
  });

  final String label;
  final bool isSelected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return SizedBox(
      width: 172,
      height: 40,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          backgroundColor: isSelected ? palette.primarySoft : palette.canvas,
          foregroundColor: isSelected ? palette.primaryText : palette.textMuted,
          side: BorderSide(
            color: isSelected ? palette.primaryBorder : palette.borderStrong,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14),
        ),
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}

class _WizardStep extends StatelessWidget {
  const _WizardStep({
    required this.icon,
    required this.iconColor,
    required this.semanticsLabel,
    required this.child,
  });

  final IconData icon;
  final Color iconColor;
  final String semanticsLabel;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            label: semanticsLabel,
            image: true,
            child: SizedBox(
              width: 80,
              height: 80,
              child: Center(child: Icon(icon, size: 40, color: iconColor)),
            ),
          ),
          const SizedBox(height: 32),
          child,
        ],
      ),
    );
  }
}
