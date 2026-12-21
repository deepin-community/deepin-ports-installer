import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/rust/api/targets.dart';

export '../../rust/api/targets.dart' show TargetDeviceDto, TargetKindDto;

extension TargetKindDtoX on TargetKindDto {
  bool get isUsb => this != TargetKindDto.block;
}

extension TargetDeviceDtoX on TargetDeviceDto {
  bool get isMounted => mountpoints.isNotEmpty;

  String get formattedMountpoints => mountpoints.join(', ');

  String get formattedSize {
    final size = sizeBytes;
    if (size == null || size <= BigInt.zero) return 'Unknown size';
    return formatByteSize(
      size.toInt(),
      base: 1000,
      units: const ['B', 'KB', 'MB', 'GB', 'TB'],
    );
  }

  String get subtitle {
    final size = sizeBytes;
    if (size != null && size > BigInt.zero) {
      return '$description · $formattedSize';
    }
    return description;
  }
}
