import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/device.dart';
import '../models/target.dart';
import 'flash_provider.dart';

const Object _unset = Object();

@immutable
class SelectionState {
  const SelectionState({this.selectedSource, this.selectedTarget});

  final ImageSource? selectedSource;
  final TargetDeviceDto? selectedTarget;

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

  SelectionState copyWith({
    Object? selectedSource = _unset,
    Object? selectedTarget = _unset,
  }) {
    return SelectionState(
      selectedSource: identical(selectedSource, _unset)
          ? this.selectedSource
          : selectedSource as ImageSource?,
      selectedTarget: identical(selectedTarget, _unset)
          ? this.selectedTarget
          : selectedTarget as TargetDeviceDto?,
    );
  }
}

class SelectionNotifier extends Notifier<SelectionState> {
  @override
  SelectionState build() => const SelectionState();

  void selectDevice(SelectedDevice device) {
    if (ref.read(flashProvider.notifier).isBusy) return;
    final requiredKind = device.requiredTargetKind;
    final clearTarget =
        state.selectedTarget != null &&
        requiredKind != null &&
        state.selectedTarget!.kind != requiredKind;
    state = state.copyWith(
      selectedSource: CatalogDeviceSource(device),
      selectedTarget: clearTarget ? null : _unset,
    );
    ref.read(flashProvider.notifier).reset();
  }

  void selectTarget(TargetDeviceDto target) {
    if (ref.read(flashProvider.notifier).isBusy) return;
    state = state.copyWith(selectedTarget: target);
    ref.read(flashProvider.notifier).reset();
  }
}

final selectionProvider =
    NotifierProvider<SelectionNotifier, SelectionState>(SelectionNotifier.new);
