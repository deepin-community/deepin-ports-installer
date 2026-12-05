import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/device.dart';
import '../models/flash_state.dart';
import '../models/target.dart';
import '../repository/installer_core.dart';
import '../repository/rust_installer_core.dart';

const Object _unset = Object();

/// Injectable native file picker callback; overridden in widget tests.
typedef FilePickerFn = Future<String?> Function({String? dialogTitle});

Future<String?> defaultPickFile({String? dialogTitle}) async {
  final picked = await FilePicker.pickFile(dialogTitle: dialogTitle);
  return picked?.path;
}

final filePickerProvider = Provider<FilePickerFn>((ref) => defaultPickFile);

/// Active backend implementation provider. Defaults to [RustInstallerCore]
/// (backed by `crates/shared` via `flutter_rust_bridge`); tests can override
/// via `ProviderScope(overrides:)` with `MockInstallerCore`.
final installerCoreProvider = Provider<InstallerCore>(
  (ref) => const RustInstallerCore(),
);

Duration? _noRetry(int retryCount, Object error) => null;

const _kMinLoadingDuration = Duration(milliseconds: 280);

Future<T> _minLoading<T>(Future<T> future) async {
  final delay = Future<void>.delayed(_kMinLoadingDuration);
  try {
    return await future;
  } finally {
    await delay;
  }
}

typedef DeviceImageKey = ({DeviceArch arch, String soc});

final deviceGroupsProvider = FutureProvider<List<DeviceGroup>>(
  (ref) => _minLoading(ref.watch(installerCoreProvider).listDeviceGroups()),
  retry: _noRetry,
);

final deviceImagesProvider =
    FutureProvider.family<List<OnlineImage>, DeviceImageKey>(
  (ref, key) => _minLoading(
    ref.watch(installerCoreProvider).listImages(arch: key.arch, soc: key.soc),
  ),
  retry: _noRetry,
);

final targetsProvider = FutureProvider.autoDispose<List<TargetDevice>>(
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
  final TargetDevice? selectedTarget;
  final FlashStatus? lastFlashStatus;

  SelectedDevice? get selectedDevice {
    final source = selectedSource;
    return source is CatalogDeviceSource ? source.device : null;
  }

  TargetKind? get requiredTargetKind {
    final source = selectedSource;
    return switch (source) {
      CatalogDeviceSource(:final device) => device.requiredTargetKind,
      LocalFileSource() => TargetKind.block,
      null => null,
    };
  }

  bool get isFlashing => lastFlashStatus?.phase.isActive ?? false;

  bool get canFlash =>
      selectedSource != null && selectedTarget != null && !isFlashing;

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
          : selectedTarget as TargetDevice?,
      lastFlashStatus: identical(lastFlashStatus, _unset)
          ? this.lastFlashStatus
          : lastFlashStatus as FlashStatus?,
    );
  }
}

class InstallerNotifier extends Notifier<InstallerState> {
  @override
  InstallerState build() => const InstallerState();

  void selectDevice(SelectedDevice device) {
    if (state.isFlashing) return;
    final requiredKind = device.requiredTargetKind;
    final clearTarget = state.selectedTarget != null &&
        requiredKind != null &&
        state.selectedTarget!.kind != requiredKind;
    state = state.copyWith(
      selectedSource: CatalogDeviceSource(device),
      selectedTarget: clearTarget ? null : _unset,
      lastFlashStatus: null,
    );
  }

  void selectLocalFile(String path, {String? displayName}) {
    if (state.isFlashing) return;
    final clearTarget = state.selectedTarget != null &&
        state.selectedTarget!.kind != TargetKind.block;
    state = state.copyWith(
      selectedSource: LocalFileSource(path, displayName: displayName),
      selectedTarget: clearTarget ? null : _unset,
      lastFlashStatus: null,
    );
  }

  void selectTarget(TargetDevice target) {
    if (state.isFlashing) return;
    state = state.copyWith(
      selectedTarget: target,
      lastFlashStatus: null,
    );
  }

  void dismissFlashStatus() {
    if (state.isFlashing) return;
    state = state.copyWith(lastFlashStatus: null);
  }

  void clearSelection() {
    if (state.isFlashing) return;
    state = const InstallerState();
  }

  Future<FlashStatus?> startFlashPreview() async {
    if (state.isFlashing) return null;
    final source = state.selectedSource;
    final target = state.selectedTarget;
    if (source == null || target == null) return null;

    final core = ref.read(installerCoreProvider);
    try {
      await for (final status in core.flash(source: source, target: target)) {
        state = state.copyWith(lastFlashStatus: status);
      }
    } catch (error) {
      state = state.copyWith(
        lastFlashStatus: FlashStatus(
          phase: FlashPhase.failed,
          progress: state.lastFlashStatus?.progress,
          stepIndex: state.lastFlashStatus?.stepIndex,
          totalSteps: state.lastFlashStatus?.totalSteps,
          message: '$error',
        ),
      );
    }
    return state.lastFlashStatus;
  }
}

final installerStateProvider =
    NotifierProvider<InstallerNotifier, InstallerState>(InstallerNotifier.new);
