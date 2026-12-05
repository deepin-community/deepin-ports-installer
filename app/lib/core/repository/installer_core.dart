import '../error/app_error.dart';
import '../models/device.dart';
import '../models/flash_state.dart';
import '../models/target.dart';

/// Boundary between the Flutter UI and the installer backend.
///
/// Backed by [RustInstallerCore] in production and [MockInstallerCore] for
/// preview/tests; fallible operations return [AsyncAppResult] or
/// `Stream<AppResult<...>>` instead of throwing.
abstract interface class InstallerCore {
  AsyncAppResult<List<DeviceGroup>> listDeviceGroups();

  AsyncAppResult<List<OnlineImage>> listImages({
    required DeviceArch arch,
    required String soc,
  });

  AsyncAppResult<List<TargetDevice>> listTargets();

  Stream<AppResult<FlashStatus>> flash({
    required ImageSource source,
    required TargetDevice target,
  });
}
