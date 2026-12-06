import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:result_dart/result_dart.dart';

import '../error/app_error.dart';
import '../logging/app_logging.dart';
import '../models/device.dart';
import '../models/flash_state.dart';
import '../models/target.dart';
import '../repository/installer_core.dart';
import '../repository/rust_installer_core.dart';

const Object _unset = Object();

/// Outcome of invoking a native file picker dialog.
@immutable
sealed class FilePickOutcome {
  const FilePickOutcome();
}

/// User selected a file at [path].
final class FilePicked extends FilePickOutcome {
  const FilePicked(this.path);

  final String path;
}

/// User dismissed the file picker without choosing a file.
final class FilePickCancelled extends FilePickOutcome {
  const FilePickCancelled();
}

/// Injectable native file picker callback; overridden in widget tests.
typedef FilePickerFn = AsyncAppResult<FilePickOutcome> Function({
  String? dialogTitle,
});

AsyncAppResult<FilePickOutcome> defaultPickFile({String? dialogTitle}) {
  return guardAsync(
    () async {
      final picked = await FilePicker.pickFile(dialogTitle: dialogTitle);
      final path = picked?.path;
      if (path == null || path.isEmpty) {
        return const FilePickCancelled();
      }
      return FilePicked(path);
    },
    onError: (error, stackTrace) => FilePickError(
      'Failed to pick file: $error',
      cause: error,
      stackTrace: stackTrace,
    ),
  ).onFailure(logAppError);
}

final filePickerProvider = Provider<FilePickerFn>((ref) => defaultPickFile);

/// Active backend implementation provider. Defaults to [RustInstallerCore]
/// (backed by `crates/shared` via `flutter_rust_bridge`); tests can initialize
/// mock FFI dispatch via `RustLib.initMock`.
final installerCoreProvider = Provider<InstallerCore>(
  (ref) => const RustInstallerCore(),
);

Duration? _noRetry(int retryCount, Object error) => null;

const _kMinLoadingDuration = Duration(milliseconds: 280);

AsyncAppResult<T> _minLoading<T extends Object>(
  AsyncAppResult<T> future,
) async {
  final delay = Future<void>.delayed(_kMinLoadingDuration);
  final result = await guardAsyncResult(() => future).onFailure(logAppError);
  await delay;
  return result;
}

typedef DeviceImageKey = ({DeviceArchDto arch, String soc});

final deviceGroupsProvider = FutureProvider<AppResult<List<DeviceGroupDto>>>(
  (ref) => _minLoading(ref.watch(installerCoreProvider).listDeviceGroups()),
  retry: _noRetry,
);

final deviceImagesProvider =
    FutureProvider.family<AppResult<List<ImageDto>>, DeviceImageKey>(
      (ref, key) => _minLoading(
        ref
            .watch(installerCoreProvider)
            .listImages(arch: key.arch, soc: key.soc),
      ),
      retry: _noRetry,
    );

final targetsProvider =
    FutureProvider.autoDispose<AppResult<List<TargetDeviceDto>>>(
      (ref) => _minLoading(ref.watch(installerCoreProvider).listTargets()),
      retry: _noRetry,
    );

@immutable
class InstallerState {
  const InstallerState({
    this.selectedSource,
    this.selectedTarget,
    this.lastFlashStatus,
  });

  final ImageSource? selectedSource;
  final TargetDeviceDto? selectedTarget;
  final FlashStatus? lastFlashStatus;

  SelectedDevice? get selectedDevice {
    final source = selectedSource;
    return source is CatalogDeviceSource ? source.device : null;
  }

  TargetKindDto? get requiredTargetKind {
    final source = selectedSource;
    return switch (source) {
      CatalogDeviceSource(:final device) => device.requiredTargetKind,
      LocalFileSource() => TargetKindDto.block,
      null => null,
    };
  }

  bool get isFlashing => lastFlashStatus?.phase.isActive ?? false;

  InstallerState copyWith({
    Object? selectedSource = _unset,
    Object? selectedTarget = _unset,
    Object? lastFlashStatus = _unset,
  }) {
    return InstallerState(
      selectedSource: identical(selectedSource, _unset)
          ? this.selectedSource
          : selectedSource as ImageSource?,
      selectedTarget: identical(selectedTarget, _unset)
          ? this.selectedTarget
          : selectedTarget as TargetDeviceDto?,
      lastFlashStatus: identical(lastFlashStatus, _unset)
          ? this.lastFlashStatus
          : lastFlashStatus as FlashStatus?,
    );
  }
}

