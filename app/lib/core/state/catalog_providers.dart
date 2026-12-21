import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../models/device.dart';
import '../models/target.dart';
import '../repository/rust_installer_core.dart';

part 'catalog_providers.g.dart';

/// Active backend implementation provider. Defaults to [RustInstallerCore]
/// (backed by `crates/shared` via `flutter_rust_bridge`); tests can initialize
/// mock FFI dispatch via `RustLib.initMock`.
@Riverpod(keepAlive: true)
RustInstallerCore installerCore(Ref ref) => const RustInstallerCore();

@riverpod
Future<List<DeviceGroupDto>> deviceGroups(Ref ref) async {
  final core = ref.watch(installerCoreProvider);
  final groups = (await core.listDeviceGroups()).getOrThrow();
  if (ref.mounted) {
    ref.keepAlive();
  }
  return groups;
}

@riverpod
Future<List<String>> imageFileExtensions(Ref ref) async {
  final core = ref.watch(installerCoreProvider);
  final extensions = (await core.imageFileExtensions()).getOrThrow();
  if (ref.mounted) {
    ref.keepAlive();
  }
  return extensions;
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
