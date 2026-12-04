import '../models/device.dart';
import '../models/flash_state.dart';
import '../models/target.dart';
import 'flash_preview_stream.dart';
import 'installer_core.dart';

/// Preview-only [InstallerCore] implementation with embedded mock catalog and
/// sample removable targets.
class MockInstallerCore implements InstallerCore {
  const MockInstallerCore({
    this.flashTickInterval = Duration.zero,
  });

  final Duration flashTickInterval;

  static const _ddWhole = FlashMethod(
    via: FlashViaKind.ddWhole,
    needsImage: true,
  );
  static const _isoWrite = FlashMethod(
    via: FlashViaKind.isoWrite,
    needsImage: true,
  );
  static const _ddBootRoot = FlashMethod(
    via: FlashViaKind.ddBootRoot,
    needsImage: true,
  );
  static const _ddEfiRoot = FlashMethod(
    via: FlashViaKind.ddEfiRoot,
    needsImage: true,
  );
  static const _ddRoot = FlashMethod(
    via: FlashViaKind.ddRoot,
    needsImage: true,
  );
  static const _ddTh1520 = FlashMethod(
    via: FlashViaKind.ddTh1520,
    needsImage: true,
  );
  static const _ddA733 = FlashMethod(
    via: FlashViaKind.ddA733,
    needsImage: true,
    extraRoles: [ExtraFileRole.boot0, ExtraFileRole.uboot],
  );
  static const _fastboot = FlashMethod(
    via: FlashViaKind.fastboot,
    needsImage: true,
  );
  static const _fastbootTh1520 = FlashMethod(
    via: FlashViaKind.fastbootTh1520,
    needsImage: true,
    extraRoles: [ExtraFileRole.uboot],
  );
  static const _fastbootSpacemit = FlashMethod(
    via: FlashViaKind.fastbootSpacemit,
    needsImage: true,
    extraRoles: [
      ExtraFileRole.bootinfo,
      ExtraFileRole.fsbl,
      ExtraFileRole.env,
      ExtraFileRole.opensbi,
      ExtraFileRole.uboot,
    ],
  );
  static const _rkRoot = FlashMethod(
    via: FlashViaKind.rkRoot,
    needsImage: true,
  );
  static const _rkLoader = FlashMethod(
    via: FlashViaKind.rkLoader,
    needsImage: false,
    extraRoles: [ExtraFileRole.loader],
  );
  static const _rkSpi = FlashMethod(
    via: FlashViaKind.rkSpi,
    needsImage: false,
    extraRoles: [ExtraFileRole.uboot],
  );
  static const _rkIdbloaderUboot = FlashMethod(
    via: FlashViaKind.rkIdbloaderUboot,
    needsImage: false,
    extraRoles: [ExtraFileRole.idbloader, ExtraFileRole.uboot],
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
    TargetDevice(
      id: '/dev/bus/usb/001/004',
      name: 'Mock Fastboot Device',
      description: 'Fastboot · /dev/bus/usb/001/004',
      sizeBytes: null,
      busType: 'USB',
      kind: TargetKind.fastboot,
    ),
    TargetDevice(
      id: '/dev/bus/usb/001/005',
      name: 'Mock RockUSB Device',
      description: 'RockUSB · /dev/bus/usb/001/005',
      sizeBytes: null,
      busType: 'USB',
      kind: TargetKind.rockusb,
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
  }) {
    return previewFlashStream(
      source: source,
      target: target,
      tickInterval: flashTickInterval,
    );
  }
}
