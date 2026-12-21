import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/core/models/target.dart';
import 'package:deepin_ports_installer/core/repository/rust_installer_core.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'catalog_providers.g.dart';

/// Active backend implementation provider. Defaults to [RustInstallerCore]
/// (backed by `crates/shared` via `flutter_rust_bridge`); tests can initialize
/// mock FFI dispatch via `RustLib.initMock`.
@Riverpod(keepAlive: true)
RustInstallerCore installerCore(Ref ref) => const RustInstallerCore();

@Riverpod(keepAlive: true)
List<DeviceGroupDto> deviceGroups(Ref ref) {
  return ref.watch(installerCoreProvider).listDeviceGroups();
}

@Riverpod(keepAlive: true)
List<String> imageFileExtensions(Ref ref) {
  return ref.watch(installerCoreProvider).imageFileExtensions();
}

@riverpod
Future<List<ImageDto>> deviceImages(
  Ref ref, {
  required DeviceArchDto arch,
  required String soc,
}) async {
  final core = ref.watch(installerCoreProvider);
  return (await core.listImages(arch: arch, soc: soc)).getOrThrow();
}

@riverpod
Future<List<TargetDeviceDto>> targets(Ref ref) async {
  final core = ref.watch(installerCoreProvider);
  return (await core.listTargets()).getOrThrow();
}
