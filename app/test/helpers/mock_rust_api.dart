import 'package:deepin_ports_installer/rust/api.dart';
import 'package:deepin_ports_installer/rust/api/cache.dart';
import 'package:deepin_ports_installer/rust/api/catalog.dart';
import 'package:deepin_ports_installer/rust/api/flash.dart';
import 'package:deepin_ports_installer/rust/api/targets.dart';
import 'package:deepin_ports_installer/rust/api/validation.dart';
import 'package:deepin_ports_installer/rust/frb_generated.dart';
import 'package:flutter_test/flutter_test.dart';

String _formatMockDate(String date) {
  final digits = date.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.length == 14) {
    return '${digits.substring(0, 4)}-${digits.substring(4, 6)}-'
        '${digits.substring(6, 8)} ${digits.substring(8, 10)}:'
        '${digits.substring(10, 12)}:${digits.substring(12, 14)}';
  }
  return date;
}

const Map<String, ImageLabelDto> mockImageTypeLabels = {
  '23-beige-preview': ImageLabelDto(title: '23 预览版', color: 'success'),
  '25-beige-preview': ImageLabelDto(
    title: '25 预览版 (仅供测试，更不稳定)',
    color: 'warning',
  ),
  '25-crimson-preview': ImageLabelDto(title: '25 预览版', color: 'success'),
  '25-crimson-immutable': ImageLabelDto(title: '25 预览版 (磐石)', color: 'success'),
};

ImageDto mockImage({
  required String variant,
  required int sizeBytes,
  required String date,
  String? fileName,
  ImageLabelDto? typeLabel,
  bool isLatest = false,
}) {
  return ImageDto(
    variant: variant,
    fileName: fileName ?? 'deepin-$variant-$date.tar.xz',
    sizeBytes: BigInt.from(sizeBytes),
    date: date,
    formattedDate: _formatMockDate(date),
    typeLabel: typeLabel ?? mockImageTypeLabels[variant],
    isLatest: isLatest,
  );
}

TargetDeviceDto mockTarget({
  required String id,
  required String name,
  required String description,
  required int? sizeBytes,
  required String busType,
  TargetKindDto kind = TargetKindDto.block,
  List<String> mountpoints = const [],
}) {
  return TargetDeviceDto(
    id: id,
    name: name,
    description: description,
    sizeBytes: sizeBytes == null ? null : BigInt.from(sizeBytes),
    busType: busType,
    kind: kind,
    mountpoints: mountpoints,
  );
}

/// Initializes [RustLib] in mock mode with a [MockRustLibApi] and registers a
/// tearDown hook to dispose it after the test finishes.
MockRustLibApi initMockRustApi({
  Future<ManifestStatusDto> Function()? onEnsureManifest,
  Future<ManifestStatusDto> Function()? onRefreshManifest,
  List<DeviceGroupDto> Function()? onListDeviceGroups,
  List<String> Function()? onImageFileExtensions,
  Future<FileCheckDto> Function(String path, ExtraRoleDto? role)? onCheckFile,
  Future<List<ImageDto>> Function(DeviceArchDto arch, String soc)? onListImages,
  Future<List<TargetDeviceDto>> Function()? onListTargets,
  Stream<FlashEventDto> Function(FlashRequestDto request)? onFlash,
  bool Function()? onCancelFlash,
  Future<CacheInfoDto> Function()? onGetCacheInfo,
  Future<CacheInfoDto> Function(String path)? onSetCacheDir,
  Future<CacheInfoDto> Function()? onResetCacheDir,
  Future<CacheClearResultDto> Function()? onClearCache,
}) {
  if (RustLib.instance.initialized) {
    RustLib.dispose();
  }
  final api = MockRustLibApi(
    onEnsureManifest: onEnsureManifest,
    onRefreshManifest: onRefreshManifest,
    onListDeviceGroups: onListDeviceGroups,
    onCheckFile: onCheckFile,
    onListImages: onListImages,
    onListTargets: onListTargets,
    onFlash: onFlash,
    onCancelFlash: onCancelFlash,
    onGetCacheInfo: onGetCacheInfo,
    onSetCacheDir: onSetCacheDir,
    onResetCacheDir: onResetCacheDir,
    onClearCache: onClearCache,
  );
  RustLib.initMock(api: api);
  addTearDown(() {
    if (RustLib.instance.initialized) {
      RustLib.dispose();
    }
  });
  return api;
}

