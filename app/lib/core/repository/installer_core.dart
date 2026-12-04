import '../models/device.dart';
import '../models/flash_state.dart';
import '../models/target.dart';

/// Boundary between the Flutter UI and the installer backend.
///
/// Currently backed by [MockInstallerCore] for UI preview; future Rust core
/// integration (via `crates/bridge` FFI / `flutter_rust_bridge` or sidecar RPC)
/// only needs to provide a concrete implementation of this interface.
abstract interface class InstallerCore {
  Future<List<DeviceGroup>> listDeviceGroups();

  Future<List<OnlineImage>> listImages({
    required DeviceArch arch,
    required String soc,
  });

  Future<List<TargetDevice>> listTargets();

  Stream<FlashStatus> flash({
    required ImageSource source,
    required TargetDevice target,
  });
}
