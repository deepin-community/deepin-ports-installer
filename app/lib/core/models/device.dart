import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';

import '../../rust/api.dart';

export '../../rust/api.dart'
    show
        DeviceArchDto,
        DeviceGroupDto,
        ExtraRequirementDto,
        ExtraRoleDto,
        FlashMethodDto,
        FlashViaDto,
        ImageDto;

/// Default GPT logical sector size in bytes.
const int defaultSectorSize = 512;

/// 4 KiB-aligned GPT logical sector size in bytes.
const int sectorSize4k = 4096;

/// Formats [bytes] with [base] (`1024` for IEC or `1000` for SI) and [units].
String formatByteSize(
  int bytes, {
  required int base,
  required List<String> units,
}) {
  var value = bytes.toDouble();
  var unitIndex = 0;
  while (value >= base && unitIndex < units.length - 1) {
    value /= base;
    unitIndex++;
  }
  final decimals = unitIndex == 0 ? 0 : 1;
  return '${value.toStringAsFixed(decimals)} ${units[unitIndex]}';
}

extension DeviceGroupDtoX on DeviceGroupDto {
  /// Returns the matching [FlashMethodDto] for [flashVia], falling back to the
  /// first available method when omitted or unmatched.
  FlashMethodDto? resolveFlashMethod(String? flashVia) {
    return flashMethods.firstWhereOrNull((method) => method.id == flashVia) ??
        flashMethods.firstOrNull;
  }
}

extension ImageDtoX on ImageDto {
  /// Formats [sizeBytes] using binary IEC units (`B`, `KiB`, `MiB`, `GiB`, `TiB`).
  String get formattedSize => formatByteSize(
    sizeBytes.toInt(),
    base: 1024,
    units: const ['B', 'KiB', 'MiB', 'GiB', 'TiB'],
  );
}

/// A concrete device model and flash configuration chosen from a [DeviceGroupDto].
@immutable
class SelectedDevice {
  const SelectedDevice({
    required this.group,
    required this.model,
    this.flashVia,
    this.onlineImage,
    this.localImagePath,
    this.extraFiles = const {},
    this.sectorSize = defaultSectorSize,
    this.verifyFiles = true,
  });

  final DeviceGroupDto group;
  final String model;
  final String? flashVia;
  final ImageDto? onlineImage;
  final String? localImagePath;
  final Map<String, String> extraFiles;
  final int sectorSize;
  final bool verifyFiles;

  static const _extraFilesEquality = MapEquality<String, String>();

  FlashMethodDto? get selectedFlashMethod => group.resolveFlashMethod(flashVia);

  TargetKindDto? get requiredTargetKind => selectedFlashMethod?.targetKind;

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
          verifyFiles == other.verifyFiles &&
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
    verifyFiles,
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
