import 'package:deepin_ports_installer/rust/api.dart';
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

ImageDto mockImage({
  required DeviceArchDto arch,
  required String device,
  required String variant,
  required int sizeBytes,
  required String date,
  required String link,
}) {
  return ImageDto(
    arch: arch,
    device: device,
    variant: variant,
    sizeBytes: BigInt.from(sizeBytes),
    date: date,
    formattedDate: _formatMockDate(date),
    link: link,
  );
}

TargetDeviceDto mockTarget({
  required String id,
  required String name,
  required String description,
  required int? sizeBytes,
  required String busType,
  TargetKindDto kind = TargetKindDto.block,
  bool isRemovable = true,
  bool isSystem = false,
  bool isReadOnly = false,
  List<String> mountpoints = const [],
}) {
  return TargetDeviceDto(
    id: id,
    name: name,
    description: description,
    sizeBytes: sizeBytes == null ? null : BigInt.from(sizeBytes),
    busType: busType,
    kind: kind,
    isRemovable: isRemovable,
    isSystem: isSystem,
    isReadOnly: isReadOnly,
    mountpoints: mountpoints,
  );
}

/// Initializes [RustLib] in mock mode with a [MockRustLibApi] and registers a
/// tearDown hook to dispose it after the test finishes.
MockRustLibApi initMockRustApi({
  Future<List<DeviceGroupDto>> Function()? onListDeviceGroups,
  Future<List<ImageDto>> Function(DeviceArchDto arch, String soc)? onListImages,
  Future<List<TargetDeviceDto>> Function(bool includeAll)? onListTargets,
  Stream<FlashEventDto> Function(FlashRequestDto request)? onFlash,
  bool Function()? onCancelFlash,
}) {
  if (RustLib.instance.initialized) {
    RustLib.dispose();
  }
  final api = MockRustLibApi(
    onListDeviceGroups: onListDeviceGroups,
    onListImages: onListImages,
    onListTargets: onListTargets,
    onFlash: onFlash,
    onCancelFlash: onCancelFlash,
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
    this.onListDeviceGroups,
    this.onListImages,
    this.onListTargets,
    this.onFlash,
    this.onCancelFlash,
  });

  final Future<List<DeviceGroupDto>> Function()? onListDeviceGroups;
  final Future<List<ImageDto>> Function(DeviceArchDto arch, String soc)?
  onListImages;
  final Future<List<TargetDeviceDto>> Function(bool includeAll)? onListTargets;
  final Stream<FlashEventDto> Function(FlashRequestDto request)? onFlash;
  final bool Function()? onCancelFlash;

  final List<FlashRequestDto> flashRequests = [];
  int listTargetsCalls = 0;
  int cancelFlashCalls = 0;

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
      ),
      ExtraRequirementDto(
        role: ExtraRoleDto.uboot,
        slug: 'uboot',
        hint: 'u-boot.bin',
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
      ),
      ExtraRequirementDto(
        role: ExtraRoleDto.fsbl,
        slug: 'fsbl',
        hint: 'FSBL.bin',
      ),
      ExtraRequirementDto(role: ExtraRoleDto.env, slug: 'env', hint: 'env.bin'),
      ExtraRequirementDto(
        role: ExtraRoleDto.opensbi,
        slug: 'opensbi',
        hint: 'fw_dynamic.itb',
      ),
      ExtraRequirementDto(
        role: ExtraRoleDto.uboot,
        slug: 'uboot',
        hint: 'u-boot.itb',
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
      ),
      ExtraRequirementDto(
        role: ExtraRoleDto.uboot,
        slug: 'uboot',
        hint: 'u-boot.itb',
      ),
    ],
    supportsSectorSize: false,
  );

  static const List<DeviceGroupDto> defaultGroups = [
    DeviceGroupDto(
      arch: DeviceArchDto.riscv,
      platform: 'sifive-u74',
      soc: 'jh7110',
      devices: ['visionfive-2', 'milkv-mars', 'dc-roma'],
      links: [
        'https://deepin-community.github.io/sig-deepin-ports/docs/install/jh7110',
      ],
      flashMethods: [_ddWhole],
    ),
    DeviceGroupDto(
      arch: DeviceArchDto.riscv,
      platform: 'sifive-p550',
      soc: 'eic7700',
      devices: [
        'eic7700-evb',
        'hifive-premier-p550',
        'milkv-megrez',
        'star-pro-64',
        'eic7700-sbc',
      ],
      links: [
        'https://deepin-community.github.io/sig-deepin-ports/docs/install/eic7700',
      ],
      flashMethods: [_ddBootRoot, _fastboot],
    ),
    DeviceGroupDto(
      arch: DeviceArchDto.riscv,
      platform: 'xiuantie-c910',
      soc: 'th1520',
      devices: ['t-head-light-a', 'licheepi-4a', 'milkv-meles'],
      links: [
        'https://deepin-community.github.io/sig-deepin-ports/docs/install/th1520',
      ],
      flashMethods: [_fastbootTh1520, _ddTh1520],
    ),
    DeviceGroupDto(
      arch: DeviceArchDto.riscv,
      platform: 'spacemit-x60',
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
      links: [
        'https://deepin-community.github.io/sig-deepin-ports/docs/install/k1',
      ],
      flashMethods: [_fastbootSpacemit],
    ),
    DeviceGroupDto(
      arch: DeviceArchDto.arm64,
      platform: 'rockchip',
      soc: 'rockchip',
      devices: [
        'radxa-rock-5',
        'radxa-rock-4d',
        'dshanpi-a1',
        'other-rockchip-devices',
      ],
      links: [
        'https://deepin-community.github.io/sig-deepin-ports/docs/install/rockchip',
      ],
      flashMethods: [_rkRoot, _ddRoot, _rkLoader, _rkSpi, _rkIdbloaderUboot],
    ),
    DeviceGroupDto(
      arch: DeviceArchDto.arm64,
      platform: 'allwinner',
      soc: 'a733',
      devices: ['radxa-cubie-a7a', 'radxa-cubie-a7z'],
      links: [
        'https://deepin-community.github.io/sig-deepin-ports/docs/install/a733',
      ],
      flashMethods: [_ddA733],
    ),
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
        arch: DeviceArchDto.riscv,
        device: 'jh7110',
        variant: '25-crimson-preview',
        sizeBytes: 3652822392,
        date: '20250603-113217',
        link: 'https://ci.deepin.com/repo/deepin/deepin-ports/cdimage/20250603/riscv64/deepin-25-crimson-preview-riscv64-jh7110-20250603-113217.tar.xz',
      ),
      mockImage(
        arch: DeviceArchDto.riscv,
        device: 'jh7110',
        variant: '25-crimson-preview',
        sizeBytes: 3882766480,
        date: '20250417-133752',
        link: 'https://ci.deepin.com/repo/deepin/deepin-ports/cdimage/20250417/riscv64/deepin-25-crimson-preview-riscv64-jh7110-20250417-133752.tar.xz',
      ),
      mockImage(
        arch: DeviceArchDto.riscv,
        device: 'jh7110',
        variant: '23-beige-preview',
        sizeBytes: 3765128824,
        date: '20250116-163034',
        link: 'https://ci.deepin.com/repo/deepin/deepin-ports/cdimage/20250116/riscv64/deepin-23-beige-preview-riscv64-jh7110-20250116-163034.tar.xz',
      ),
    ],
    (DeviceArchDto.riscv, 'eic7700'): [
      mockImage(
        arch: DeviceArchDto.riscv,
        device: 'eic7700',
        variant: '25-crimson-preview',
        sizeBytes: 4067565040,
        date: '20250729-125156',
        link: 'https://ci.deepin.com/repo/deepin/deepin-ports/cdimage/20250729/riscv64/deepin-25-crimson-preview-riscv64-eic7700-20250729-125156.tar.xz',
      ),
    ],
    (DeviceArchDto.riscv, 'th1520'): [
      mockImage(
        arch: DeviceArchDto.riscv,
        device: 'th1520',
        variant: '25-crimson-preview',
        sizeBytes: 4191236016,
        date: '20250928-121959',
        link: 'https://ci.deepin.com/repo/deepin/deepin-ports/cdimage/20250928/riscv64/deepin-25-crimson-preview-riscv64-th1520-20250928-121959.tar.xz',
      ),
    ],
    (DeviceArchDto.riscv, 'k1'): [
      mockImage(
        arch: DeviceArchDto.riscv,
        device: 'k1',
        variant: '25-crimson-preview',
        sizeBytes: 4363217548,
        date: '20260518-104845',
        link: 'https://ci.deepin.com/repo/deepin/deepin-ports/cdimage/20260518/riscv64/deepin-25-crimson-preview-riscv64-k1-20260518-104845.tar.xz',
      ),
    ],
    (DeviceArchDto.arm64, 'rockchip'): [
      mockImage(
        arch: DeviceArchDto.arm64,
        device: 'rockchip',
        variant: '25-crimson-preview',
        sizeBytes: 4336263404,
        date: '20251103-114144',
        link: 'https://ci.deepin.com/repo/deepin/deepin-ports/cdimage/20251103/arm64/deepin-25-crimson-preview-arm64-rockchip-20251103-114144.tar.xz',
      ),
    ],
    (DeviceArchDto.arm64, 'a733'): [
      mockImage(
        arch: DeviceArchDto.arm64,
        device: 'a733',
        variant: '25-crimson-preview',
        sizeBytes: 4422979672,
        date: '20251121-162850',
        link: 'https://ci.deepin.com/repo/deepin/deepin-ports/cdimage/20251121/arm64/deepin-25-crimson-preview-arm64-a733-20251121-162850.tar.xz',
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
  Future<List<DeviceGroupDto>> crateApiListDeviceGroups() async {
    if (onListDeviceGroups != null) return onListDeviceGroups!();
    return defaultGroups;
  }

  @override
  Future<List<ImageDto>> crateApiListImages({
    required DeviceArchDto arch,
    required String soc,
  }) async {
    if (onListImages != null) return onListImages!(arch, soc);
    return _defaultImages[(arch, soc.toLowerCase())] ?? const [];
  }

  @override
  Future<List<TargetDeviceDto>> crateApiListTargets({required bool includeAll}) async {
    listTargetsCalls++;
    if (onListTargets != null) return onListTargets!(includeAll);
    return defaultTargets;
  }

  @override
  bool crateApiCancelFlash() {
    cancelFlashCalls++;
    if (onCancelFlash != null) return onCancelFlash!();
    return false;
  }

  @override
  Stream<FlashEventDto> crateApiFlash({required FlashRequestDto request}) {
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
