// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'file_picker_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(filePicker)
final filePickerProvider = FilePickerProvider._();

final class FilePickerProvider
    extends $FunctionalProvider<FilePickerFn, FilePickerFn, FilePickerFn>
    with $Provider<FilePickerFn> {
  FilePickerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'filePickerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$filePickerHash();

  @$internal
  @override
  $ProviderElement<FilePickerFn> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  FilePickerFn create(Ref ref) {
    return filePicker(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(FilePickerFn value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<FilePickerFn>(value),
    );
  }
}

String _$filePickerHash() => r'8420843736921279ab7a273caf24e5d59436e6f1';

@ProviderFor(directoryPicker)
final directoryPickerProvider = DirectoryPickerProvider._();

final class DirectoryPickerProvider
    extends
        $FunctionalProvider<
          DirectoryPickerFn,
          DirectoryPickerFn,
          DirectoryPickerFn
        >
    with $Provider<DirectoryPickerFn> {
  DirectoryPickerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'directoryPickerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$directoryPickerHash();

  @$internal
  @override
  $ProviderElement<DirectoryPickerFn> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  DirectoryPickerFn create(Ref ref) {
    return directoryPicker(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(DirectoryPickerFn value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<DirectoryPickerFn>(value),
    );
  }
}

String _$directoryPickerHash() => r'7adcc252167698323ddbbbd49ddd568321b1ef4f';
