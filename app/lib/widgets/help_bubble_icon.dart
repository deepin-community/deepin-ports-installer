import 'dart:math' as math;

import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Small question-mark icon that reveals a speech-bubble annotation on hover.
class HelpBubbleIcon extends StatefulWidget {
  const HelpBubbleIcon({super.key, required this.message});

  final String message;

  @override
  State<HelpBubbleIcon> createState() => _HelpBubbleIconState();
}

class _HelpBubbleIconState extends State<HelpBubbleIcon> {
  final OverlayPortalController _controller = OverlayPortalController();
  bool _isHovered = false;
  Rect? _anchorRect;

  void _handleEnter() {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final overlayBox =
        Overlay.maybeOf(context)?.context.findRenderObject() as RenderBox?;
    final origin = box.localToGlobal(Offset.zero, ancestor: overlayBox);
    setState(() {
      _isHovered = true;
      _anchorRect = origin & box.size;
    });
    if (!_controller.isShowing) {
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

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return OverlayPortal(
      controller: _controller,
      overlayChildBuilder: (overlayContext) {
        final anchorRect = _anchorRect;
        if (anchorRect == null) return const SizedBox.shrink();

        return IgnorePointer(
          child: CustomMultiChildLayout(
            delegate: _HelpBubbleLayoutDelegate(anchorRect: anchorRect),
            children: [
              LayoutId(
                id: _BubbleSlot.bubble,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 220),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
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
                    child: Text(
                      widget.message,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        color: palette.textInverse,
                      ),
                    ),
                  ),
                ),
              ),
              LayoutId(
                id: _BubbleSlot.tail,
                child: CustomPaint(
                  size: const Size(10, 6),
                  painter: _BubbleTailPainter(
                    color: palette.text,
                    pointUp: anchorRect.top < 64,
                  ),
                ),
              ),
            ],
          ),
        );
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.help,
        onEnter: (_) => _handleEnter(),
        onExit: (_) => _handleExit(),
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: Icon(
            Icons.help_outline_rounded,
            size: 14,
            color: _isHovered ? palette.primaryText : palette.textFaint,
          ),
        ),
      ),
    );
  }
}

enum _BubbleSlot { bubble, tail }

class _HelpBubbleLayoutDelegate extends MultiChildLayoutDelegate {
  _HelpBubbleLayoutDelegate({required this.anchorRect});

  final Rect anchorRect;

  @override
  void performLayout(Size size) {
    final bubbleSize = layoutChild(
      _BubbleSlot.bubble,
      BoxConstraints.loose(size),
    );
    final tailSize = layoutChild(_BubbleSlot.tail, BoxConstraints.loose(size));

    final showBelow = anchorRect.top < 64;
    const margin = 8.0;
    const gap = 4.0;

    final maxBubbleX = math.max(margin, size.width - bubbleSize.width - margin);
    final bubbleX = (anchorRect.center.dx - bubbleSize.width / 2).clamp(
      margin,
      maxBubbleX,
    );

    final double bubbleY;
    final double tailY;
    if (showBelow) {
      tailY = anchorRect.bottom + gap;
      bubbleY = tailY + tailSize.height - 1.0;
    } else {
      tailY = anchorRect.top - gap - tailSize.height;
      bubbleY = tailY - bubbleSize.height + 1.0;
    }

    final minTailX = bubbleX + 8.0;
    final maxTailX = math.max(
      minTailX,
      bubbleX + bubbleSize.width - tailSize.width - 8.0,
    );
    final tailX = (anchorRect.center.dx - tailSize.width / 2).clamp(
      minTailX,
      maxTailX,
    );

    positionChild(_BubbleSlot.bubble, Offset(bubbleX, bubbleY));
    positionChild(_BubbleSlot.tail, Offset(tailX, tailY));
  }

  @override
  bool shouldRelayout(covariant _HelpBubbleLayoutDelegate oldDelegate) {
    return oldDelegate.anchorRect != anchorRect;
  }
}

class _BubbleTailPainter extends CustomPainter {
  const _BubbleTailPainter({required this.color, required this.pointUp});

  final Color color;
  final bool pointUp;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path();
    if (pointUp) {
      path
        ..moveTo(0, size.height)
        ..lineTo(size.width / 2, 0)
        ..lineTo(size.width, size.height)
        ..close();
    } else {
      path
        ..moveTo(0, 0)
        ..lineTo(size.width / 2, size.height)
        ..lineTo(size.width, 0)
        ..close();
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );
  }

  @override
  bool shouldRepaint(covariant _BubbleTailPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.pointUp != pointUp;
  }
}
