import 'package:deepin_ports_installer/core/error/app_error.dart';
import 'package:deepin_ports_installer/core/logging/app_logging.dart';
import 'package:deepin_ports_installer/core/models/cache.dart';
import 'package:deepin_ports_installer/core/state/catalog_providers.dart';
import 'package:result_dart/result_dart.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'cache_provider.g.dart';

/// Tracks disk usage and cleanup operations under `<cache_dir>/images`.
@riverpod
class CacheUsageNotifier() extends _$CacheUsageNotifier {
  @override
  Future<CacheUsageDto> build() async {
    final core = ref.watch(installerCoreProvider);
    return (await core.getCacheUsage()).getOrThrow();
  }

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
