/// Supported CPU architectures matching `crates/shared/src/catalog/arch.rs`.
enum DeviceArch {
  riscv('RISC-V', 'riscv'),
  arm64('ARM64', 'arm64');

  const DeviceArch(this.label, this.slug);

  final String label;
  final String slug;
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
    this.flashVia = const [],
  });

  final DeviceArch arch;
  final String platform;
  final String soc;
  final List<String> devices;
  final List<String> links;
  final List<String> flashVia;
}

/// A concrete device model chosen from a [DeviceGroup].
class SelectedDevice {
  const SelectedDevice({
    required this.group,
    required this.model,
  });

  final DeviceGroup group;
  final String model;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SelectedDevice &&
          runtimeType == other.runtimeType &&
          group.soc == other.group.soc &&
          group.arch == other.group.arch &&
          model == other.model;

  @override
  int get hashCode => Object.hash(group.arch, group.soc, model);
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
    final normalized = path.replaceAll('\\', '/');
    final idx = normalized.lastIndexOf('/');
    return idx >= 0 && idx + 1 < normalized.length
        ? normalized.substring(idx + 1)
        : path;
  }
}
