import 'package:collection/collection.dart';
import 'package:deepin_ports_installer/rust/api/catalog.dart';
import 'package:deepin_ports_installer/rust/api/targets.dart';
import 'package:deepin_ports_installer/rust/api/validation.dart';
import 'package:flutter/foundation.dart';

export '../../rust/api/catalog.dart'
    show
        ArtifactRoleDto,
        DeviceArchDto,
        DeviceGroupDto,
        FileRequirementDto,
        FlashMethodDto,
        FlashViaDto,
        ImageDto,
        ImageLabelDto,
        ManifestStatusDto;
export '../../rust/api/validation.dart' show FileCheckDto;

/// How the system image is supplied for a flash method that needs an image.
enum ImageSourceMode() { online, localPackage, customFiles }

extension FileCheckDtoX on FileCheckDto {
  bool get isValid => this == FileCheckDto.valid;
}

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
class const SelectedDevice({
  required final DeviceGroupDto group,
  required final String model,
  final String? flashVia,
  final ImageDto? onlineImage,
  final String? localImagePath,
  final Map<ArtifactRoleDto, String> customImageFiles = const {},
  final Map<ArtifactRoleDto, String> extraFiles = const {},
  final int sectorSize = defaultSectorSize,
  final bool verifyFiles = true,
}) {
  static const _mapEquality = MapEquality<ArtifactRoleDto, String>();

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
          _mapEquality.equals(customImageFiles, other.customImageFiles) &&
          _mapEquality.equals(extraFiles, other.extraFiles);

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
    _mapEquality.hash(customImageFiles),
    _mapEquality.hash(extraFiles),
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
