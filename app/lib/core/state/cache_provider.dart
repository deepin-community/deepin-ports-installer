import 'package:deepin_ports_installer/core/error/app_error.dart';
import 'package:deepin_ports_installer/core/logging/app_logging.dart';
import 'package:deepin_ports_installer/core/models/cache.dart';
import 'package:deepin_ports_installer/core/repository/rust_installer_core.dart';
import 'package:deepin_ports_installer/core/state/catalog_providers.dart';
import 'package:result_dart/result_dart.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'cache_provider.g.dart';

@riverpod
class CacheInfoNotifier() extends _$CacheInfoNotifier {
  @override
  Future<CacheInfoDto> build() async {
    final core = ref.watch(installerCoreProvider);
    return (await core.getCacheInfo()).getOrThrow();
  }

  AsyncAppResult<CacheInfoDto> _updateInfo(
    AsyncAppResult<CacheInfoDto> Function(RustInstallerCore core) action,
  ) async {
    final link = ref.keepAlive();
    try {
      final core = ref.read(installerCoreProvider);
      final result = await guardAsyncResult(() => action(core))
          .onFailure(logAppError);
      if (!ref.mounted) return result;
      result.onSuccess((info) => state = AsyncData(info));
      return result;
    } finally {
      link.close();
    }
  }

  AsyncAppResult<CacheInfoDto> setCacheDir(String path) =>
      _updateInfo((core) => core.setCacheDir(path));

  AsyncAppResult<CacheInfoDto> resetCacheDir() =>
      _updateInfo((core) => core.resetCacheDir());

  AsyncAppResult<CacheClearResultDto> clearCache() async {
    final link = ref.keepAlive();
    try {
      final core = ref.read(installerCoreProvider);
      final result = await guardAsyncResult(() => core.clearCache())
          .onFailure(logAppError);
      if (!ref.mounted || !result.isSuccess()) return result;
      ref.invalidateSelf();
      try {
        await future;
      } catch (_) {
        // Refreshed state transitions to AsyncError and logs via AppProviderObserver.
      }
      return result;
    } finally {
      link.close();
    }
  }
}