/// Mock implementation of [RustLibApi] backed by `RustLib.initMock` so tests
/// exercise the real `RustInstallerCore` without loading `libbridge.so`.
class MockRustLibApi implements RustLibApi {
  MockRustLibApi({
    this.onEnsureManifest,
    this.onRefreshManifest,
    this.onListDeviceGroups,
    this.onImageFileExtensions,
    this.onCheckFile,
    this.onListImages,
    this.onListTargets,
    this.onFlash,
    this.onCancelFlash,
    this.onGetCacheInfo,
    this.onSetCacheDir,
    this.onResetCacheDir,
    this.onClearCache,
  });

  final Future<ManifestStatusDto> Function()? onEnsureManifest;
  final Future<ManifestStatusDto> Function()? onRefreshManifest;
  final List<DeviceGroupDto> Function()? onListDeviceGroups;
  final List<String> Function()? onImageFileExtensions;
  final Future<FileCheckDto> Function(String path, ExtraRoleDto? role)?
  onCheckFile;
  final Future<List<ImageDto>> Function(DeviceArchDto arch, String soc)?
  onListImages;
  final Future<List<TargetDeviceDto>> Function()? onListTargets;
  final Stream<FlashEventDto> Function(FlashRequestDto request)? onFlash;
  final bool Function()? onCancelFlash;
  final Future<CacheInfoDto> Function()? onGetCacheInfo;
  final Future<CacheInfoDto> Function(String path)? onSetCacheDir;
  final Future<CacheInfoDto> Function()? onResetCacheDir;
  final Future<CacheClearResultDto> Function()? onClearCache;

  final List<FlashRequestDto> flashRequests = [];
  final List<String> setCacheDirPaths = [];
  int ensureManifestCalls = 0;
  int refreshManifestCalls = 0;
  int listTargetsCalls = 0;
  int cancelFlashCalls = 0;
  int getCacheInfoCalls = 0;
  int resetCacheDirCalls = 0;
  int clearCacheCalls = 0;

  static final CacheInfoDto defaultCacheInfo = CacheInfoDto(
    cacheDir: '/home/tester/.cache/deepin-ports-installer',
    defaultCacheDir: '/home/tester/.cache/deepin-ports-installer',
    configPath: '/home/tester/.config/deepin-ports-installer/config.toml',
    isCustom: false,
    sizeBytes: BigInt.zero,
    fileCount: BigInt.zero,
  );

