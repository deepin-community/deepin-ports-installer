import 'package:material_ui/material_ui.dart';

import '../../../theme/app_theme.dart';

/// Stadium-shaped pill button with a dashed border, matching the legacy
/// "Select target" button style.
class DashedPillButton extends StatefulWidget {
  const DashedPillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.isSelected = false,
    this.isDisabled = false,
  });

  final String label;
  final VoidCallback onPressed;
  final bool isSelected;
  final bool isDisabled;

  @override
  State<DashedPillButton> createState() => _DashedPillButtonState();
}

class _DashedPillButtonState extends State<DashedPillButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    final borderColor = widget.isDisabled
        ? palette.border
        : widget.isSelected
            ? palette.primaryBorder
            : (_hovered ? palette.borderHover : palette.borderStrong);
    final backgroundColor = widget.isDisabled
        ? palette.surfaceHover
        : widget.isSelected
            ? palette.primarySoft
            : (_pressed ? palette.surfaceHover : palette.canvas);
    final textColor = widget.isDisabled
        ? palette.textFaint
        : widget.isSelected
            ? palette.primaryText
            : (_hovered ? palette.textSecondary : palette.textSoft);

    return MouseRegion(
      cursor: widget.isDisabled
          ? SystemMouseCursors.basic
          : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        onTapDown: (_) {
          if (!widget.isDisabled) {
            setState(() => _pressed = true);
          }
        },
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onPressed,
        child: CustomPaint(
          painter: _DashedStadiumPainter(
            color: borderColor,
            strokeWidth: 1.2,
          ),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: 172,
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            decoration: ShapeDecoration(
              color: backgroundColor,
              shape: const StadiumBorder(),
              shadows: widget.isDisabled
                  ? const []
                  : [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.04),
                        blurRadius: 3,
                        offset: const Offset(0, 1),
                      ),
                    ],
            ),
            child: Center(
              child: Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight:
                      widget.isSelected ? FontWeight.w500 : FontWeight.w400,
                  color: textColor,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedStadiumPainter extends CustomPainter {
  const _DashedStadiumPainter({
    required this.color,
    required this.strokeWidth,
  });

  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(strokeWidth / 2),
      Radius.circular(size.height / 2),
    );
    final path = Path()..addRRect(rrect);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    const dashLength = 5.0;
    const gapLength = 4.0;

    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = (distance + dashLength).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance = next + gapLength;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedStadiumPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}
