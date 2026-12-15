// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'flash_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(FlashNotifier)
final flashProvider = FlashNotifierProvider._();

final class FlashNotifierProvider
    extends $NotifierProvider<FlashNotifier, FlashStatus?> {
  FlashNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'flashProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$flashNotifierHash();

  @$internal
  @override
  FlashNotifier create() => FlashNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(FlashStatus? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<FlashStatus?>(value),
    );
  }
}

String _$flashNotifierHash() => r'bbcaf6fcd4a6557f805aca7535c3080bcdb238c1';

abstract class _$FlashNotifier extends $Notifier<FlashStatus?> {
  FlashStatus? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<FlashStatus?, FlashStatus?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<FlashStatus?, FlashStatus?>,
              FlashStatus?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