class InstallerNotifier extends Notifier<InstallerState> {
  bool _flashInFlight = false;

  @override
  InstallerState build() => const InstallerState();

  void selectDevice(SelectedDevice device) {
    if (_flashInFlight || state.isFlashing) return;
    final requiredKind = device.requiredTargetKind;
    final clearTarget =
        state.selectedTarget != null &&
        requiredKind != null &&
        state.selectedTarget!.kind != requiredKind;
    state = state.copyWith(
      selectedSource: CatalogDeviceSource(device),
      selectedTarget: clearTarget ? null : _unset,
      lastFlashStatus: null,
    );
  }

  void selectLocalFile(String path, {String? displayName}) {
    if (_flashInFlight || state.isFlashing) return;
    final clearTarget =
        state.selectedTarget != null &&
        state.selectedTarget!.kind != TargetKindDto.block;
    state = state.copyWith(
      selectedSource: LocalFileSource(path, displayName: displayName),
      selectedTarget: clearTarget ? null : _unset,
      lastFlashStatus: null,
    );
  }

  void selectTarget(TargetDeviceDto target) {
    if (_flashInFlight || state.isFlashing) return;
    state = state.copyWith(selectedTarget: target, lastFlashStatus: null);
  }

  AsyncAppResult<FlashStatus> startFlash() async {
    if (_flashInFlight || state.isFlashing) {
      return const Failure(
        FlashError('A flash operation is already in progress.'),
      );
    }
    final source = state.selectedSource;
    final target = state.selectedTarget;
    if (source == null) {
      return const Failure(FlashError('Please select a device first.'));
    }
    if (target == null) {
      return const Failure(FlashError('Please select a target drive first.'));
    }

    final core = ref.read(installerCoreProvider);
    return _runFlash(core, source: source, target: target)
        .onFailure(logAppError);
  }

  AsyncAppResult<FlashStatus> _runFlash(
    InstallerCore core, {
    required ImageSource source,
    required TargetDeviceDto target,
  }) async {
    _flashInFlight = true;
    state = state.copyWith(lastFlashStatus: null);
    final Stream<AppResult<FlashStatus>> stream;
    try {
      stream = guardResultStream(
        core.flash(source: source, target: target),
        onError: (error, stackTrace) =>
            FlashError('$error', cause: error, stackTrace: stackTrace),
      );
    } catch (error, stackTrace) {
      _flashInFlight = false;
      return Failure(
        error is AppError
            ? error
            : FlashError('$error', cause: error, stackTrace: stackTrace),
      );
    }

    final completer = Completer<AppResult<FlashStatus>>();
    late final StreamSubscription<AppResult<FlashStatus>> subscription;
    subscription = stream.listen(
      (event) {
        if (completer.isCompleted) return;
        event.fold(
          (status) {
            state = state.copyWith(lastFlashStatus: status);
          },
          (error) {
            _flashInFlight = false;
            state = state.copyWith(
              lastFlashStatus: FlashStatus(
                phase: FlashPhase.failed,
                progress: state.lastFlashStatus?.progress,
                stepIndex: state.lastFlashStatus?.stepIndex,
                totalSteps: state.lastFlashStatus?.totalSteps,
                message: error.message,
              ),
            );
            completer.complete(Failure(error));
            unawaited(subscription.cancel());
          },
        );
      },
      onDone: () {
        _flashInFlight = false;
        if (completer.isCompleted) return;
        final lastStatus = state.lastFlashStatus;
        if (lastStatus == null) {
          completer.complete(
            const Failure(
              FlashError('Flash operation ended without reporting a status.'),
            ),
          );
          return;
        }
        if (lastStatus.phase == FlashPhase.failed) {
          completer.complete(Failure(FlashError(lastStatus.message)));
          return;
        }
        if (lastStatus.phase.isActive) {
          const msg = 'Flash operation ended unexpectedly.';
          state = state.copyWith(
            lastFlashStatus: FlashStatus(
              phase: FlashPhase.failed,
              progress: lastStatus.progress,
              stepIndex: lastStatus.stepIndex,
              totalSteps: lastStatus.totalSteps,
              message: msg,
            ),
          );
          completer.complete(const Failure(FlashError(msg)));
          return;
        }
        completer.complete(Success(lastStatus));
      },
    );
    return completer.future;
  }
}

final installerStateProvider =
    NotifierProvider<InstallerNotifier, InstallerState>(InstallerNotifier.new);
