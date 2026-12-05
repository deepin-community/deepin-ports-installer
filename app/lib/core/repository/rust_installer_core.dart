import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:result_dart/result_dart.dart';

import '../error/app_error.dart';
import '../models/device.dart';
import '../models/flash_state.dart';
import '../models/target.dart';
import '../../rust/api.dart' as rust_api;
import '../../rust/rust_bridge.dart';
import 'flash_preview_stream.dart';
import 'installer_core.dart';

/// [InstallerCore] backed by `crates/shared` via `flutter_rust_bridge`.
///
/// Steps 1 and 2 (`listDeviceGroups` and `listTargets`) query real Rust data;
/// flashing (`flash`) remains unimplemented for now.
class RustInstallerCore implements InstallerCore {
  const RustInstallerCore({
    this.includeAllTargets = false,
    this.flashTickInterval = const Duration(milliseconds: 220),
  });

  final bool includeAllTargets;
  final Duration flashTickInterval;

  @override
  AsyncAppResult<List<DeviceGroupDto>> listDeviceGroups() {
    return _runBridgeCall(
      rust_api.listDeviceGroups,
      mapError: (msg, err, st) => CatalogError(msg, cause: err, stackTrace: st),
    );
  }

  @override
  AsyncAppResult<List<ImageDto>> listImages({
    required DeviceArchDto arch,
    required String soc,
  }) {
    return _runBridgeCall(
      () => rust_api.listImages(arch: arch, soc: soc),
      mapError: (msg, err, st) => CatalogError(msg, cause: err, stackTrace: st),
    );
  }

  @override
  AsyncAppResult<List<TargetDeviceDto>> listTargets() {
    return _runBridgeCall(
      () => rust_api.listTargets(includeAll: includeAllTargets),
      mapError: (msg, err, st) =>
          TargetScanError(msg, cause: err, stackTrace: st),
    );
  }

  @override
  Stream<AppResult<FlashStatus>> flash({
    required ImageSource source,
    required TargetDeviceDto target,
  }) {
    return previewFlashStream(
      source: source,
      target: target,
      tickInterval: flashTickInterval,
    );
  }

  AsyncAppResult<T> _runBridgeCall<T extends Object>(
    Future<T> Function() call, {
    required AppError Function(String message, Object cause, StackTrace stack)
    mapError,
  }) {
    return ensureRustBridgeInitialized().flatMap(
      (_) => guardAsync(
        call,
        onError: (error, stackTrace) =>
            mapError(_formatRustError(error), error, stackTrace),
      ),
    );
  }

  static String _formatRustError(Object error) {
    return switch (error) {
      AnyhowException(:final message) => message,
      PanicException(:final message) => message,
      _ => '$error',
    };
  }
}
