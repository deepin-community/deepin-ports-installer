import 'package:flutter/foundation.dart';

/// Supported CPU architectures matching `crates/shared/src/catalog/arch.rs`.
enum DeviceArch {
  riscv('RISC-V', 'riscv'),
  arm64('ARM64', 'arm64');

  const DeviceArch(this.label, this.slug);

  final String label;
  final String slug;
}

/// User-supplied extra file requirement for a [FlashMethod].
///
/// Mirrors `ExtraFileSpecDto` in `crates/bridge/src/api.rs`.
@immutable
class ExtraFileSpec {
  const ExtraFileSpec({
    required this.role,
    required this.label,
    required this.hint,
  });

  final String role;
  final String label;
  final String hint;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ExtraFileSpec &&
          runtimeType == other.runtimeType &&
          role == other.role &&
          label == other.label &&
          hint == other.hint;

  @override
  int get hashCode => Object.hash(role, label, hint);
}

/// A supported flash method for a [DeviceGroup] and its input requirements.
///
/// Mirrors `FlashMethodDto` in `crates/bridge/src/api.rs`.
@immutable
class FlashMethod {
  const FlashMethod({
    required this.id,
    required this.label,
    required this.description,
    required this.needsImage,
    this.extraFiles = const [],
  });

  final String id;
  final String label;
  final String description;
  final bool needsImage;
  final List<ExtraFileSpec> extraFiles;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FlashMethod &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          label == other.label &&
          description == other.description &&
          needsImage == other.needsImage &&
          listEquals(extraFiles, other.extraFiles);

  @override
  int get hashCode => Object.hash(
        id,
        label,
        description,
        needsImage,
        Object.hashAll(extraFiles),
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
