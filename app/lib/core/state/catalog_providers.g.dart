// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'catalog_providers.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Active backend implementation provider. Defaults to [RustInstallerCore]
/// (backed by `crates/shared` via `flutter_rust_bridge`); tests can initialize
/// mock FFI dispatch via `RustLib.initMock`.

@ProviderFor(installerCore)
final installerCoreProvider = InstallerCoreProvider._();

/// Active backend implementation provider. Defaults to [RustInstallerCore]
/// (backed by `crates/shared` via `flutter_rust_bridge`); tests can initialize
/// mock FFI dispatch via `RustLib.initMock`.

final class InstallerCoreProvider
    extends
        $FunctionalProvider<
          RustInstallerCore,
          RustInstallerCore,
          RustInstallerCore
        >
    with $Provider<RustInstallerCore> {
  /// Active backend implementation provider. Defaults to [RustInstallerCore]
  /// (backed by `crates/shared` via `flutter_rust_bridge`); tests can initialize
  /// mock FFI dispatch via `RustLib.initMock`.
  InstallerCoreProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'installerCoreProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$installerCoreHash();

  @$internal
  @override
  $ProviderElement<RustInstallerCore> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  RustInstallerCore create(Ref ref) {
    return installerCore(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(RustInstallerCore value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<RustInstallerCore>(value),
    );
  }
}

String _$installerCoreHash() => r'29d3bc23ef2ac91fe2bd6223338011b2b343d24c';

@ProviderFor(deviceGroups)
final deviceGroupsProvider = DeviceGroupsProvider._();

final class DeviceGroupsProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<DeviceGroupDto>>,
          List<DeviceGroupDto>,
          FutureOr<List<DeviceGroupDto>>
        >
    with
        $FutureModifier<List<DeviceGroupDto>>,
        $FutureProvider<List<DeviceGroupDto>> {
  DeviceGroupsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'deviceGroupsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$deviceGroupsHash();

  @$internal
  @override
  $FutureProviderElement<List<DeviceGroupDto>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<DeviceGroupDto>> create(Ref ref) {
    return deviceGroups(ref);
  }
}

String _$deviceGroupsHash() => r'71ecee866b60dda986705a170a883f5057250928';

@ProviderFor(deviceImages)
final deviceImagesProvider = DeviceImagesFamily._();

final class DeviceImagesProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<ImageDto>>,
          List<ImageDto>,
          FutureOr<List<ImageDto>>
        >
    with $FutureModifier<List<ImageDto>>, $FutureProvider<List<ImageDto>> {
  DeviceImagesProvider._({
    required DeviceImagesFamily super.from,
    required ({DeviceArchDto arch, String soc}) super.argument,
  }) : super(
         retry: null,
         name: r'deviceImagesProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$deviceImagesHash();

  @override
  String toString() {
    return r'deviceImagesProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $FutureProviderElement<List<ImageDto>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<ImageDto>> create(Ref ref) {
    final argument = this.argument as ({DeviceArchDto arch, String soc});
    return deviceImages(ref, arch: argument.arch, soc: argument.soc);
  }

  @override
  bool operator ==(Object other) {
    return other is DeviceImagesProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$deviceImagesHash() => r'ce732d2ca5cea48e03e33ae1e2787f0b363834f6';

final class DeviceImagesFamily extends $Family
    with
        $FunctionalFamilyOverride<
          FutureOr<List<ImageDto>>,
          ({DeviceArchDto arch, String soc})
        > {
  DeviceImagesFamily._()
    : super(
        retry: null,
        name: r'deviceImagesProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  DeviceImagesProvider call({
    required DeviceArchDto arch,
    required String soc,
  }) => DeviceImagesProvider._(argument: (arch: arch, soc: soc), from: this);

  @override
  String toString() => r'deviceImagesProvider';
}

@ProviderFor(targets)
final targetsProvider = TargetsProvider._();

final class TargetsProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<TargetDeviceDto>>,
          List<TargetDeviceDto>,
          FutureOr<List<TargetDeviceDto>>
        >
    with
        $FutureModifier<List<TargetDeviceDto>>,
        $FutureProvider<List<TargetDeviceDto>> {
  TargetsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'targetsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$targetsHash();

  @$internal
  @override
  $FutureProviderElement<List<TargetDeviceDto>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<TargetDeviceDto>> create(Ref ref) {
    return targets(ref);
  }
}

String _$targetsHash() => r'b321dfb9746597794885e88c0d2f72daa323afec';
