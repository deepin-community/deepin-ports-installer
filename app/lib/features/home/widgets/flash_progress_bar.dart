import 'dart:math' as math;

import 'package:deepin_ports_installer/core/models/flash_state.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Thin full-width progress bar pinned to the bottom of the main window.
///
/// Reveals a floating speech bubble on hover displaying the active step,
/// step counter, percentage, and detail message.
class FlashProgressBar extends StatefulWidget {
  const FlashProgressBar({
    super.key,
    required this.status,
    this.suppressBubble = false,
    this.onTap,
  });

  final FlashStatus? status;
  final bool suppressBubble;
  final VoidCallback? onTap;

  @override
  State<FlashProgressBar> createState() => _FlashProgressBarState();
}

class _FlashProgressBarState extends State<FlashProgressBar> {
  final OverlayPortalController _controller = OverlayPortalController();
  bool _isHovered = false;
  Rect? _anchorRect;
  double? _pointerX;

  bool _isVisible(FlashStatus? s) => s != null;

  @override
  void didUpdateWidget(covariant FlashProgressBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final visible = _isVisible(widget.status);
    if (!visible && _isHovered) {
      _isHovered = false;
      _anchorRect = null;
      _pointerX = null;
    }
    if ((visible && !widget.suppressBubble) || !_controller.isShowing) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.isShowing) return;
      if (_isVisible(widget.status) && !widget.suppressBubble) return;
      _controller.hide();
    });
  }

  void _updateHoverGeometry(Offset globalPosition) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final overlayBox =
        Overlay.maybeOf(context)?.context.findRenderObject() as RenderBox?;
    final origin = box.localToGlobal(Offset.zero, ancestor: overlayBox);
    final pointerLocalX = overlayBox != null
        ? overlayBox.globalToLocal(globalPosition).dx
        : globalPosition.dx;

    setState(() {
      _isHovered = true;
      _anchorRect = origin & box.size;
      _pointerX = pointerLocalX;
    });
    if (!widget.suppressBubble && !_controller.isShowing) {
      _controller.show();
    }
  }

  void _handleExit() {
    if (!mounted) return;
    setState(() {
      _isHovered = false;
    });
    if (_controller.isShowing) {
      _controller.hide();
    }
  }

  void _handleTap() {
    final onTap = widget.onTap;
    if (onTap == null) return;
    if (_isHovered) {
      setState(() => _isHovered = false);
    }
    if (_controller.isShowing) {
      _controller.hide();
    }
    onTap();
  }

  Color _fillColorFor(AppPalette palette, FlashPhase phase) {
    return switch (phase) {
      FlashPhase.completed => palette.success,
      FlashPhase.failed => palette.danger,
      FlashPhase.cancelling || FlashPhase.cancelled => palette.warning,
      _ => palette.primary,
    };
  }

  double? _effectiveProgress(FlashStatus status) {
    if (status.phase == FlashPhase.completed) return 1.0;
    if (status.progress != null) return status.progress!.clamp(0.0, 1.0);
    if (status.phase == FlashPhase.failed) return 1.0;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final status = widget.status;
    final visible = _isVisible(status);
    final palette = context.palette;

    return OverlayPortal(
      controller: _controller,
      overlayChildBuilder: (overlayContext) {
        final anchorRect = _anchorRect;
        final currentStatus = widget.status;
        if (widget.suppressBubble ||
            anchorRect == null ||
            currentStatus == null) {
          return const SizedBox.shrink();
        }

        return IgnorePointer(
          child: CustomMultiChildLayout(
            delegate: _ProgressBubbleLayoutDelegate(
              barRect: anchorRect,
              pointerX: _pointerX ?? anchorRect.center.dx,
            ),
            children: [
              LayoutId(
                id: _BubbleSlot.bubble,
                child: _ProgressBubbleContent(
                  status: currentStatus,
                  effectiveProgress: _effectiveProgress(currentStatus),
                  fillColor: _fillColorFor(palette, currentStatus.phase),
                ),
              ),
              LayoutId(
                id: _BubbleSlot.tail,
                child: CustomPaint(
                  size: const Size(10, 6),
                  painter: _BubbleTailPainter(color: palette.text),
                ),
              ),
            ],
          ),
        );
      },
      child: !visible || status == null
          ? const SizedBox.shrink()
          : _buildBar(context, palette, status),
    );
  }

  Widget _buildBar(
    BuildContext context,
    AppPalette palette,
    FlashStatus status,
  ) {
    final l10n = context.l10n;
    final fillColor = _fillColorFor(palette, status.phase);
    final effectiveProgress = _effectiveProgress(status);
    final phaseLabel = status.phase.label(l10n);
    final progressText = effectiveProgress != null
        ? '${(effectiveProgress * 100).round()}%'
        : l10n.flashProgressIndeterminate;

    final isClickable = widget.onTap != null;

    return MouseRegion(
      cursor: isClickable ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (event) => _updateHoverGeometry(event.position),
      onHover: (event) => _updateHoverGeometry(event.position),
      onExit: (_) => _handleExit(),
      child: Semantics(
        label: phaseLabel,
        value: progressText,
        button: isClickable,
        onTap: isClickable ? _handleTap : null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: isClickable ? _handleTap : null,
          child: SizedBox(
            height: 18,
            width: double.infinity,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                height: _isHovered ? 8 : 6,
                width: double.infinity,
                color: palette.surfaceActive,
                child: effectiveProgress == null
                    ? LinearProgressIndicator(
                        minHeight: 8,
                        backgroundColor: Colors.transparent,
                        valueColor: AlwaysStoppedAnimation<Color>(fillColor),
                      )
                    : TweenAnimationBuilder<double>(
                        tween: Tween<double>(end: effectiveProgress),
                        duration: const Duration(milliseconds: 180),
                        curve: Curves.easeOut,
                        builder: (context, value, _) {
                          return Align(
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: value.clamp(0.0, 1.0),
                              heightFactor: 1,
                              child: ColoredBox(color: fillColor),
                            ),
                          );
                        },
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProgressBubbleContent extends StatelessWidget {
  const _ProgressBubbleContent({
    required this.status,
    required this.effectiveProgress,
    required this.fillColor,
  });

  final FlashStatus status;
  final double? effectiveProgress;
  final Color fillColor;

  Widget _buildStatusIndicator(AppPalette palette) {
    final (icon, color) = switch (status.phase) {
      FlashPhase.preparing => (
        Icons.hourglass_top_rounded,
        palette.textInverse,
      ),
      FlashPhase.downloading => (Icons.download_rounded, palette.textInverse),
      FlashPhase.extracting => (Icons.unarchive_rounded, palette.textInverse),
      FlashPhase.verifying => (
        Icons.verified_user_rounded,
        palette.textInverse,
      ),
      FlashPhase.writing => (Icons.bolt_rounded, palette.textInverse),
      FlashPhase.syncing => (Icons.sync_rounded, palette.textInverse),
      FlashPhase.cancelling => (Icons.hourglass_top_rounded, palette.warning),
      FlashPhase.cancelled => (Icons.cancel_rounded, palette.warning),
      FlashPhase.completed => (Icons.check_circle_rounded, palette.success),
      FlashPhase.failed => (Icons.error_rounded, palette.danger),
    };
    return Icon(icon, size: 14, color: color);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
    final phaseLabel = status.phase.label(l10n);
    final hasSteps = status.stepIndex != null && status.totalSteps != null;
    final progressLabel = effectiveProgress != null
        ? '${(effectiveProgress! * 100).round()}%'
        : l10n.flashProgressIndeterminate;

    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 200, maxWidth: 280),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: palette.text,
          borderRadius: BorderRadius.circular(8),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.16),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildStatusIndicator(palette),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      runSpacing: 2,
                      children: [
                        Text(
                          phaseLabel,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: palette.textInverse,
                          ),
                        ),
                        if (hasSteps)
                          Text(
                            l10n.flashStepCounter(
                              status.stepIndex!,
                              status.totalSteps!,
                            ),
                            style: TextStyle(
                              fontSize: 12,
                              color: palette.textInverse.withValues(
                                alpha: 0.72,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 16),
              child: Text(
                progressLabel,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: palette.textInverse,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _BubbleSlot { bubble, tail }

class _ProgressBubbleLayoutDelegate extends MultiChildLayoutDelegate {
  _ProgressBubbleLayoutDelegate({
    required this.barRect,
    required this.pointerX,
  });

  final Rect barRect;
  final double pointerX;

  @override
  void performLayout(Size size) {
    final bubbleSize = layoutChild(
      _BubbleSlot.bubble,
      BoxConstraints.loose(size),
    );
    final tailSize = layoutChild(_BubbleSlot.tail, BoxConstraints.loose(size));

    const margin = 8.0;
    const gap = 6.0;
    final trackTop = barRect.bottom - 8.0;

    final maxBubbleX = math.max(margin, size.width - bubbleSize.width - margin);
    final bubbleX = (pointerX - bubbleSize.width / 2).clamp(margin, maxBubbleX);

    final tailY = math.max(margin, trackTop - gap - tailSize.height);
    final bubbleY = math.max(margin, tailY - bubbleSize.height + 1.0);

    final minTailX = bubbleX + 8.0;
    final maxTailX = math.max(
      minTailX,
      bubbleX + bubbleSize.width - tailSize.width - 8.0,
    );
    final tailX = (pointerX - tailSize.width / 2).clamp(minTailX, maxTailX);

    positionChild(_BubbleSlot.bubble, Offset(bubbleX, bubbleY));
    positionChild(_BubbleSlot.tail, Offset(tailX, tailY));
  }

  @override
  bool shouldRelayout(covariant _ProgressBubbleLayoutDelegate oldDelegate) {
    return oldDelegate.barRect != barRect || oldDelegate.pointerX != pointerX;
  }
}

class _BubbleTailPainter extends CustomPainter {
  const _BubbleTailPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width / 2, size.height)
      ..lineTo(size.width, 0)
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );
  }

  @override
  bool shouldRepaint(covariant _BubbleTailPainter oldDelegate) {
    return oldDelegate.color != color;
  }
}
