// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'cache_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(CacheInfoNotifier)
final cacheInfoProvider = CacheInfoNotifierProvider._();

final class CacheInfoNotifierProvider
    extends $AsyncNotifierProvider<CacheInfoNotifier, CacheInfoDto> {
  CacheInfoNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'cacheInfoProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$cacheInfoNotifierHash();

  @$internal
  @override
  CacheInfoNotifier create() => CacheInfoNotifier();
}

String _$cacheInfoNotifierHash() => r'd45d216f0870979e6d36f0b9033e5a160f146616';

abstract class _$CacheInfoNotifier extends $AsyncNotifier<CacheInfoDto> {
  FutureOr<CacheInfoDto> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AsyncValue<CacheInfoDto>, CacheInfoDto>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<CacheInfoDto>, CacheInfoDto>,
              AsyncValue<CacheInfoDto>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
