import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/core/models/target.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'selection_provider.g.dart';

const Object _unset = Object();

@immutable
class SelectionState {
  const SelectionState({this.selectedDevice, this.selectedTarget});

  final SelectedDevice? selectedDevice;
  final TargetDeviceDto? selectedTarget;

  TargetKindDto? get requiredTargetKind => selectedDevice?.requiredTargetKind;

  SelectionState copyWith({
    Object? selectedDevice = _unset,
    Object? selectedTarget = _unset,
  }) {
    return SelectionState(
      selectedDevice: identical(selectedDevice, _unset)
          ? this.selectedDevice
          : selectedDevice as SelectedDevice?,
      selectedTarget: identical(selectedTarget, _unset)
          ? this.selectedTarget
          : selectedTarget as TargetDeviceDto?,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SelectionState &&
          runtimeType == other.runtimeType &&
          selectedDevice == other.selectedDevice &&
          selectedTarget == other.selectedTarget;

  @override
  int get hashCode => Object.hash(selectedDevice, selectedTarget);
}

@Riverpod(keepAlive: true)
class SelectionNotifier extends _$SelectionNotifier {
  @override
  SelectionState build() => const SelectionState();

  void selectDevice(SelectedDevice device) {
    final requiredKind = device.requiredTargetKind;
    final clearTarget =
        state.selectedTarget != null &&
        requiredKind != null &&
        state.selectedTarget!.kind != requiredKind;
    state = state.copyWith(
      selectedDevice: device,
      selectedTarget: clearTarget ? null : _unset,
    );
  }

  void selectTarget(TargetDeviceDto target) {
    state = state.copyWith(selectedTarget: target);
  }
}
