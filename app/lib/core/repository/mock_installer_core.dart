import '../models/device.dart';
import '../models/flash_state.dart';
import '../models/target.dart';
import 'installer_core.dart';

/// Preview-only [InstallerCore] implementation with embedded mock catalog and
/// sample removable targets.
class MockInstallerCore implements InstallerCore {
  const MockInstallerCore();

  static const _ddWhole = FlashMethod(
    id: 'dd-whole',
    label: 'Whole-Disk Write',
    description: 'Write a single whole-disk image',
    needsImage: true,
  );
  static const _isoWrite = FlashMethod(
    id: 'iso-write',
    label: 'ISO Image Write',
    description: 'Write a bootable ISO image to removable media',
    needsImage: true,
  );
  static const _ddBootRoot = FlashMethod(
    id: 'dd-boot-root',
    label: 'Disk Write (Boot + Root)',
    description: 'Partition media (boot + root) and write partition images',
    needsImage: true,
  );
  static const _ddEfiRoot = FlashMethod(
    id: 'dd-efi-root',
    label: 'Disk Write (EFI + Root)',
    description: 'Partition media (EFI + root) and write partition images',
    needsImage: true,
  );
  static const _ddRoot = FlashMethod(
    id: 'dd-root',
    label: 'Disk Write (Root)',
    description: 'Create a single root partition and write the root image',
    needsImage: true,
  );
  static const _ddTh1520 = FlashMethod(
    id: 'dd-th1520',
    label: 'TF Card Write',
    description: 'Partition TF card (boot + swap + root) and write images',
    needsImage: true,
  );
  static const _ddA733 = FlashMethod(
    id: 'dd-a733',
    label: 'Disk Write (A733)',
    description: 'Partition media and write boot0, U-Boot, and root image',
    needsImage: true,
    extraFiles: [
      ExtraFileSpec(role: 'boot0', label: 'Boot0', hint: 'boot0_sdcard.bin'),
      ExtraFileSpec(role: 'uboot', label: 'U-Boot', hint: 'u-boot.bin'),
    ],
  );
  static const _fastboot = FlashMethod(
    id: 'fastboot',
    label: 'Fastboot',
    description: 'Flash boot and root partitions via Fastboot',
    needsImage: true,
  );
  static const _fastbootTh1520 = FlashMethod(
    id: 'fastboot-th1520',
    label: 'Fastboot',
    description: 'Flash U-Boot, boot, and root via Fastboot',
    needsImage: true,
    extraFiles: [
      ExtraFileSpec(role: 'uboot', label: 'U-Boot', hint: 'u-boot-with-spl.bin'),
    ],
  );
  static const _fastbootSpacemit = FlashMethod(
    id: 'fastboot-spacemit',
    label: 'Fastboot (SpacemiT)',
    description: 'Flash factory bootloader, boot, and root via Fastboot',
    needsImage: true,
    extraFiles: [
      ExtraFileSpec(
        role: 'bootinfo',
        label: 'Bootinfo',
        hint: 'bootinfo_spinor.bin',
      ),
      ExtraFileSpec(role: 'fsbl', label: 'FSBL', hint: 'FSBL.bin'),
      ExtraFileSpec(role: 'env', label: 'U-Boot Env', hint: 'env.bin'),
      ExtraFileSpec(role: 'opensbi', label: 'OpenSBI', hint: 'fw_dynamic.itb'),
      ExtraFileSpec(role: 'uboot', label: 'U-Boot', hint: 'u-boot.itb'),
    ],
  );
  static const _rkRoot = FlashMethod(
    id: 'rk-root',
    label: 'RockUSB Root Image',
    description: 'Write root partition image over RockUSB',
    needsImage: true,
  );
  static const _rkLoader = FlashMethod(
    id: 'rk-loader',
    label: 'RockUSB SPL Loader',
    description: 'Load MaskROM SPL loader over RockUSB',
    needsImage: false,
    extraFiles: [
      ExtraFileSpec(
        role: 'loader',
        label: 'SPL Loader',
        hint: 'rk35XX_spl_loader_*.bin',
      ),
    ],
  );
  static const _rkSpi = FlashMethod(
    id: 'rk-spi',
    label: 'RockUSB SPI Bootloader',
    description: 'Write SPI bootloader over RockUSB',
    needsImage: false,
    extraFiles: [
      ExtraFileSpec(
        role: 'uboot',
        label: 'U-Boot',
        hint: 'u-boot-rockchip-spi.bin',
      ),
    ],
  );
  static const _rkIdbloaderUboot = FlashMethod(
    id: 'rk-idbloader-uboot',
    label: 'RockUSB IDBLoader & U-Boot',
    description: 'Write IDBLoader and U-Boot over RockUSB',
    needsImage: false,
    extraFiles: [
      ExtraFileSpec(role: 'idbloader', label: 'IDBLoader', hint: 'idbloader.img'),
      ExtraFileSpec(role: 'uboot', label: 'U-Boot', hint: 'u-boot.itb'),
    ],
  );

