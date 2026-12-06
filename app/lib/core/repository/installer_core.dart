import '../error/app_error.dart';
import '../models/device.dart';
import '../models/flash_state.dart';
import '../models/target.dart';

/// Boundary between the Flutter UI and the installer backend.
///
/// Backed by `RustInstallerCore` in production and `RustLib.initMock` in
/// tests; fallible operations return [AsyncAppResult] or
/// `Stream<AppResult<...>>` instead of throwing.
abstract interface class InstallerCore {
  AsyncAppResult<List<DeviceGroupDto>> listDeviceGroups();

  AsyncAppResult<List<ImageDto>> listImages({
    required DeviceArchDto arch,
    required String soc,
  });

  AsyncAppResult<List<TargetDeviceDto>> listTargets();

  Stream<AppResult<FlashStatus>> flash({
    required ImageSource source,
    required TargetDeviceDto target,
  });

  bool cancelFlash();
}
