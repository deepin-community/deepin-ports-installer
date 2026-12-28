import 'package:deepin_ports_installer/core/error/app_error.dart';
import 'package:deepin_ports_installer/core/models/cache.dart';
import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/core/models/flash_state.dart';
import 'package:deepin_ports_installer/core/models/target.dart';
import 'package:deepin_ports_installer/rust/api.dart' as rust_api;
import 'package:deepin_ports_installer/rust/api/cache.dart' as rust_cache;
import 'package:deepin_ports_installer/rust/api/catalog.dart' as rust_catalog;
import 'package:deepin_ports_installer/rust/api/config.dart' as rust_config;
import 'package:deepin_ports_installer/rust/api/flash.dart' as rust_flash;
import 'package:deepin_ports_installer/rust/api/targets.dart' as rust_targets;
import 'package:deepin_ports_installer/rust/api/validation.dart'
    as rust_validation;
import 'package:deepin_ports_installer/rust/frb_generated.dart';
import 'package:deepin_ports_installer/rust/rust_bridge.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:result_dart/result_dart.dart';

/// Backend repository backed by `crates/shared` via `flutter_rust_bridge`.
class const RustInstallerCore() {
  String appVersion() {
    if (!RustLib.instance.initialized) {
      return '';
    }
    return rust_api.appVersion();
  }

  AsyncAppResult<ManifestStatusDto> ensureManifest() {
    return _runBridgeCall(
      rust_catalog.ensureManifest,
      mapError: (msg, err, st) => CatalogError(msg, cause: err, stackTrace: st),
    );
  }

  AsyncAppResult<ManifestStatusDto> refreshManifest() {
    return _runBridgeCall(
      rust_catalog.refreshManifest,
      mapError: (msg, err, st) => CatalogError(msg, cause: err, stackTrace: st),
    );
  }

  List<DeviceGroupDto> listDeviceGroups() => rust_catalog.listDeviceGroups();

  AsyncAppResult<FileCheckDto> checkPackageFile(
    String path, {
    required FlashViaDto via,
  }) {
    return _runBridgeCall(
      () => rust_validation.checkPackageFile(path: path, via: via),
      mapError: (msg, err, st) =>
          FileValidationError(msg, cause: err, stackTrace: st),
    );
  }

  AsyncAppResult<FileCheckDto> checkRoleFile(
    String path, {
    required ArtifactRoleDto role,
  }) {
    return _runBridgeCall(
      () => rust_validation.checkRoleFile(path: path, role: role),
      mapError: (msg, err, st) =>
          FileValidationError(msg, cause: err, stackTrace: st),
    );
  }

  AsyncAppResult<List<ImageDto>> listImages({
    required DeviceArchDto arch,
    required String soc,
  }) {
    return _runBridgeCall(
      () => rust_catalog.listImages(arch: arch, soc: soc),
      mapError: (msg, err, st) => CatalogError(msg, cause: err, stackTrace: st),
    );
  }

  AsyncAppResult<List<TargetDeviceDto>> listTargets() {
    return _runBridgeCall(
      rust_targets.listTargets,
      mapError: (msg, err, st) =>
          TargetScanError(msg, cause: err, stackTrace: st),
    );
  }

  AppResult<rust_config.ConfigDto> getConfig() {
    if (!RustLib.instance.initialized) {
      return const Success(
        rust_config.ConfigDto(
          theme: rust_config.ThemeModeDto.system,
          cacheDir: '',
          defaultCacheDir: '',
          configPath: '',
          isCustomCacheDir: false,
        ),
      );
    }
    return guardSync(
      rust_config.getConfig,
      onError: (error, stackTrace) => ConfigError(
        _formatRustError(error),
        cause: error,
        stackTrace: stackTrace,
      ),
    );
  }

  AsyncAppResult<rust_config.ConfigDto> setThemeMode(
    rust_config.ThemeModeDto mode,
  ) {
    return _runBridgeCall(
      () => rust_config.setThemeMode(mode: mode),
      mapError: (msg, err, st) => ConfigError(msg, cause: err, stackTrace: st),
    );
  }