  static const List<DeviceGroup> _groups = [
    DeviceGroup(
      arch: DeviceArch.riscv,
      platform: 'sifive-u74',
      soc: 'jh7110',
      devices: ['visionfive-2', 'milkv-mars', 'dc-roma'],
      links: [
        'https://deepin-community.github.io/sig-deepin-ports/docs/install/jh7110',
      ],
      flashMethods: [_ddWhole],
    ),
    DeviceGroup(
      arch: DeviceArch.riscv,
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
    DeviceGroup(
      arch: DeviceArch.riscv,
      platform: 'xiuantie-c920',
      soc: 'sg2042',
      devices: ['sg2042-evb', 'milkv-pioneer'],
      links: [
        'https://deepin-community.github.io/sig-deepin-ports/docs/install/sg2042',
      ],
      flashMethods: [_ddRoot],
    ),
    DeviceGroup(
      arch: DeviceArch.riscv,
      platform: 'xiuantie-c920',
      soc: 'sg2044',
      devices: ['sg2044-evb'],
      links: [
        'https://deepin-community.github.io/sig-deepin-ports/docs/install/sg2044',
      ],
      flashMethods: [_ddRoot],
    ),
    DeviceGroup(
      arch: DeviceArch.riscv,
      platform: 'xiuantie-c910',
      soc: 'th1520',
      devices: ['t-head-light-a', 'licheepi-4a', 'milkv-meles'],
      links: [
        'https://deepin-community.github.io/sig-deepin-ports/docs/install/th1520',
      ],
      flashMethods: [_fastbootTh1520, _ddTh1520],
    ),
    DeviceGroup(
      arch: DeviceArch.riscv,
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
    DeviceGroup(
      arch: DeviceArch.riscv,
      platform: 'spacemit-x100',
      soc: 'k3',
      devices: ['k3-pico-itx'],
      links: [
        'https://deepin-community.github.io/sig-deepin-ports/docs/install/k3',
      ],
      flashMethods: [_fastbootSpacemit],
    ),
    DeviceGroup(
      arch: DeviceArch.riscv,
      platform: 'generic',
      soc: 'generic',
      devices: [
        'qemu-rv',
        'milkv-titan',
        'ultrarisc-dp1000',
        'sophgo-sg2044',
      ],
      links: [
        'https://deepin-community.github.io/sig-deepin-ports/docs/install/generic',
      ],
      flashMethods: [_isoWrite],
    ),
    DeviceGroup(
      arch: DeviceArch.arm64,
      platform: 'phytium',
      soc: 'phytiumpi',
      devices: ['phytium-pi'],
      links: [
        'https://cdimage.deepin.com/arm64/phytiumpi/README.md',
      ],
      flashMethods: [_ddWhole],
    ),
    DeviceGroup(
      arch: DeviceArch.arm64,
      platform: 'qualcomm',
      soc: 'qcom',
      devices: ['radxa-dragon-q6a', 'radxa-dragon-q8b'],
      links: [
        'https://deepin-community.github.io/sig-deepin-ports/docs/install/q6a',
      ],
      flashMethods: [_ddEfiRoot],
    ),
    DeviceGroup(
      arch: DeviceArch.arm64,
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
      flashMethods: [
        _rkRoot,
        _ddRoot,
        _rkLoader,
        _rkSpi,
        _rkIdbloaderUboot,
      ],
    ),
    DeviceGroup(
      arch: DeviceArch.arm64,
      platform: 'allwinner',
      soc: 'a733',
      devices: ['radxa-cubie-a7a', 'radxa-cubie-a7z'],
      links: [
        'https://deepin-community.github.io/sig-deepin-ports/docs/install/a733',
      ],
      flashMethods: [_ddA733],
    ),
  ];

  static const List<TargetDevice> _targets = [
    TargetDevice(
      id: '/dev/sdb',
      name: 'Mock USB Drive',
      description: 'Removable Flash Drive (/dev/sdb)',
      sizeBytes: 32000000000,
      busType: 'USB',
    ),
    TargetDevice(
      id: '/dev/mmcblk0',
      name: 'Mock SD Card',
      description: 'SD/MMC Card Reader (/dev/mmcblk0)',
      sizeBytes: 64000000000,
      busType: 'MMC',
    ),
  ];

  @override
  Future<List<DeviceGroup>> listDeviceGroups() async => _groups;

  @override
  Future<List<TargetDevice>> listTargets() async => _targets;

  @override
  Stream<FlashStatus> flash({
    required ImageSource source,
    required TargetDevice target,
  }) async* {
    yield FlashStatus(
      phase: FlashPhase.failed,
      message:
          'Core backend is not connected yet — preview mode (${source.displayLabel} -> ${target.id}).',
    );
  }
}
