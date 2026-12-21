import 'dart:async';

import 'package:deepin_ports_installer/core/error/app_error.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Holds an [AsyncValue] in [AsyncLoading] for at least [minDuration] once a
/// loading phase begins so fast responses do not flash a spinner briefly.
class MinLoadingAsyncBuilder<T extends Object> extends StatefulWidget {
  const MinLoadingAsyncBuilder({
    super.key,
    required this.value,
    this.minDuration = const Duration(milliseconds: 280),
    this.skipLoadingOnRefresh = false,
    required this.builder,
  });

  final AsyncValue<T> value;
  final Duration minDuration;
  final bool skipLoadingOnRefresh;
  final Widget Function(BuildContext context, AsyncValue<T> value) builder;

  @override
  State<MinLoadingAsyncBuilder<T>> createState() =>
      _MinLoadingAsyncBuilderState<T>();
}

class _MinLoadingAsyncBuilderState<T extends Object>
    extends State<MinLoadingAsyncBuilder<T>> {
  Timer? _timer;
  bool _holdingLoading = false;

  bool _isEffectivelyLoading(AsyncValue<T> v) => widget.skipLoadingOnRefresh
      ? (v.isLoading && !v.hasValue && !v.hasError)
      : v.isLoading;

  void _startHoldTimer() {
    _timer?.cancel();
    _timer = null;
    if (widget.minDuration <= Duration.zero) {
      _holdingLoading = false;
      return;
    }
    _holdingLoading = true;
    _timer = Timer(widget.minDuration, () {
      _timer = null;
      if (!mounted) return;
      setState(() => _holdingLoading = false);
    });
  }

  @override
  void initState() {
    super.initState();
    if (_isEffectivelyLoading(widget.value)) {
      _startHoldTimer();
    }
  }

  @override
  void didUpdateWidget(covariant MinLoadingAsyncBuilder<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.minDuration <= Duration.zero) {
      _timer?.cancel();
      _timer = null;
      _holdingLoading = false;
      return;
    }
    final wasLoading = oldWidget.skipLoadingOnRefresh
        ? (oldWidget.value.isLoading &&
              !oldWidget.value.hasValue &&
              !oldWidget.value.hasError)
        : oldWidget.value.isLoading;
    final isLoading = _isEffectivelyLoading(widget.value);
    if (!wasLoading && isLoading) {
      _startHoldTimer();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final effectiveValue =
        (_holdingLoading || _isEffectivelyLoading(widget.value))
        ? AsyncLoading<T>()
        : widget.value;
    return widget.builder(context, effectiveValue);
  }
}

/// Cross-fades cleanly between [AsyncValue] loading, [AppError], and data
/// states.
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
    this.minLoadingDuration = Duration.zero,
    this.skipLoadingOnRefresh = false,
  });

  final AsyncValue<T> value;
  final WidgetBuilder loading;
  final Widget Function(BuildContext context, AppError error) error;
  final Widget Function(BuildContext context, T data) data;
  final AlignmentGeometry alignment;
  final Duration duration;
  final Duration minLoadingDuration;
  final bool skipLoadingOnRefresh;

  Widget _buildSwitcher(BuildContext context, AsyncValue<T> effectiveValue) {
    final showLoading = skipLoadingOnRefresh
        ? effectiveValue.isLoading &&
              !effectiveValue.hasValue &&
              !effectiveValue.hasError
        : effectiveValue.isLoading;

    final Widget child;
    if (showLoading) {
      child = KeyedSubtree(
        key: const ValueKey('loading'),
        child: loading(context),
      );
    } else {
      child = switch (effectiveValue) {
        AsyncValue(:final error?, :final stackTrace)
            when effectiveValue.hasError =>
          KeyedSubtree(
            key: const ValueKey('error'),
            child: this.error(context, AppError.fromObject(error, stackTrace)),
          ),
        AsyncValue(:final value?) when effectiveValue.hasValue => KeyedSubtree(
          key: const ValueKey('data'),
          child: data(context, value),
        ),
        _ => KeyedSubtree(
          key: const ValueKey('loading'),
          child: loading(context),
        ),
      };
    }

    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (currentChild, previousChildren) => Stack(
        alignment: alignment,
        children: [...previousChildren, ?currentChild],
      ),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (minLoadingDuration > Duration.zero) {
      return MinLoadingAsyncBuilder<T>(
        value: value,
        minDuration: minLoadingDuration,
        skipLoadingOnRefresh: skipLoadingOnRefresh,
        builder: _buildSwitcher,
      );
    }
    return _buildSwitcher(context, value);
  }
}