  AsyncAppResult<rust_config.ConfigDto> setCacheDir(String path) {
    return _runBridgeCall(
      () => rust_config.setCacheDir(path: path),
      mapError: (msg, err, st) => ConfigError(msg, cause: err, stackTrace: st),
    );
  }

  AsyncAppResult<rust_config.ConfigDto> resetCacheDir() {
    return _runBridgeCall(
      rust_config.resetCacheDir,
      mapError: (msg, err, st) => ConfigError(msg, cause: err, stackTrace: st),
    );
  }

  AsyncAppResult<CacheUsageDto> getCacheUsage() {
    return _runBridgeCall(
      rust_cache.getCacheUsage,
      mapError: (msg, err, st) => CacheError(msg, cause: err, stackTrace: st),
    );
  }

  AsyncAppResult<CacheClearResultDto> clearCache() {
    return _runBridgeCall(
      rust_cache.clearCache,
      mapError: (msg, err, st) => CacheError(msg, cause: err, stackTrace: st),
    );
  }

  Stream<AppResult<FlashStatus>> flash({
    required SelectedDevice device,
    required TargetDeviceDto target,
  }) async* {
    final initResult = await ensureRustBridgeInitialized();
    final initError = initResult.exceptionOrNull();
    if (initError != null) {
      yield Failure(initError);
      return;
    }

    final requestResult = guardSync(
      () => _buildFlashRequest(device: device, target: target),
      onError: (error, stackTrace) => FlashError(
        _formatRustError(error),
        cause: error,
        stackTrace: stackTrace,
      ),
    );
    final requestError = requestResult.exceptionOrNull();
    if (requestError != null) {
      yield Failure(requestError);
      return;
    }

    final request = requestResult.getOrThrow();
    yield* rust_flash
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

  bool cancelFlash() {
    if (!RustLib.instance.initialized) {
      return false;
    }
    return rust_flash.cancelFlash();
  }

  rust_flash.FlashRequestDto _buildFlashRequest({
    required SelectedDevice device,
    required TargetDeviceDto target,
  }) {
    final method = device.selectedFlashMethod;
    if (method == null) {
      throw const FlashError(
        'No flash method is available for the selected device.',
      );
    }

    final hasCustomImageFiles =
        method.needsImage && device.customImageFiles.isNotEmpty;
    final files = <rust_flash.FlashFileDto>[
      if (hasCustomImageFiles)
        for (final entry in device.customImageFiles.entries)
          rust_flash.FlashFileDto(role: entry.key, path: entry.value),
      for (final entry in device.extraFiles.entries)
        rust_flash.FlashFileDto(role: entry.key, path: entry.value),
    ];

    final localPath = device.localImagePath;
    final isLocalPackage =
        method.needsImage &&
        !hasCustomImageFiles &&
        localPath != null &&
        localPath.isNotEmpty;
    final isOnline = method.needsImage && !hasCustomImageFiles && !isLocalPackage;

    return rust_flash.FlashRequestDto(
      source: isOnline ? device.model : (isLocalPackage ? localPath : null),
      target: target.id,
      arch: isOnline ? device.group.arch : null,
      variant: isOnline ? device.onlineImage?.variant : null,
      date: isOnline ? device.onlineImage?.date : null,
      via: method.via,
      files: files,
      sectorSize: method.supportsSectorSize
          ? BigInt.from(device.sectorSize)
          : null,
      skipVerify: isOnline && !device.verifyFiles,
    );
  }

  static FlashStatus _mapFlashEvent(rust_flash.FlashEventDto event) {
    final phase = switch (event.phase) {
      rust_flash.FlashPhaseDto.preparing => FlashPhase.preparing,
      rust_flash.FlashPhaseDto.downloading => FlashPhase.downloading,
      rust_flash.FlashPhaseDto.extracting => FlashPhase.extracting,
      rust_flash.FlashPhaseDto.verifying => FlashPhase.verifying,
      rust_flash.FlashPhaseDto.writing => FlashPhase.writing,
      rust_flash.FlashPhaseDto.syncing => FlashPhase.syncing,
      rust_flash.FlashPhaseDto.completed => FlashPhase.completed,
      rust_flash.FlashPhaseDto.cancelled => FlashPhase.cancelled,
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
