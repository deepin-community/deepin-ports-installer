import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/rust/api/cache.dart';

export '../../rust/api/cache.dart' show CacheClearResultDto, CacheUsageDto;

String _formatBytes(BigInt bytes) => formatByteSize(
  bytes.toInt(),
  base: 1024,
  units: const ['B', 'KiB', 'MiB', 'GiB', 'TiB'],
);

extension CacheUsageDtoX on CacheUsageDto {
  String get formattedSize => _formatBytes(sizeBytes);
  bool get isEmpty => sizeBytes == BigInt.zero && fileCount == BigInt.zero;
}

extension CacheClearResultDtoX on CacheClearResultDto {
  String get formattedFreedSize => _formatBytes(freedBytes);
}
