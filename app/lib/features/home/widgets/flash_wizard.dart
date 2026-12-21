import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/core/models/target.dart';
import 'package:deepin_ports_installer/features/home/widgets/dashed_pill_button.dart';
import 'package:deepin_ports_installer/l10n/catalog_l10n.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Three-step wizard body: select source image/device, pick target medium, and flash.
class const FlashWizard({
  super.key,
  required final SelectedDevice? device,
  required final TargetDeviceDto? target,
  required final bool isFlashing,
  required final bool isCancelling,
  required final GlobalKey<ShakeBoxState> targetShakeKey,
  required final GlobalKey<ShakeBoxState> flashShakeKey,
  required final VoidCallback onSelectDevice,
  required final VoidCallback onSelectTarget,
  required final VoidCallback onFlash,
  required final VoidCallback onCancel,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
    final targetIcon = _targetIconFor(target);

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final columnWidth = constraints.maxWidth / 3;
              const connectorGapFromCenter = 46.0;
              final lineWidth = (columnWidth - connectorGapFromCenter * 2)
                  .clamp(0.0, double.infinity);

              return Stack(
                children: [
                  if (lineWidth > 0) ...[
                    Positioned(
                      top: 39,
                      left: columnWidth * 0.5 + connectorGapFromCenter,
                      width: lineWidth,
                      height: 2,
                      child: ColoredBox(color: palette.border),
                    ),
                    Positioned(
                      top: 39,
                      left: columnWidth * 1.5 + connectorGapFromCenter,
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
                          iconColor: device != null
                              ? palette.primary
                              : palette.textMuted,
                          semanticsLabel: l10n.selectDeviceSemantics,
                          child: _StepSelectButton(
                            label: device != null
                                ? l10n.deviceModelLabel(device!.model)
                                : l10n.selectDeviceButtonLabel,
                            isSelected: device != null,
                            onPressed: isFlashing ? null : onSelectDevice,
                          ),
                        ),
                      ),
                      Expanded(
                        child: _WizardStep(
                          icon: targetIcon,
                          iconColor: target != null
                              ? palette.primary
                              : (device != null
                                    ? palette.textMuted
                                    : palette.surfaceStrong),
                          semanticsLabel: l10n.selectTargetSemantics,
                          child: ShakeBox(
                            key: targetShakeKey,
                            child: device == null
                                ? DashedPillButton(
                                    label: l10n.selectTargetButtonLabel,
                                    onPressed: onSelectTarget,
                                  )
                                : _StepSelectButton(
                                    label:
                                        target?.name ??
                                        l10n.selectTargetButtonLabel,
                                    isSelected: target != null,
                                    onPressed: isFlashing
                                        ? null
                                        : onSelectTarget,
                                  ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: _WizardStep(
                          icon: Icons.bolt_rounded,
                          iconColor: palette.warning,
                          semanticsLabel: l10n.startFlashingSemantics,
                          child: ShakeBox(
                            key: flashShakeKey,
                            child: _FlashActionButton(
                              isFlashing: isFlashing,
                              isCancelling: isCancelling,
                              onFlash: onFlash,
                              onCancel: onCancel,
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
    );
  }
}

IconData _targetIconFor(TargetDeviceDto? target) {
  if (target == null) return Icons.storage_rounded;
  if (target.busType == 'MMC') return Icons.sd_storage_rounded;
  if (target.kind.isUsb || target.busType == 'USB') return Icons.usb_rounded;
  return Icons.storage_rounded;
}

/// Horizontal shake container used to draw attention to prerequisite steps.
class const ShakeBox({super.key, required final Widget child})
    extends StatefulWidget {
  @override
  State<ShakeBox> createState() => ShakeBoxState();
}

class ShakeBoxState()
    extends State<ShakeBox>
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

class const _StepSelectButton({
  required final String label,
  required final bool isSelected,
  required final VoidCallback? onPressed,
}) extends StatelessWidget {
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

class const _FlashActionButton({
  required final bool isFlashing,
  required final bool isCancelling,
  required final VoidCallback onFlash,
  required final VoidCallback onCancel,
}) extends StatefulWidget {
  @override
  State<_FlashActionButton> createState() => _FlashActionButtonState();
}

class _FlashActionButtonState() extends State<_FlashActionButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
    final showCancel = widget.isFlashing && !widget.isCancelling && _isHovered;

    final ButtonStyle style;
    if (showCancel) {
      style = FilledButton.styleFrom(
        backgroundColor: palette.danger,
        foregroundColor: palette.textInverse,
        shape: const StadiumBorder(),
        elevation: 2,
      );
    } else if (widget.isFlashing && !widget.isCancelling) {
      style = FilledButton.styleFrom(
        backgroundColor: palette.surfaceHover,
        foregroundColor: palette.textFaint,
        shape: const StadiumBorder(),
        elevation: 0,
      );
    } else {
      style = FilledButton.styleFrom(
        shape: const StadiumBorder(),
        elevation: 2,
      );
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: SizedBox(
        width: 172,
        height: 40,
        child: FilledButton.icon(
          onPressed: widget.isCancelling
              ? null
              : (widget.isFlashing ? widget.onCancel : widget.onFlash),
          icon: showCancel
              ? const Icon(Icons.close_rounded, size: 16)
              : (widget.isFlashing
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.bolt_rounded, size: 16)),
          label: Text(
            widget.isCancelling
                ? l10n.cancellingButtonLabel
                : (showCancel
                      ? l10n.cancelFlashButtonLabel
                      : (widget.isFlashing
                            ? l10n.flashingButtonLabel
                            : l10n.flashButtonLabel)),
          ),
          style: style,
        ),
      ),
    );
  }
}

class const _WizardStep({
  required final IconData icon,
  required final Color iconColor,
  required final String semanticsLabel,
  required final Widget child,
}) extends StatelessWidget {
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
