import 'dart:async';

import 'package:deepin_ports_installer/core/error/app_error.dart';
import 'package:deepin_ports_installer/core/logging/app_logging.dart';
import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/core/models/flash_state.dart';
import 'package:deepin_ports_installer/core/models/target.dart';
import 'package:deepin_ports_installer/core/repository/rust_installer_core.dart';
import 'package:deepin_ports_installer/core/state/catalog_providers.dart';
import 'package:deepin_ports_installer/core/state/selection_provider.dart';
import 'package:result_dart/result_dart.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'flash_provider.g.dart';

class _ActiveFlash() {
  bool cancelRequested = false;
  bool hasReceivedEvent = false;
  final Completer<AppResult<FlashStatus>> completer = Completer();
  StreamSubscription<AppResult<FlashStatus>>? subscription;
}

@Riverpod(keepAlive: true)
class FlashNotifier() extends _$FlashNotifier {
  _ActiveFlash? _active;

  bool get _isBusy => _active != null || (state?.phase.isActive ?? false);

  bool _isCurrent(_ActiveFlash active) =>
      ref.mounted && _active == active && !active.completer.isCompleted;

  @override
  FlashStatus? build() {
    final core = ref.watch(installerCoreProvider);
    ref.listen(selectionProvider, (previous, next) {
      if (previous != next && !_isBusy) {
        state = null;
      }
    });
    ref.onDispose(() {
      final active = _active;
      _active = null;
      if (active == null) return;
      if (!active.cancelRequested) {
        active.cancelRequested = true;
        core.cancelFlash();
      }
      final sub = active.subscription;
      if (sub != null) {
        unawaited(sub.cancel());
      }
      if (!active.completer.isCompleted) {
        active.completer.complete(
          const Failure(
            FlashError(
              'Flash operation cancelled because provider was disposed.',
            ),
          ),
        );
      }
    });
    return null;
  }

  void reset() {
    if (_isBusy) return;
    state = null;
  }

  FlashStatus _statusWithPhase(
    FlashPhase phase, {
    FlashStatus? incoming,
    String message = '',
  }) {
    final prev = state;
    return FlashStatus(
      phase: phase,
      progress: incoming?.progress ?? prev?.progress,
      stepIndex: incoming?.stepIndex ?? prev?.stepIndex,
      totalSteps: incoming?.totalSteps ?? prev?.totalSteps,
      message: message,
    );
  }

  AsyncAppResult<FlashStatus> startFlash() async {
    if (_isBusy) {
      return const Failure(
        FlashError('A flash operation is already in progress.'),
      );
    }
    final selection = ref.read(selectionProvider);
    final device = selection.selectedDevice;
    final target = selection.selectedTarget;
    if (device == null) {
      return const Failure(FlashError('Please select a device first.'));
    }
    if (target == null) {
      return const Failure(FlashError('Please select a target drive first.'));
    }

    final core = ref.read(installerCoreProvider);
    return _runFlash(
      core,
      device: device,
      target: target,
    ).onFailure(logAppError);
  }

  Future<void> cancelFlash({
    Duration timeout = const Duration(seconds: 60),
  }) async {
    if (!_isBusy) return;
    final active = _active;
    if (active == null) return;
    if (!active.cancelRequested) {
      active.cancelRequested = true;
      state = _statusWithPhase(FlashPhase.cancelling);
      ref.read(installerCoreProvider).cancelFlash();
    }
    if (active.completer.isCompleted) return;
    try {
      await active.completer.future.timeout(timeout);
    } on TimeoutException {
      _fail(
        active,
        const FlashError(
          'Cancellation timed out; the background flash operation did not stop in time.',
        ),
      );
    }
  }

  void _fail(_ActiveFlash active, AppError error) {
    if (!_isCurrent(active)) return;
    _active = null;
    final sub = active.subscription;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    state = _statusWithPhase(FlashPhase.failed, message: error.message);
    active.completer.complete(Failure(error));
  }

  AsyncAppResult<FlashStatus> _runFlash(
    RustInstallerCore core, {
    required SelectedDevice device,
    required TargetDeviceDto target,
  }) async {
    final active = _ActiveFlash();
    _active = active;
    state = const FlashStatus(phase: FlashPhase.preparing, message: '');

    final Stream<AppResult<FlashStatus>> stream;
    try {
      stream = guardResultStream(
        core.flash(device: device, target: target),
        onError: (error, stackTrace) =>
            FlashError('$error', cause: error, stackTrace: stackTrace),
      );
    } catch (error, stackTrace) {
      _active = null;
      final flashError = error is AppError
          ? error
          : FlashError('$error', cause: error, stackTrace: stackTrace);
      state = _statusWithPhase(FlashPhase.failed, message: flashError.message);
      return Failure(flashError);
    }

    late final StreamSubscription<AppResult<FlashStatus>> subscription;
    subscription = stream.listen((event) {
      if (!_isCurrent(active)) return;
      event.fold((status) {
        active.hasReceivedEvent = true;
        state = switch (status.phase) {
          FlashPhase.cancelled => _statusWithPhase(
            FlashPhase.cancelled,
            incoming: status,
            message: status.message,
          ),
          _ when active.cancelRequested && status.phase.isActive =>
            _statusWithPhase(FlashPhase.cancelling, incoming: status),
          _ => status,
        };
      }, (error) => _fail(active, error));
    }, onDone: () => _finishOnDone(active));
    active.subscription = subscription;
    return active.completer.future;
  }

  void _finishOnDone(_ActiveFlash active) {
    if (!_isCurrent(active)) return;
    _active = null;

    final last = state;
    final wasCancelRequested = active.cancelRequested;

    if (!active.hasReceivedEvent || last == null) {
      if (wasCancelRequested) {
        const cancelled = FlashStatus(phase: FlashPhase.cancelled, message: '');
        state = cancelled;
        active.completer.complete(const Success(cancelled));
        return;
      }
      const msg = 'Flash operation ended without reporting a status.';
      state = const FlashStatus(phase: FlashPhase.failed, message: msg);
      active.completer.complete(const Failure(FlashError(msg)));
      return;
    }

    switch (last.phase) {
      case FlashPhase.cancelled:
        active.completer.complete(Success(last));
      case FlashPhase.failed:
        active.completer.complete(Failure(FlashError(last.message)));
      case _ when last.phase.isActive && wasCancelRequested:
        final cancelled = _statusWithPhase(FlashPhase.cancelled);
        state = cancelled;
        active.completer.complete(Success(cancelled));
      case _ when last.phase.isActive:
        const msg = 'Flash operation ended unexpectedly.';
        state = _statusWithPhase(FlashPhase.failed, message: msg);
        active.completer.complete(const Failure(FlashError(msg)));
      default:
        active.completer.complete(Success(last));
    }
  }
}
