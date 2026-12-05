import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Shared dialog shell with sharp corners, subtle 1px border, and soft shadow.
class AppDialog extends StatelessWidget {
  const AppDialog({
    super.key,
    required this.width,
    required this.height,
    required this.child,
  });

  final double width;
  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return Dialog(
      backgroundColor: palette.canvas,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shadowColor: Colors.black.withValues(alpha: 0.18),
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
        side: BorderSide(color: palette.border),
      ),
      child: SizedBox(
        width: width,
        height: height,
        child: child,
      ),
    );
  }
}

/// Displays [contentBuilder] inside an [AppDialog] with a 200ms fade + scale
/// transition, snapshotting the dialog while closing so Impeller composites a
/// single raster image during dismissal without freezing live loading spinners
/// while opening.
Future<T?> showAppDialog<T>({
  required BuildContext context,
  required double width,
  required double height,
  required WidgetBuilder contentBuilder,
  required String barrierLabel,
  bool barrierDismissible = true,
}) {
  final palette = context.palette;

  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: barrierLabel,
    barrierColor: palette.overlay,
    transitionDuration: const Duration(milliseconds: 200),
    pageBuilder: (dialogContext, _, _) => AppDialog(
      width: width,
      height: height,
      child: contentBuilder(dialogContext),
    ),
    transitionBuilder: (_, animation, _, child) {
      return _AppDialogTransition(animation: animation, child: child);
    },
  );
}

class _AppDialogTransition extends StatefulWidget {
  const _AppDialogTransition({
    required this.animation,
    required this.child,
  });

  final Animation<double> animation;
  final Widget child;

  @override
  State<_AppDialogTransition> createState() => _AppDialogTransitionState();
}

class _AppDialogTransitionState extends State<_AppDialogTransition> {
  final SnapshotController _snapshotController = SnapshotController();
  late CurvedAnimation _curvedAnimation;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _initAnimations(widget.animation);
    _updateSnapshotting();
  }

  void _initAnimations(Animation<double> animation) {
    _curvedAnimation = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOut,
      reverseCurve: Curves.easeIn,
    );
    _scaleAnimation = Tween<double>(
      begin: 0.95,
      end: 1.0,
    ).animate(_curvedAnimation);
    animation.addListener(_updateSnapshotting);
    animation.addStatusListener(_handleStatusChange);
  }

  void _detachListeners(Animation<double> animation) {
    animation.removeListener(_updateSnapshotting);
    animation.removeStatusListener(_handleStatusChange);
  }

  void _handleStatusChange(AnimationStatus _) {
    _updateSnapshotting();
  }

  void _updateSnapshotting() {
    // Only snapshot while closing; snapshotting during forward would freeze
    // frame 0 (often a loading spinner) until the 200ms open animation ends.
    _snapshotController.allowSnapshotting =
        !kIsWeb && widget.animation.status == AnimationStatus.reverse;
  }

  @override
  void didUpdateWidget(covariant _AppDialogTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation) {
      _detachListeners(oldWidget.animation);
      _curvedAnimation.dispose();
      _initAnimations(widget.animation);
    }
    _updateSnapshotting();
  }

  @override
  void dispose() {
    _detachListeners(widget.animation);
    _curvedAnimation.dispose();
    _snapshotController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _curvedAnimation,
      child: ScaleTransition(
        scale: _scaleAnimation,
        child: SnapshotWidget(
          controller: _snapshotController,
          mode: SnapshotMode.permissive,
          autoresize: true,
          child: widget.child,
        ),
      ),
    );
  }
}