  static const _ddWhole = FlashMethodDto(
    via: FlashViaDto.ddWhole,
    id: 'dd-whole',
    targetKind: TargetKindDto.block,
    needsImage: true,
    extras: [],
    supportsSectorSize: false,
  );
  static const _ddBootRoot = FlashMethodDto(
    via: FlashViaDto.ddBootRoot,
    id: 'dd-boot-root',
    targetKind: TargetKindDto.block,
    needsImage: true,
    extras: [],
    supportsSectorSize: true,
  );
  static const _ddRoot = FlashMethodDto(
    via: FlashViaDto.ddRoot,
    id: 'dd-root',
    targetKind: TargetKindDto.block,
    needsImage: true,
    extras: [],
    supportsSectorSize: true,
  );
  static const _ddTh1520 = FlashMethodDto(
    via: FlashViaDto.ddTh1520,
    id: 'dd-th1520',
    targetKind: TargetKindDto.block,
    needsImage: true,
    extras: [],
    supportsSectorSize: true,
  );
  static const _ddA733 = FlashMethodDto(
    via: FlashViaDto.ddA733,
    id: 'dd-a733',
    targetKind: TargetKindDto.block,
    needsImage: true,
    extras: [
      ExtraRequirementDto(
        role: ExtraRoleDto.boot0,
        slug: 'boot0',
        hint: 'boot0_sdcard.bin',
        allowedExtensions: ['bin'],
      ),
      ExtraRequirementDto(
        role: ExtraRoleDto.uboot,
        slug: 'uboot',
        hint: 'u-boot.bin',
        allowedExtensions: ['bin', 'itb'],
      ),
    ],
    supportsSectorSize: true,
  );
  static const _fastboot = FlashMethodDto(
    via: FlashViaDto.fastboot,
    id: 'fastboot',
    targetKind: TargetKindDto.fastboot,
    needsImage: true,
    extras: [],
    supportsSectorSize: false,
  );
  static const _fastbootTh1520 = FlashMethodDto(
    via: FlashViaDto.fastbootTh1520,
    id: 'fastboot-th1520',
    targetKind: TargetKindDto.fastboot,
    needsImage: true,
    extras: [
      ExtraRequirementDto(
        role: ExtraRoleDto.uboot,
        slug: 'uboot',
        hint: 'u-boot-with-spl.bin',
        allowedExtensions: ['bin', 'itb'],
      ),
    ],
    supportsSectorSize: false,
  );
  static const _fastbootSpacemit = FlashMethodDto(
    via: FlashViaDto.fastbootSpacemit,
    id: 'fastboot-spacemit',
    targetKind: TargetKindDto.fastboot,
    needsImage: true,
    extras: [
      ExtraRequirementDto(
        role: ExtraRoleDto.bootinfo,
        slug: 'bootinfo',
        hint: 'bootinfo_spinor.bin',
        allowedExtensions: ['bin'],
      ),
      ExtraRequirementDto(
        role: ExtraRoleDto.fsbl,
        slug: 'fsbl',
        hint: 'FSBL.bin',
        allowedExtensions: ['bin'],
      ),
      ExtraRequirementDto(
        role: ExtraRoleDto.env,
        slug: 'env',
        hint: 'env.bin',
        allowedExtensions: ['bin'],
      ),
      ExtraRequirementDto(
        role: ExtraRoleDto.opensbi,
        slug: 'opensbi',
        hint: 'fw_dynamic.itb',
        allowedExtensions: ['itb'],
      ),
      ExtraRequirementDto(
        role: ExtraRoleDto.uboot,
        slug: 'uboot',
        hint: 'u-boot.itb',
        allowedExtensions: ['bin', 'itb'],
      ),
    ],
    supportsSectorSize: false,
  );
  static const _rkRoot = FlashMethodDto(
    via: FlashViaDto.rkRoot,
    id: 'rk-root',
    targetKind: TargetKindDto.rockusb,
    needsImage: true,
    extras: [],
    supportsSectorSize: false,
  );
  static const _rkLoader = FlashMethodDto(
    via: FlashViaDto.rkLoader,
    id: 'rk-loader',
    targetKind: TargetKindDto.rockusb,
    needsImage: false,
    extras: [
      ExtraRequirementDto(
        role: ExtraRoleDto.loader,
        slug: 'loader',
        hint: 'rk35XX_spl_loader_*.bin',
        allowedExtensions: ['bin'],
      ),
    ],
    supportsSectorSize: false,
  );
  static const _rkSpi = FlashMethodDto(
    via: FlashViaDto.rkSpi,
    id: 'rk-spi',
    targetKind: TargetKindDto.rockusb,
    needsImage: false,
    extras: [
      ExtraRequirementDto(
        role: ExtraRoleDto.uboot,
        slug: 'uboot',
        hint: 'u-boot-rockchip-spi.bin',
        allowedExtensions: ['bin', 'itb'],
      ),
    ],
    supportsSectorSize: false,
  );
  static const _rkIdbloaderUboot = FlashMethodDto(
    via: FlashViaDto.rkIdbloaderUboot,
    id: 'rk-idbloader-uboot',
    targetKind: TargetKindDto.rockusb,
    needsImage: false,
    extras: [
      ExtraRequirementDto(
        role: ExtraRoleDto.idbloader,
        slug: 'idbloader',
        hint: 'idbloader.img',
        allowedExtensions: ['img'],
      ),
      ExtraRequirementDto(
        role: ExtraRoleDto.uboot,
        slug: 'uboot',
        hint: 'u-boot.itb',
        allowedExtensions: ['bin', 'itb'],
      ),
    ],
    supportsSectorSize: false,
  );

  static const List<DeviceGroupDto> defaultGroups = [
    DeviceGroupDto(
      arch: DeviceArchDto.riscv,
      soc: 'jh7110',
      devices: ['visionfive-2', 'milkv-mars', 'dc-roma'],
      flashMethods: [_ddWhole],
    ),
    DeviceGroupDto(
      arch: DeviceArchDto.riscv,
      soc: 'eic7700',
      devices: [
        'eic7700-evb',
        'hifive-premier-p550',
        'milkv-megrez',
        'star-pro-64',
        'eic7700-sbc',
      ],
      flashMethods: [_ddBootRoot, _fastboot],
    ),
    DeviceGroupDto(
      arch: DeviceArchDto.riscv,
      soc: 'th1520',
      devices: ['t-head-light-a', 'licheepi-4a', 'milkv-meles'],
      flashMethods: [_fastbootTh1520, _ddTh1520],
    ),
    DeviceGroupDto(
      arch: DeviceArchDto.riscv,
      soc: 'k1',
      devices: [
        'muse-box',
        'muse-book',
        'muse-pi',
        'muse-pi-pro',
        'dc-roma-2',
        'licheepi-3a',
        'orangepi-rv2',
      ],
      flashMethods: [_fastbootSpacemit],
    ),
    DeviceGroupDto(
      arch: DeviceArchDto.arm64,
      soc: 'rockchip',
      devices: [
        'radxa-rock-5',
        'radxa-rock-4d',
        'dshanpi-a1',
        'other-rockchip-devices',
      ],
      flashMethods: [_rkRoot, _ddRoot, _rkLoader, _rkSpi, _rkIdbloaderUboot],
    ),
    DeviceGroupDto(
      arch: DeviceArchDto.arm64,
      soc: 'a733',
      devices: ['radxa-cubie-a7a', 'radxa-cubie-a7z'],
      flashMethods: [_ddA733],
    ),
  ];

