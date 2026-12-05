import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:result_dart/result_dart.dart';

import '../error/app_error.dart';
import '../models/device.dart';
import '../models/flash_state.dart';
import '../models/target.dart';
import '../../rust/api.dart' as rust_api;
import '../../rust/rust_bridge.dart';
import 'flash_preview_stream.dart';
import 'installer_core.dart';

/// [InstallerCore] backed by `crates/shared` via `flutter_rust_bridge`.
///
/// Steps 1 and 2 (`listDeviceGroups` and `listTargets`) query real Rust data;
/// flashing (`flash`) remains unimplemented for now.
class RustInstallerCore implements InstallerCore {
  const RustInstallerCore({
    this.includeAllTargets = false,
    this.flashTickInterval = const Duration(milliseconds: 220),
  });

  final bool includeAllTargets;
  final Duration flashTickInterval;

  @override
  AsyncAppResult<List<DeviceGroup>> listDeviceGroups() {
    return _runBridgeCall(
      () async {
        final dtos = await rust_api.listDeviceGroups();
        return dtos.map(_mapDeviceGroup).toList(growable: false);
      },
      mapError: (msg, err, st) => CatalogError(msg, cause: err, stackTrace: st),
    );
  }

  @override
  AsyncAppResult<List<OnlineImage>> listImages({
    required DeviceArch arch,
    required String soc,
  }) {
    final archDto = switch (arch) {
      DeviceArch.riscv => rust_api.DeviceArchDto.riscv,
      DeviceArch.arm64 => rust_api.DeviceArchDto.arm64,
    };
    return _runBridgeCall(
      () async {
        final dtos = await rust_api.listImages(arch: archDto, soc: soc);
        return dtos.map(_mapOnlineImage).toList(growable: false);
      },
      mapError: (msg, err, st) => CatalogError(msg, cause: err, stackTrace: st),
    );
  }

  @override
  AsyncAppResult<List<TargetDevice>> listTargets() {
    return _runBridgeCall(
      () async {
        final dtos = await rust_api.listTargets(includeAll: includeAllTargets);
        return dtos.map(_mapTargetDevice).toList(growable: false);
      },
      mapError: (msg, err, st) =>
          TargetScanError(msg, cause: err, stackTrace: st),
    );
  }

  @override
  Stream<AppResult<FlashStatus>> flash({
    required ImageSource source,
    required TargetDevice target,
  }) {
    return previewFlashStream(
      source: source,
      target: target,
      tickInterval: flashTickInterval,
    );
  }

  AsyncAppResult<T> _runBridgeCall<T extends Object>(
    Future<T> Function() call, {
    required AppError Function(String message, Object cause, StackTrace stack)
        mapError,
  }) {
    return ensureRustBridgeInitialized().flatMap(
      (_) => guardAsync(
        call,
        onError: (error, stackTrace) =>
            mapError(_formatRustError(error), error, stackTrace),
      ),
    );
  }

  static String _formatRustError(Object error) {
    return switch (error) {
      AnyhowException(:final message) => message,
      PanicException(:final message) => message,
      _ => '$error',
    };
  }

  static DeviceGroup _mapDeviceGroup(rust_api.DeviceGroupDto dto) {
    return DeviceGroup(
      arch: _mapDeviceArch(dto.arch),
      platform: dto.platform,
      soc: dto.soc,
      devices: List<String>.unmodifiable(dto.devices),
      links: List<String>.unmodifiable(dto.links),
      flashMethods: List<FlashMethod>.unmodifiable(
        dto.flashMethods.map(_mapFlashMethod),
      ),
    );
  }

  static OnlineImage _mapOnlineImage(rust_api.ImageDto dto) {
    return OnlineImage(
      arch: _mapDeviceArch(dto.arch),
      device: dto.device,
      variant: dto.variant,
      sizeBytes: dto.sizeBytes.toInt(),
      date: dto.date,
      link: dto.link,
    );
  }

  static DeviceArch _mapDeviceArch(rust_api.DeviceArchDto arch) {
    return switch (arch) {
      rust_api.DeviceArchDto.riscv => DeviceArch.riscv,
      rust_api.DeviceArchDto.arm64 => DeviceArch.arm64,
    };
  }

  static FlashMethod _mapFlashMethod(rust_api.FlashMethodDto dto) {
    return FlashMethod(
      via: _mapFlashVia(dto.via),
      needsImage: dto.needsImage,
      extraRoles: List<ExtraFileRole>.unmodifiable(
        dto.extraRoles.map(_mapExtraRole),
      ),
      supportsSectorSize: dto.supportsSectorSize,
    );
  }

  static FlashViaKind _mapFlashVia(rust_api.FlashViaDto via) {
    return switch (via) {
      rust_api.FlashViaDto.ddWhole => FlashViaKind.ddWhole,
      rust_api.FlashViaDto.isoWrite => FlashViaKind.isoWrite,
      rust_api.FlashViaDto.ddBootRoot => FlashViaKind.ddBootRoot,
      rust_api.FlashViaDto.ddEfiRoot => FlashViaKind.ddEfiRoot,
      rust_api.FlashViaDto.ddRoot => FlashViaKind.ddRoot,
      rust_api.FlashViaDto.ddTh1520 => FlashViaKind.ddTh1520,
      rust_api.FlashViaDto.ddA733 => FlashViaKind.ddA733,
      rust_api.FlashViaDto.fastboot => FlashViaKind.fastboot,
      rust_api.FlashViaDto.fastbootTh1520 => FlashViaKind.fastbootTh1520,
      rust_api.FlashViaDto.fastbootSpacemit => FlashViaKind.fastbootSpacemit,
      rust_api.FlashViaDto.rkLoader => FlashViaKind.rkLoader,
      rust_api.FlashViaDto.rkRoot => FlashViaKind.rkRoot,
      rust_api.FlashViaDto.rkSpi => FlashViaKind.rkSpi,
      rust_api.FlashViaDto.rkIdbloaderUboot => FlashViaKind.rkIdbloaderUboot,
    };
  }

  static ExtraFileRole _mapExtraRole(rust_api.ExtraRoleDto role) {
    return switch (role) {
      rust_api.ExtraRoleDto.loader => ExtraFileRole.loader,
      rust_api.ExtraRoleDto.bootinfo => ExtraFileRole.bootinfo,
      rust_api.ExtraRoleDto.fsbl => ExtraFileRole.fsbl,
      rust_api.ExtraRoleDto.env => ExtraFileRole.env,
      rust_api.ExtraRoleDto.opensbi => ExtraFileRole.opensbi,
      rust_api.ExtraRoleDto.boot0 => ExtraFileRole.boot0,
      rust_api.ExtraRoleDto.idbloader => ExtraFileRole.idbloader,
      rust_api.ExtraRoleDto.uboot => ExtraFileRole.uboot,
    };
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
