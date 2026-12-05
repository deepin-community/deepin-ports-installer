import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';

import 'target.dart';

/// Default GPT logical sector size in bytes.
const int defaultSectorSize = 512;

/// 4 KiB-aligned GPT logical sector size in bytes.
const int sectorSize4k = 4096;

/// Supported CPU architectures matching `crates/shared/src/catalog/arch.rs`.
enum DeviceArch {
  riscv,
  arm64,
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

  bool get supportsSectorSize {
    return switch (this) {
      FlashViaKind.ddBootRoot ||
      FlashViaKind.ddEfiRoot ||
      FlashViaKind.ddRoot ||
      FlashViaKind.ddTh1520 ||
      FlashViaKind.ddA733 =>
        true,
      _ => false,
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
    this.supportsSectorSize = false,
  });

  final FlashViaKind via;
  final bool needsImage;
  final List<ExtraFileRole> extraRoles;
  final bool supportsSectorSize;

  String get id => via.id;

  static const _rolesEquality = ListEquality<ExtraFileRole>();

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FlashMethod &&
          runtimeType == other.runtimeType &&
          via == other.via &&
          needsImage == other.needsImage &&
          supportsSectorSize == other.supportsSectorSize &&
          _rolesEquality.equals(extraRoles, other.extraRoles);

  @override
  int get hashCode => Object.hash(
        via,
        needsImage,
        supportsSectorSize,
        _rolesEquality.hash(extraRoles),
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

  /// Returns the matching [FlashMethod] for [flashVia], falling back to the
  /// first available method when omitted or unmatched.
  FlashMethod? resolveFlashMethod(String? flashVia) {
    return flashMethods.firstWhereOrNull((method) => method.id == flashVia) ??
        flashMethods.firstOrNull;
  }
}

/// A single downloadable online image entry mirroring `ImageDto`.
@immutable
class OnlineImage {
  const OnlineImage({
    required this.arch,
    required this.device,
    required this.variant,
    required this.sizeBytes,
    required this.date,
    required this.link,
  });

  final DeviceArch arch;
  final String device;
  final String variant;
  final int sizeBytes;
  final String date;
  final String link;

  /// Formats `YYYYMMDD-HHMMSS` timestamps as `YYYY-MM-DD HH:MM:SS` (matching
  /// `crates/shared/src/catalog/date.rs`), or `YYYY-MM-DD` when only 8 digits
  /// are present.
  String get formattedDate {
    final buf = StringBuffer();
    for (var i = 0; i < date.length; i++) {
      final code = date.codeUnitAt(i);
      if (code >= 0x30 && code <= 0x39) {
        buf.writeCharCode(code);
      }
    }
    final digits = buf.toString();
    if (digits.length == 14) {
      return '${digits.substring(0, 4)}-${digits.substring(4, 6)}-'
          '${digits.substring(6, 8)} ${digits.substring(8, 10)}:'
          '${digits.substring(10, 12)}:${digits.substring(12, 14)}';
    }
    if (digits.length >= 8) {
      return '${digits.substring(0, 4)}-${digits.substring(4, 6)}-'
          '${digits.substring(6, 8)}';
    }
    return date;
  }

  /// Formats [sizeBytes] using binary IEC units (`B`, `KiB`, `MiB`, `GiB`, `TiB`).
  String get formattedSize {
    const units = ['B', 'KiB', 'MiB', 'GiB', 'TiB'];
    var value = sizeBytes.toDouble();
    var unitIndex = 0;
    while (value >= 1024 && unitIndex < units.length - 1) {
      value /= 1024;
      unitIndex++;
    }
    final decimals = unitIndex == 0 ? 0 : 1;
    return '${value.toStringAsFixed(decimals)} ${units[unitIndex]}';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is OnlineImage &&
          runtimeType == other.runtimeType &&
          arch == other.arch &&
          device == other.device &&
          variant == other.variant &&
          sizeBytes == other.sizeBytes &&
          date == other.date &&
          link == other.link;

  @override
  int get hashCode => Object.hash(
        arch,
        device,
        variant,
        sizeBytes,
        date,
        link,
      );
}

/// A concrete device model and flash configuration chosen from a [DeviceGroup].
class SelectedDevice {
  const SelectedDevice({
    required this.group,
    required this.model,
    this.flashVia,
    this.onlineImage,
    this.localImagePath,
    this.extraFiles = const {},
    this.sectorSize = defaultSectorSize,
  });

  final DeviceGroup group;
  final String model;
  final String? flashVia;
  final OnlineImage? onlineImage;
  final String? localImagePath;
  final Map<String, String> extraFiles;
  final int sectorSize;

  static const _extraFilesEquality = MapEquality<String, String>();

  FlashMethod? get selectedFlashMethod => group.resolveFlashMethod(flashVia);

  TargetKind? get requiredTargetKind => selectedFlashMethod?.via.targetKind;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SelectedDevice &&
          runtimeType == other.runtimeType &&
          group.soc == other.group.soc &&
          group.arch == other.group.arch &&
          model == other.model &&
          flashVia == other.flashVia &&
          onlineImage == other.onlineImage &&
          localImagePath == other.localImagePath &&
          sectorSize == other.sectorSize &&
          _extraFilesEquality.equals(extraFiles, other.extraFiles);

  @override
  int get hashCode => Object.hash(
        group.arch,
        group.soc,
        model,
        flashVia,
        onlineImage,
        localImagePath,
        sectorSize,
        _extraFilesEquality.hash(extraFiles),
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