  static const List<String> defaultImageFileExtensions = [
    'img',
    'iso',
    'boot.ext4',
    'efi.fat32',
    'ext4',
    'tar.xz',
    'tar.gz',
    'txz',
    'tgz',
    'tar',
  ];

  static final List<TargetDeviceDto> defaultTargets = [
    mockTarget(
      id: '/dev/sdb',
      name: 'Mock USB Drive',
      description: 'Removable Flash Drive (/dev/sdb)',
      sizeBytes: 32000000000,
      busType: 'USB',
    ),
    mockTarget(
      id: '/dev/mmcblk0',
      name: 'Mock SD Card',
      description: 'SD/MMC Card Reader (/dev/mmcblk0)',
      sizeBytes: 64000000000,
      busType: 'MMC',
    ),
    mockTarget(
      id: '/dev/bus/usb/001/004',
      name: 'Mock Fastboot Device',
      description: 'Fastboot · /dev/bus/usb/001/004',
      sizeBytes: null,
      busType: 'USB',
      kind: TargetKindDto.fastboot,
    ),
    mockTarget(
      id: '/dev/bus/usb/001/005',
      name: 'Mock RockUSB Device',
      description: 'RockUSB · /dev/bus/usb/001/005',
      sizeBytes: null,
      busType: 'USB',
      kind: TargetKindDto.rockusb,
    ),
  ];

  static final Map<(DeviceArchDto, String), List<ImageDto>> _defaultImages = {
    (DeviceArchDto.riscv, 'jh7110'): [
      mockImage(
        variant: '25-crimson-preview',
        sizeBytes: 3652822392,
        date: '20250603-113217',
        isLatest: true,
      ),
      mockImage(
        variant: '25-crimson-preview',
        sizeBytes: 3882766480,
        date: '20250417-133752',
      ),
      mockImage(
        variant: '23-beige-preview',
        sizeBytes: 3765128824,
        date: '20250116-163034',
      ),
    ],
    (DeviceArchDto.riscv, 'eic7700'): [
      mockImage(
        variant: '25-crimson-preview',
        sizeBytes: 4067565040,
        date: '20250729-125156',
        isLatest: true,
      ),
    ],
    (DeviceArchDto.riscv, 'th1520'): [
      mockImage(
        variant: '25-crimson-preview',
        sizeBytes: 4191236016,
        date: '20250928-121959',
        isLatest: true,
      ),
    ],
    (DeviceArchDto.riscv, 'k1'): [
      mockImage(
        variant: '25-crimson-preview',
        sizeBytes: 4363217548,
        date: '20260518-104845',
        isLatest: true,
      ),
    ],
    (DeviceArchDto.arm64, 'rockchip'): [
      mockImage(
        variant: '25-crimson-preview',
        sizeBytes: 4336263404,
        date: '20251103-114144',
        isLatest: true,
      ),
    ],
    (DeviceArchDto.arm64, 'a733'): [
      mockImage(
        variant: '25-crimson-preview',
        sizeBytes: 4422979672,
        date: '20251121-162850',
        isLatest: true,
      ),
    ],
  };

  @override
  Future<void> crateApiInitApp() async {}

  @override
  void crateApiFrbInternalDisposeLogger() {}

  @override
  Stream<FrbLogRecord> crateApiFrbInternalInitLogger({
    required String maxLevel,
  }) => const Stream<FrbLogRecord>.empty();

  @override
  String crateApiFrbInternalLoggingMaxLevel() => 'WARN';

  @override
  bool crateApiFrbInternalLoggingSetupDartLoggingOutput() => false;

  @override
  Future<ManifestStatusDto> crateApiCatalogEnsureManifest() async {
    ensureManifestCalls++;
    if (onEnsureManifest != null) return onEnsureManifest!();
    return ManifestStatusDto(fromCache: true, imageCount: BigInt.from(205));
  }

