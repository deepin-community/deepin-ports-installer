/// Discovery source / flashing transport kind of a [TargetDevice].
enum TargetKind {
  block,
  fastboot,
  rockusb;

  bool get isUsb => this != TargetKind.block;
}

/// Target storage or USB flashing destination.
///
/// Mirrors block/USB targets exposed by `crates/shared/src/targets.rs`.
class TargetDevice {
  const TargetDevice({
    required this.id,
    required this.name,
    required this.description,
    required this.sizeBytes,
    required this.busType,
    this.kind = TargetKind.block,
    this.isRemovable = true,
    this.isSystem = false,
    this.isReadOnly = false,
    this.mountpoints = const [],
  });

  final String id;
  final String name;
  final String description;
  final int? sizeBytes;
  final String busType;
  final TargetKind kind;
  final bool isRemovable;
  final bool isSystem;
  final bool isReadOnly;
  final List<String> mountpoints;

  String get formattedSize {
    final size = sizeBytes;
    if (size == null || size <= 0) return 'Unknown size';
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var value = size.toDouble();
    var unitIndex = 0;
    while (value >= 1000 && unitIndex < units.length - 1) {
      value /= 1000;
      unitIndex++;
    }
    final decimals = unitIndex == 0 ? 0 : 1;
    return '${value.toStringAsFixed(decimals)} ${units[unitIndex]}';
  }

  String get subtitle {
    final size = sizeBytes;
    if (size != null && size > 0) {
      return '$description · $formattedSize';
    }
    return description;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TargetDevice && runtimeType == other.runtimeType && id == other.id;

  @override
  int get hashCode => id.hashCode;
}
