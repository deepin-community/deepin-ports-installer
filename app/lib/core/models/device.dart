import 'package:flutter/foundation.dart';

import 'target.dart';

/// Supported CPU architectures matching `crates/shared/src/catalog/arch.rs`.
enum DeviceArch {
  riscv('RISC-V', 'riscv'),
  arm64('ARM64', 'arm64');

  const DeviceArch(this.label, this.slug);

  final String label;
  final String slug;
}

/// Supported flash methods matching `crates/shared/src/catalog/flash.rs`.
enum FlashViaKind {
  ddWhole('dd-whole'),
  isoWrite('iso-write'),
  ddBootRoot('dd-boot-root'),
  ddEfiRoot('dd-efi-root'),
  ddRoot('dd-root'),
  ddTh1520('dd-th1520'),
  ddA733('dd-a733'),
  fastboot('fastboot'),
  fastbootTh1520('fastboot-th1520'),
  fastbootSpacemit('fastboot-spacemit'),
  rkLoader('rk-loader'),
  rkRoot('rk-root'),
  rkSpi('rk-spi'),
  rkIdbloaderUboot('rk-idbloader-uboot');

  const FlashViaKind(this.id);

  final String id;

  TargetKind get targetKind {
    return switch (this) {
      FlashViaKind.ddWhole ||
      FlashViaKind.isoWrite ||
      FlashViaKind.ddBootRoot ||
      FlashViaKind.ddEfiRoot ||
      FlashViaKind.ddRoot ||
      FlashViaKind.ddTh1520 ||
      FlashViaKind.ddA733 =>
        TargetKind.block,
      FlashViaKind.fastboot ||
      FlashViaKind.fastbootTh1520 ||
      FlashViaKind.fastbootSpacemit =>
        TargetKind.fastboot,
      FlashViaKind.rkLoader ||
      FlashViaKind.rkRoot ||
      FlashViaKind.rkSpi ||
      FlashViaKind.rkIdbloaderUboot =>
        TargetKind.rockusb,
    };
  }
}

/// User-supplied extra file roles matching `Role::is_extra()` in
/// `crates/shared/src/catalog/artifact.rs`.
enum ExtraFileRole {
  loader('loader'),
  bootinfo('bootinfo'),
  fsbl('fsbl'),
  env('env'),
  opensbi('opensbi'),
  boot0('boot0'),
  idbloader('idbloader'),
  uboot('uboot');

  const ExtraFileRole(this.slug);

  final String slug;
}

/// A supported flash method for a [DeviceGroup] and its input requirements.
///
/// Mirrors `FlashMethodDto` in `crates/bridge/src/api.rs`.
@immutable
class FlashMethod {
  const FlashMethod({
    required this.via,
    required this.needsImage,
    this.extraRoles = const [],
  });

  final FlashViaKind via;
  final bool needsImage;
  final List<ExtraFileRole> extraRoles;

  String get id => via.id;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FlashMethod &&
          runtimeType == other.runtimeType &&
          via == other.via &&
          needsImage == other.needsImage &&
          listEquals(extraRoles, other.extraRoles);

  @override
  int get hashCode => Object.hash(
        via,
        needsImage,
        Object.hashAll(extraRoles),
      );
}

/// A group of board models sharing architecture, platform, and SoC.
///
/// Mirrors `DeviceGroup` in `crates/shared/src/catalog/devices.rs`.
class DeviceGroup {
  const DeviceGroup({
    required this.arch,
    required this.platform,
    required this.soc,
    required this.devices,
    this.links = const [],
    this.flashMethods = const [],
  });

  final DeviceArch arch;
  final String platform;
  final String soc;
  final List<String> devices;
  final List<String> links;
  final List<FlashMethod> flashMethods;

  List<String> get flashVia => [
        for (final method in flashMethods) method.id,
      ];
}

/// A concrete device model and flash configuration chosen from a [DeviceGroup].
class SelectedDevice {
  const SelectedDevice({
    required this.group,
    required this.model,
    this.flashVia,
    this.localImagePath,
    this.extraFiles = const {},
  });

  final DeviceGroup group;
  final String model;
  final String? flashVia;
  final String? localImagePath;
  final Map<String, String> extraFiles;

  FlashMethod? get selectedFlashMethod {
    if (group.flashMethods.isEmpty) return null;
    for (final method in group.flashMethods) {
      if (method.id == flashVia) {
        return method;
      }
    }
    return group.flashMethods.first;
  }

  TargetKind? get requiredTargetKind => selectedFlashMethod?.via.targetKind;

  bool isSameDevice(DeviceGroup otherGroup, String otherModel) {
    return group.arch == otherGroup.arch &&
        group.soc == otherGroup.soc &&
        model == otherModel;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SelectedDevice &&
          runtimeType == other.runtimeType &&
          group.soc == other.group.soc &&
          group.arch == other.group.arch &&
          model == other.model &&
          flashVia == other.flashVia &&
          localImagePath == other.localImagePath &&
          mapEquals(extraFiles, other.extraFiles);

  @override
  int get hashCode => Object.hash(
        group.arch,
        group.soc,
        model,
        flashVia,
        localImagePath,
        Object.hashAllUnordered(
          extraFiles.entries.map((e) => Object.hash(e.key, e.value)),
        ),
      );
}

/// Returns the trailing file name component of [path], handling `/` and `\`.
String fileBasename(String path) {
  final normalized = path.replaceAll('\\', '/');
  final idx = normalized.lastIndexOf('/');
  return idx >= 0 && idx + 1 < normalized.length
      ? normalized.substring(idx + 1)
      : path;
}

/// Selected image source for flashing, either a catalog device or a local file.
sealed class ImageSource {
  const ImageSource();

  String get displayLabel;
}

class CatalogDeviceSource extends ImageSource {
  const CatalogDeviceSource(this.device);

  final SelectedDevice device;

  @override
  String get displayLabel => device.model;
}

class LocalFileSource extends ImageSource {
  const LocalFileSource(this.path, {this.displayName});

  final String path;
  final String? displayName;

  @override
  String get displayLabel {
    if (displayName != null && displayName!.isNotEmpty) {
      return displayName!;
    }
    return fileBasename(path);
  }
}