  @override
  Future<ManifestStatusDto> crateApiCatalogRefreshManifest() async {
    refreshManifestCalls++;
    if (onRefreshManifest != null) return onRefreshManifest!();
    return ManifestStatusDto(fromCache: false, imageCount: BigInt.from(205));
  }

  @override
  List<DeviceGroupDto> crateApiCatalogListDeviceGroups() {
    if (onListDeviceGroups != null) return onListDeviceGroups!();
    return defaultGroups;
  }

  @override
  List<String> crateApiValidationImageFileExtensions() {
    if (onImageFileExtensions != null) return onImageFileExtensions!();
    return defaultImageFileExtensions;
  }

  @override
  Future<FileCheckDto> crateApiValidationCheckFile({
    required String path,
    ExtraRoleDto? role,
  }) async {
    if (onCheckFile != null) return onCheckFile!(path, role);
    final extensions = role == null
        ? defaultImageFileExtensions
        : _extensionsForRole(role);
    return _matchesExtension(path, extensions)
        ? FileCheckDto.valid
        : FileCheckDto.unsupportedFormat;
  }

  Set<String> _extensionsForRole(ExtraRoleDto role) {
    return {
      for (final group in defaultGroups)
        for (final method in group.flashMethods)
          for (final extra in method.extras)
            if (extra.role == role) ...extra.allowedExtensions,
    };
  }

  static bool _matchesExtension(String path, Iterable<String> extensions) {
    final name = path.replaceAll('\\', '/').split('/').last.toLowerCase();
    return extensions.any(
      (extension) => name.endsWith('.${extension.toLowerCase()}'),
    );
  }

  @override
  Future<List<ImageDto>> crateApiCatalogListImages({
    required DeviceArchDto arch,
    required String soc,
  }) async {
    if (onListImages != null) return onListImages!(arch, soc);
    return _defaultImages[(arch, soc.toLowerCase())] ?? const [];
  }

  @override
  Future<List<TargetDeviceDto>> crateApiTargetsListTargets() async {
    listTargetsCalls++;
    if (onListTargets != null) return onListTargets!();
    return defaultTargets;
  }

  @override
  Future<CacheInfoDto> crateApiCacheGetCacheInfo() async {
    getCacheInfoCalls++;
    if (onGetCacheInfo != null) return onGetCacheInfo!();
    return defaultCacheInfo;
  }

  @override
  Future<CacheInfoDto> crateApiCacheSetCacheDir({required String path}) async {
    setCacheDirPaths.add(path);
    if (onSetCacheDir != null) return onSetCacheDir!(path);
    return CacheInfoDto(
      cacheDir: path,
      defaultCacheDir: defaultCacheInfo.defaultCacheDir,
      configPath: defaultCacheInfo.configPath,
      isCustom: path != defaultCacheInfo.defaultCacheDir,
      sizeBytes: defaultCacheInfo.sizeBytes,
      fileCount: defaultCacheInfo.fileCount,
    );
  }

  @override
  Future<CacheInfoDto> crateApiCacheResetCacheDir() async {
    resetCacheDirCalls++;
    if (onResetCacheDir != null) return onResetCacheDir!();
    return defaultCacheInfo;
  }

  @override
  Future<CacheClearResultDto> crateApiCacheClearCache() async {
    clearCacheCalls++;
    if (onClearCache != null) return onClearCache!();
    return CacheClearResultDto(
      freedBytes: BigInt.zero,
      removedFiles: BigInt.zero,
    );
  }

  @override
  bool crateApiFlashCancelFlash() {
    cancelFlashCalls++;
    if (onCancelFlash != null) return onCancelFlash!();
    return false;
  }

  @override
  Stream<FlashEventDto> crateApiFlashFlash({required FlashRequestDto request}) {
    flashRequests.add(request);
    if (onFlash != null) return onFlash!(request);
    return Stream.fromIterable([
      FlashEventDto(
        phase: FlashPhaseDto.preparing,
        doneBytes: BigInt.zero,
        stepIndex: 1,
        totalSteps: 3,
      ),
      FlashEventDto(
        phase: FlashPhaseDto.writing,
        doneBytes: BigInt.from(10),
        totalBytes: BigInt.from(10),
        stepIndex: 2,
        totalSteps: 3,
      ),
      FlashEventDto(
        phase: FlashPhaseDto.syncing,
        doneBytes: BigInt.zero,
        stepIndex: 3,
        totalSteps: 3,
      ),
      FlashEventDto(
        phase: FlashPhaseDto.completed,
        doneBytes: BigInt.one,
        totalBytes: BigInt.one,
        stepIndex: 3,
        totalSteps: 3,
      ),
    ]);
  }
}
