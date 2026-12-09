import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:result_dart/result_dart.dart';

import '../error/app_error.dart';
import '../logging/app_logging.dart';
import '../models/cache.dart';
import '../repository/rust_installer_core.dart';
import 'catalog_providers.dart';

class CacheInfoNotifier extends AsyncNotifier<AppResult<CacheInfoDto>> {
  @override
  Future<AppResult<CacheInfoDto>> build() => _run(
    (core) => core.getCacheInfo(),
    watchCore: true,
  );

  AsyncAppResult<T> _run<T extends Object>(
    AsyncAppResult<T> Function(RustInstallerCore core) action, {
    bool watchCore = false,
  }) {
    final core = watchCore
        ? ref.watch(installerCoreProvider)
        : ref.read(installerCoreProvider);
    return guardAsyncResult(() => action(core)).onFailure(logAppError);
  }

  AsyncAppResult<CacheInfoDto> _updateInfo(
    AsyncAppResult<CacheInfoDto> Function(RustInstallerCore core) action,
  ) async {
    final result = await _run(action);
    result.onSuccess((info) => state = AsyncData(Success(info)));
    return result;
  }

  Future<void> refresh() async {
    state = AsyncData(await _run((core) => core.getCacheInfo()));
  }

  AsyncAppResult<CacheInfoDto> setCacheDir(String path) =>
      _updateInfo((core) => core.setCacheDir(path));

  AsyncAppResult<CacheInfoDto> resetCacheDir() =>
      _updateInfo((core) => core.resetCacheDir());

  AsyncAppResult<CacheClearResultDto> clearCache() async {
    final result = await _run((core) => core.clearCache());
    if (result.isSuccess()) {
      await refresh();
    }
    return result;
  }
}

final cacheInfoProvider =
    AsyncNotifierProvider.autoDispose<CacheInfoNotifier, AppResult<CacheInfoDto>>(
      CacheInfoNotifier.new,
    );
