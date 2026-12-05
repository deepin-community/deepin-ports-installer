import 'package:deepin_ports_installer/core/error/app_error.dart';
import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/core/models/flash_state.dart';
import 'package:deepin_ports_installer/core/models/target.dart';
import 'package:deepin_ports_installer/core/repository/flash_preview_stream.dart';
import 'package:deepin_ports_installer/core/repository/installer_core.dart';
import 'package:result_dart/result_dart.dart';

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

/// Preview-only [InstallerCore] implementation with embedded mock catalog and
/// sample removable targets.
class MockInstallerCore implements InstallerCore {
  const MockInstallerCore({this.flashTickInterval = Duration.zero});

  final Duration flashTickInterval;

  static const _ddWhole = FlashMethodDto(
    via: FlashViaDto.ddWhole,
    id: 'dd-whole',
    targetKind: TargetKindDto.block,
    needsImage: true,
    extras: [],
    supportsSectorSize: false,
  );
  static const _isoWrite = FlashMethodDto(
    via: FlashViaDto.isoWrite,
    id: 'iso-write',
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
  static const _ddEfiRoot = FlashMethodDto(
    via: FlashViaDto.ddEfiRoot,
    id: 'dd-efi-root',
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

  static const List<DeviceGroupDto> _groups = [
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
      platform: 'xiuantie-c920',
      soc: 'sg2042',
      devices: ['sg2042-evb', 'milkv-pioneer'],
      links: [
        'https://deepin-community.github.io/sig-deepin-ports/docs/install/sg2042',
      ],
      flashMethods: [_ddRoot],
    ),
    DeviceGroupDto(
      arch: DeviceArchDto.riscv,
      platform: 'xiuantie-c920',
      soc: 'sg2044',
      devices: ['sg2044-evb'],
      links: [
        'https://deepin-community.github.io/sig-deepin-ports/docs/install/sg2044',
      ],
      flashMethods: [_ddRoot],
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
      arch: DeviceArchDto.riscv,
      platform: 'spacemit-x100',
      soc: 'k3',
      devices: ['k3-pico-itx'],
      links: [
        'https://deepin-community.github.io/sig-deepin-ports/docs/install/k3',
      ],
      flashMethods: [_fastbootSpacemit],
    ),
    DeviceGroupDto(
      arch: DeviceArchDto.riscv,
      platform: 'generic',
      soc: 'generic',
      devices: ['qemu-rv', 'milkv-titan', 'ultrarisc-dp1000', 'sophgo-sg2044'],
      links: [
        'https://deepin-community.github.io/sig-deepin-ports/docs/install/generic',
      ],
      flashMethods: [_isoWrite],
    ),
    DeviceGroupDto(
      arch: DeviceArchDto.arm64,
      platform: 'phytium',
      soc: 'phytiumpi',
      devices: ['phytium-pi'],
      links: ['https://cdimage.deepin.com/arm64/phytiumpi/README.md'],
      flashMethods: [_ddWhole],
    ),
    DeviceGroupDto(
      arch: DeviceArchDto.arm64,
      platform: 'qualcomm',
      soc: 'qcom',
      devices: ['radxa-dragon-q6a', 'radxa-dragon-q8b'],
      links: [
        'https://deepin-community.github.io/sig-deepin-ports/docs/install/q6a',
      ],
      flashMethods: [_ddEfiRoot],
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

  static final List<TargetDeviceDto> _targets = [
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

  static final Map<(DeviceArchDto, String), List<ImageDto>> _imagesByKey = {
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
      mockImage(
        arch: DeviceArchDto.riscv,
        device: 'eic7700',
        variant: '23-beige-preview',
        sizeBytes: 4507110368,
        date: '20250415-101735',
        link: 'https://ci.deepin.com/repo/deepin/deepin-ports/cdimage/20250415/riscv64/deepin-23-beige-preview-riscv64-eic7700-20250415-101735.tar.xz',
      ),
    ],
    (DeviceArchDto.riscv, 'sg2042'): [
      mockImage(
        arch: DeviceArchDto.riscv,
        device: 'sg2042',
        variant: '25-crimson-preview',
        sizeBytes: 5143081868,
        date: '20250922-124922',
        link: 'https://ci.deepin.com/repo/deepin/deepin-ports/cdimage/20250922/riscv64/deepin-25-crimson-preview-riscv64-sg2042-20250922-124922.tar.xz',
      ),
      mockImage(
        arch: DeviceArchDto.riscv,
        device: 'sg2042',
        variant: '23-beige-preview',
        sizeBytes: 3385246972,
        date: '20240815-125146',
        link: 'https://ci.deepin.com/repo/deepin/deepin-ports/cdimage/20240815/riscv64/deepin-23-beige-preview-riscv64-sg2042-20240815-125146.tar.xz',
      ),
    ],
    (DeviceArchDto.riscv, 'sg2044'): [
      mockImage(
        arch: DeviceArchDto.riscv,
        device: 'sg2044',
        variant: '25-crimson-preview',
        sizeBytes: 4842016088,
        date: '20251219-112123',
        link: 'https://ci.deepin.com/repo/deepin/deepin-ports/cdimage/20251219/riscv64/deepin-25-crimson-preview-riscv64-sg2044-20251219-112123.tar.xz',
      ),
      mockImage(
        arch: DeviceArchDto.riscv,
        device: 'sg2044',
        variant: '25-crimson-preview',
        sizeBytes: 4422708004,
        date: '20251208-100625',
        link: 'https://ci.deepin.com/repo/deepin/deepin-ports/cdimage/20251208/riscv64/deepin-25-crimson-preview-riscv64-sg2044-20251208-100625.tar.xz',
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
      mockImage(
        arch: DeviceArchDto.riscv,
        device: 'th1520',
        variant: '23-beige-preview',
        sizeBytes: 3364857304,
        date: '20241227-161022',
        link: 'https://ci.deepin.com/repo/deepin/deepin-ports/cdimage/20241227/riscv64/deepin-23-beige-preview-riscv64-th1520-20241227-161022.tar.xz',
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
      mockImage(
        arch: DeviceArchDto.riscv,
        device: 'k1',
        variant: '23-beige-preview',
        sizeBytes: 4580000664,
        date: '20250205-103927',
        link: 'https://ci.deepin.com/repo/deepin/deepin-ports/cdimage/20250205/riscv64/deepin-23-beige-preview-riscv64-k1-20250205-103927.tar.xz',
      ),
    ],
    (DeviceArchDto.riscv, 'k3'): [
      mockImage(
        arch: DeviceArchDto.riscv,
        device: 'k3',
        variant: 'next-crimson-preview',
        sizeBytes: 4353203768,
        date: '20260914-102252',
        link: 'https://ci.deepin.com/repo/deepin/deepin-ports/cdimage/20260914/riscv64/deepin-next-crimson-preview-riscv64-k3-20260914-102252.tar.xz',
      ),
      mockImage(
        arch: DeviceArchDto.riscv,
        device: 'k3',
        variant: '25-crimson-preview',
        sizeBytes: 4719047288,
        date: '20260522-101323',
        link: 'https://ci.deepin.com/repo/deepin/deepin-ports/cdimage/20260522/riscv64/deepin-25-crimson-preview-riscv64-k3-20260522-101323.tar.xz',
      ),
    ],
    (DeviceArchDto.riscv, 'generic'): [
      mockImage(
        arch: DeviceArchDto.riscv,
        device: 'generic',
        variant: '25-crimson-immutable',
        sizeBytes: 4910651392,
        date: '20251224-174856',
        link: 'https://ci.deepin.com/repo/deepin/deepin-ports/cdimage/20251225/riscv64/deepin-25-crimson-immutable-riscv64-20251224-174856.iso',
      ),
      mockImage(
        arch: DeviceArchDto.riscv,
        device: 'generic',
        variant: '23-beige-preview',
        sizeBytes: 3621093376,
        date: '20250109-210254',
        link: 'https://ci.deepin.com/repo/deepin/deepin-ports/cdimage/20250110/riscv64/deepin-23-beige-preview-riscv64-20250109-210254.iso',
      ),
    ],
    (DeviceArchDto.arm64, 'phytiumpi'): [
      mockImage(
        arch: DeviceArchDto.arm64,
        device: 'phytiumpi',
        variant: '25-crimson-preview',
        sizeBytes: 4742040956,
        date: '20250422-114504',
        link: 'https://ci.deepin.com/repo/deepin/deepin-ports/cdimage/20250422/arm64/deepin-25-crimson-preview-arm64-phytiumpi-20250422-114504.tar.xz',
      ),
      mockImage(
        arch: DeviceArchDto.arm64,
        device: 'phytiumpi',
        variant: '23-beige-preview',
        sizeBytes: 2856736472,
        date: '20240828-133605',
        link: 'https://ci.deepin.com/repo/deepin/deepin-ports/cdimage/20240828/arm64/deepin-23-beige-preview-arm64-phytiumpi-20240828-133605.tar.xz',
      ),
    ],
    (DeviceArchDto.arm64, 'qcom'): [
      mockImage(
        arch: DeviceArchDto.arm64,
        device: 'qcom',
        variant: '25-crimson-preview',
        sizeBytes: 4671534192,
        date: '20260818-144621',
        link: 'https://ci.deepin.com/repo/deepin/deepin-ports/cdimage/20260818/arm64/deepin-25-crimson-preview-arm64-qcom-20260818-144621.tar.xz',
      ),
      mockImage(
        arch: DeviceArchDto.arm64,
        device: 'qcom',
        variant: '25-crimson-preview',
        sizeBytes: 4546748788,
        date: '20260603-151158',
        link: 'https://ci.deepin.com/repo/deepin/deepin-ports/cdimage/20260603/arm64/deepin-25-crimson-preview-arm64-qcom-20260603-151158.tar.xz',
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
      mockImage(
        arch: DeviceArchDto.arm64,
        device: 'rockchip',
        variant: '25-crimson-preview',
        sizeBytes: 4413505196,
        date: '20251103-111909',
        link: 'https://ci.deepin.com/repo/deepin/deepin-ports/cdimage/20251103/arm64/deepin-25-crimson-preview-arm64-rockchip-20251103-111909.tar.xz',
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
      mockImage(
        arch: DeviceArchDto.arm64,
        device: 'a733',
        variant: '25-crimson-preview',
        sizeBytes: 4401275684,
        date: '20251118-115143',
        link: 'https://ci.deepin.com/repo/deepin/deepin-ports/cdimage/20251118/arm64/deepin-25-crimson-preview-arm64-a733-20251118-115143.tar.xz',
      ),
    ],
  };

  @override
  AsyncAppResult<List<DeviceGroupDto>> listDeviceGroups() async =>
      const Success(_groups);

  @override
  AsyncAppResult<List<ImageDto>> listImages({
    required DeviceArchDto arch,
    required String soc,
  }) async {
    return Success(_imagesByKey[(arch, soc.toLowerCase())] ?? const []);
  }

  @override
  AsyncAppResult<List<TargetDeviceDto>> listTargets() async =>
      Success(_targets);

  @override
  Stream<AppResult<FlashStatus>> flash({
    required ImageSource source,
    required TargetDeviceDto target,
  }) {
    return previewFlashStream(
      source: source,
      target: target,
      tickInterval: flashTickInterval,
    );
  }
}
