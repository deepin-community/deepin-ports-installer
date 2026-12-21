import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

/// Custom frameless title bar matching `origin/legacy` TitleBar.tsx:
/// 32px height, `DragToMoveArea` title/logo region, and custom-drawn
/// minimize/close buttons backed by `window_manager`.
class AppHeaderBar extends StatelessWidget {
  // Non-const: holds an optional `ffi.Finalizable` Window override.
  // ignore: prefer_const_constructors_in_immutables
  AppHeaderBar({super.key, this.window, this.onOpenSettings});

  /// Optional window override for widget tests; defaults to the current native
  /// window when omitted.
  final Window? window;

  /// Callback invoked when the top-right settings icon button is pressed.
  final VoidCallback? onOpenSettings;

  Window? _resolveWindow() {
    if (window != null) return window;
    try {
      return WindowManager.instance.getCurrent();
    } on ArgumentError {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;

    return SizedBox(
      height: 32,
      child: Row(
        children: [
          Expanded(
            child: DragToMoveArea(
              window: window,
              child: Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SvgPicture.asset(
                        'assets/logo.svg',
                        width: 20,
                        height: 20,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        l10n.appTitle,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: palette.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (onOpenSettings != null)
            _WindowControlButton(
              tooltip: l10n.menuTooltip,
              onPressed: onOpenSettings!,
              child: Icon(
                Icons.menu_rounded,
                size: 16,
                color: palette.textSoft,
              ),
            ),
          _WindowControlButton(
            tooltip: l10n.minimizeTooltip,
            onPressed: () => _resolveWindow()?.minimize(),
            child: CustomPaint(
              size: const Size(12, 12),
              painter: _MinimizeIconPainter(color: palette.textSoft),
            ),
          ),
          _WindowControlButton(
            tooltip: l10n.closeTooltip,
            onPressed: () => _resolveWindow()?.close(),
            child: CustomPaint(
              size: const Size(12, 12),
              painter: _CloseIconPainter(color: palette.textSoft),
            ),
          ),
        ],
      ),
    );
  }
}

class _WindowControlButton extends StatefulWidget {
  const _WindowControlButton({
    required this.tooltip,
    required this.onPressed,
    required this.child,
  });

  final String tooltip;
  final VoidCallback onPressed;
  final Widget child;

  @override
  State<_WindowControlButton> createState() => _WindowControlButtonState();
}

class _WindowControlButtonState extends State<_WindowControlButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final backgroundColor = _pressed
        ? palette.surfaceStrong
        : (_hovered ? palette.surfaceActive : Colors.transparent);

    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onPressed,
          child: ColoredBox(
            color: backgroundColor,
            child: SizedBox(
              width: 48,
              height: 32,
              child: Center(child: widget.child),
            ),
          ),
        ),
      ),
    );
  }
}

class _MinimizeIconPainter extends CustomPainter {
  const _MinimizeIconPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;

    final y = size.height / 2;
    canvas.drawLine(Offset(1, y), Offset(size.width - 1, y), paint);
  }

  @override
  bool shouldRepaint(covariant _MinimizeIconPainter oldDelegate) {
    return oldDelegate.color != color;
  }
}

class _CloseIconPainter extends CustomPainter {
  const _CloseIconPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;

    const inset = 1.5;
    canvas.drawLine(
      const Offset(inset, inset),
      Offset(size.width - inset, size.height - inset),
      paint,
    );
    canvas.drawLine(
      Offset(size.width - inset, inset),
      Offset(inset, size.height - inset),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _CloseIconPainter oldDelegate) {
    return oldDelegate.color != color;
  }
}
