import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/error/app_error.dart';

/// Cross-fades cleanly between [AsyncValue] loading, [AppError], and data
/// states for providers returning [AppResult].
///
/// Sets `skipLoadingOnRefresh: false` by default so explicit refresh/retry
/// actions visibly enter the loading state instead of appearing frozen on the
/// previous state.
class AsyncValueSwitcher<T extends Object> extends StatelessWidget {
  const AsyncValueSwitcher({
    super.key,
    required this.value,
    required this.loading,
    required this.error,
    required this.data,
    this.alignment = Alignment.center,
    this.duration = const Duration(milliseconds: 150),
    this.skipLoadingOnRefresh = false,
  });

  final AsyncValue<AppResult<T>> value;
  final WidgetBuilder loading;
  final Widget Function(BuildContext context, AppError error) error;
  final Widget Function(BuildContext context, T data) data;
  final AlignmentGeometry alignment;
  final Duration duration;
  final bool skipLoadingOnRefresh;

  @override
  Widget build(BuildContext context) {
    final child = value.when(
      skipLoadingOnRefresh: skipLoadingOnRefresh,
      loading: () => KeyedSubtree(
        key: const ValueKey('loading'),
        child: loading(context),
      ),
      error: (err, stack) => KeyedSubtree(
        key: const ValueKey('error'),
        child: error(context, AppError.fromObject(err, stack)),
      ),
      data: (result) => result.fold(
        (items) => KeyedSubtree(
          key: const ValueKey('data'),
          child: data(context, items),
        ),
        (err) => KeyedSubtree(
          key: const ValueKey('error'),
          child: error(context, err),
        ),
      ),
    );

    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (currentChild, previousChildren) => Stack(
        alignment: alignment,
        children: [
          ...previousChildren,
          ?currentChild,
        ],
      ),
      child: child,
    );
  }
}
