import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:result_dart/result_dart.dart';

import '../error/app_error.dart';
import '../models/device.dart';
import '../models/flash_state.dart';
import '../models/target.dart';
import '../../rust/api.dart' as rust_api;
import '../../rust/frb_generated.dart';
import '../../rust/rust_bridge.dart';
import 'installer_core.dart';

/// [InstallerCore] backed by `crates/shared` via `flutter_rust_bridge`.
class RustInstallerCore implements InstallerCore {
  const RustInstallerCore({this.includeAllTargets = false});

  final bool includeAllTargets;

  static const _slugToExtraRole = <String, rust_api.ExtraRoleDto>{
    'loader': rust_api.ExtraRoleDto.loader,
    'bootinfo': rust_api.ExtraRoleDto.bootinfo,
    'fsbl': rust_api.ExtraRoleDto.fsbl,
    'env': rust_api.ExtraRoleDto.env,
    'opensbi': rust_api.ExtraRoleDto.opensbi,
    'boot0': rust_api.ExtraRoleDto.boot0,
    'idbloader': rust_api.ExtraRoleDto.idbloader,
    'uboot': rust_api.ExtraRoleDto.uboot,
  };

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
  }) async* {
    final initResult = await ensureRustBridgeInitialized();
    final initError = initResult.exceptionOrNull();
    if (initError != null) {
      yield Failure(initError);
      return;
    }

    final requestResult = guardSync(
      () => _buildFlashRequest(source: source, target: target),
      onError: (error, stackTrace) =>
          FlashError(_formatRustError(error), cause: error, stackTrace: stackTrace),
    );
    final requestError = requestResult.exceptionOrNull();
    if (requestError != null) {
      yield Failure(requestError);
      return;
    }

    final request = requestResult.getOrThrow();
    yield* rust_api
        .flash(request: request)
        .map(_mapFlashEvent)
        .toResultStream(
          onError: (error, stackTrace) => FlashError(
            _formatRustError(error),
            cause: error,
            stackTrace: stackTrace,
          ),
        );
  }

  @override
  bool cancelFlash() {
    if (!RustLib.instance.initialized) {
      return false;
    }
    return rust_api.cancelFlash();
  }

  rust_api.FlashRequestDto _buildFlashRequest({
    required ImageSource source,
    required TargetDeviceDto target,
  }) {
    switch (source) {
      case LocalFileSource(:final path):
        return rust_api.FlashRequestDto(
          source: path,
          target: target.id,
          extras: const [],
          skipVerify: false,
        );
      case CatalogDeviceSource(:final device):
        final method = device.selectedFlashMethod;
        if (method == null) {
          throw const FlashError(
            'No flash method is available for the selected device.',
          );
        }

        final extras = <rust_api.FlashExtraDto>[];
        for (final entry in device.extraFiles.entries) {
          final role = _slugToExtraRole[entry.key];
          if (role == null) {
            throw FlashError('Unknown extra file role: ${entry.key}');
          }
          extras.add(rust_api.FlashExtraDto(role: role, path: entry.value));
        }

        final localPath = device.localImagePath;
        final isLocal =
            method.needsImage && localPath != null && localPath.isNotEmpty;

        return rust_api.FlashRequestDto(
          source: isLocal ? localPath : device.model,
          target: target.id,
          arch: isLocal ? null : device.group.arch,
          variant: isLocal ? null : device.onlineImage?.variant,
          date: isLocal ? null : device.onlineImage?.date,
          via: method.via,
          extras: extras,
          sectorSize: method.supportsSectorSize
              ? BigInt.from(device.sectorSize)
              : null,
          skipVerify: !isLocal && !device.verifyFiles,
        );
    }
  }

  static FlashStatus _mapFlashEvent(rust_api.FlashEventDto event) {
    final phase = switch (event.phase) {
      rust_api.FlashPhaseDto.preparing => FlashPhase.preparing,
      rust_api.FlashPhaseDto.downloading => FlashPhase.downloading,
      rust_api.FlashPhaseDto.extracting => FlashPhase.extracting,
      rust_api.FlashPhaseDto.verifying => FlashPhase.verifying,
      rust_api.FlashPhaseDto.writing => FlashPhase.writing,
      rust_api.FlashPhaseDto.syncing => FlashPhase.syncing,
      rust_api.FlashPhaseDto.completed => FlashPhase.completed,
      rust_api.FlashPhaseDto.cancelled => FlashPhase.cancelled,
    };

    final totalBytes = event.totalBytes;
    final double? progress;
    if (phase == FlashPhase.completed) {
      progress = 1.0;
    } else if (phase == FlashPhase.preparing ||
        phase == FlashPhase.syncing ||
        totalBytes == null ||
        totalBytes <= BigInt.zero) {
      progress = null;
    } else {
      progress = (event.doneBytes.toDouble() / totalBytes.toDouble()).clamp(
        0.0,
        1.0,
      );
    }

    return FlashStatus(
      phase: phase,
      progress: progress,
      stepIndex: event.stepIndex,
      totalSteps: event.totalSteps,
      message: '',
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
