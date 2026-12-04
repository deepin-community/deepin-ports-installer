import '../../src/rust/api.dart' as rust_api;
import '../models/device.dart';
import '../models/flash_state.dart';
import '../models/target.dart';
import '../rust/rust_bridge.dart';
import 'installer_core.dart';

/// [InstallerCore] backed by `crates/shared` via `flutter_rust_bridge`.
///
/// Steps 1 and 2 (`listDeviceGroups` and `listTargets`) query real Rust data;
/// flashing (`flash`) remains unimplemented for now.
class RustInstallerCore implements InstallerCore {
  const RustInstallerCore({this.includeAllTargets = false});

  final bool includeAllTargets;

  @override
  Future<List<DeviceGroup>> listDeviceGroups() async {
    await ensureRustBridgeInitialized();
    final dtos = await rust_api.listDeviceGroups();
    return dtos.map(_mapDeviceGroup).toList(growable: false);
  }

  @override
  Future<List<TargetDevice>> listTargets() async {
    await ensureRustBridgeInitialized();
    final dtos = await rust_api.listTargets(includeAll: includeAllTargets);
    return dtos.map(_mapTargetDevice).toList(growable: false);
  }

  @override
  Stream<FlashStatus> flash({
    required ImageSource source,
    required TargetDevice target,
  }) async* {
    yield FlashStatus(
      phase: FlashPhase.failed,
      message:
          'Flashing is not implemented yet (${source.displayLabel} -> ${target.id}).',
    );
  }

  static DeviceGroup _mapDeviceGroup(rust_api.DeviceGroupDto dto) {
    return DeviceGroup(
      arch: switch (dto.arch) {
        rust_api.DeviceArchDto.riscv => DeviceArch.riscv,
        rust_api.DeviceArchDto.arm64 => DeviceArch.arm64,
      },
      platform: dto.platform,
      soc: dto.soc,
      devices: List<String>.unmodifiable(dto.devices),
      links: List<String>.unmodifiable(dto.links),
      flashMethods: List<FlashMethod>.unmodifiable(
        dto.flashMethods.map(_mapFlashMethod),
      ),
    );
  }

  static FlashMethod _mapFlashMethod(rust_api.FlashMethodDto dto) {
    return FlashMethod(
      id: dto.id,
      label: dto.label,
      description: dto.description,
      needsImage: dto.needsImage,
      extraFiles: List<ExtraFileSpec>.unmodifiable(
        dto.extraFiles.map(
          (extra) => ExtraFileSpec(
            role: extra.role,
            label: extra.label,
            hint: extra.hint,
          ),
        ),
      ),
    );
  }

  static TargetDevice _mapTargetDevice(rust_api.TargetDeviceDto dto) {
    return TargetDevice(
      id: dto.id,
      name: dto.name,
      description: dto.description,
      sizeBytes: dto.sizeBytes?.toInt(),
      busType: dto.busType,
      kind: switch (dto.kind) {
        rust_api.TargetKindDto.block => TargetKind.block,
        rust_api.TargetKindDto.fastboot => TargetKind.fastboot,
        rust_api.TargetKindDto.rockusb => TargetKind.rockusb,
      },
      isRemovable: dto.isRemovable,
      isSystem: dto.isSystem,
      isReadOnly: dto.isReadOnly,
      mountpoints: List<String>.unmodifiable(dto.mountpoints),
    );
  }
}
