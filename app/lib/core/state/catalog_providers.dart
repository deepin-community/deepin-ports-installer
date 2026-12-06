import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:result_dart/result_dart.dart';

import '../error/app_error.dart';
import '../logging/app_logging.dart';
import '../models/device.dart';
import '../models/target.dart';
import '../repository/installer_core.dart';
import '../repository/rust_installer_core.dart';

/// Active backend implementation provider. Defaults to [RustInstallerCore]
/// (backed by `crates/shared` via `flutter_rust_bridge`); tests can initialize
/// mock FFI dispatch via `RustLib.initMock`.
final installerCoreProvider = Provider<InstallerCore>(
  (ref) => const RustInstallerCore(),
);

Duration? _noRetry(int retryCount, Object error) => null;

const _kMinLoadingDuration = Duration(milliseconds: 280);

AsyncAppResult<T> _minLoading<T extends Object>(
  AsyncAppResult<T> future,
) async {
  final delay = Future<void>.delayed(_kMinLoadingDuration);
  final result = await guardAsyncResult(() => future).onFailure(logAppError);
  await delay;
  return result;
}

typedef DeviceImageKey = ({DeviceArchDto arch, String soc});

final deviceGroupsProvider = FutureProvider<AppResult<List<DeviceGroupDto>>>(
  (ref) => _minLoading(ref.watch(installerCoreProvider).listDeviceGroups()),
  retry: _noRetry,
);

final deviceImagesProvider =
    FutureProvider.family<AppResult<List<ImageDto>>, DeviceImageKey>(
      (ref, key) => _minLoading(
        ref
            .watch(installerCoreProvider)
            .listImages(arch: key.arch, soc: key.soc),
      ),
      retry: _noRetry,
    );

final targetsProvider =
    FutureProvider.autoDispose<AppResult<List<TargetDeviceDto>>>(
      (ref) => _minLoading(ref.watch(installerCoreProvider).listTargets()),
      retry: _noRetry,
    );
