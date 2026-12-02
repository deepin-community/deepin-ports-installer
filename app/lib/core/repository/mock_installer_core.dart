import '../models/device.dart';
import '../models/flash_state.dart';
import '../models/target.dart';
import 'installer_core.dart';

/// Preview-only [InstallerCore] implementation with embedded mock catalog and
/// sample removable targets.
class MockInstallerCore implements InstallerCore {
  const MockInstallerCore();

  static const List<DeviceGroup> _groups = [
    DeviceGroup(
      arch: DeviceArch.riscv,
      platform: 'sifive-u74',
      soc: 'jh7110',
      devices: ['visionfive-2', 'milkv-mars', 'dc-roma'],
      links: [
        'https://deepin-community.github.io/sig-deepin-ports/docs/install/jh7110',
      ],
      flashVia: ['dd-whole'],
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
      flashVia: ['dd-boot-root', 'fastboot'],
    ),
    DeviceGroup(
      arch: DeviceArch.riscv,
      platform: 'xiuantie-c920',
      soc: 'sg2042',
      devices: ['sg2042-evb', 'milkv-pioneer'],
      links: [
        'https://deepin-community.github.io/sig-deepin-ports/docs/install/sg2042',
      ],
      flashVia: ['dd-root'],
    ),
    DeviceGroup(
      arch: DeviceArch.riscv,
      platform: 'xiuantie-c920',
      soc: 'sg2044',
      devices: ['sg2044-evb'],
      links: [
        'https://deepin-community.github.io/sig-deepin-ports/docs/install/sg2044',
      ],
      flashVia: ['dd-root'],
    ),
    DeviceGroup(
      arch: DeviceArch.riscv,
      platform: 'xiuantie-c910',
      soc: 'th1520',
      devices: ['t-head-light-a', 'licheepi-4a', 'milkv-meles'],
      links: [
        'https://deepin-community.github.io/sig-deepin-ports/docs/install/th1520',
      ],
      flashVia: ['fastboot-th1520', 'dd-th1520'],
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
      flashVia: ['fastboot-spacemit'],
    ),
    DeviceGroup(
      arch: DeviceArch.riscv,
      platform: 'spacemit-x100',
      soc: 'k3',
      devices: ['k3-pico-itx'],
      links: [
        'https://deepin-community.github.io/sig-deepin-ports/docs/install/k3',
      ],
      flashVia: ['fastboot-spacemit'],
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
      flashVia: ['iso-write'],
    ),
    DeviceGroup(
      arch: DeviceArch.arm64,
      platform: 'phytium',
      soc: 'phytiumpi',
      devices: ['phytium-pi'],
      links: [
        'https://cdimage.deepin.com/arm64/phytiumpi/README.md',
      ],
      flashVia: ['dd-whole'],
    ),
    DeviceGroup(
      arch: DeviceArch.arm64,
      platform: 'qualcomm',
      soc: 'qcom',
      devices: ['radxa-dragon-q6a', 'radxa-dragon-q8b'],
      links: [
        'https://deepin-community.github.io/sig-deepin-ports/docs/install/q6a',
      ],
      flashVia: ['dd-efi-root'],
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
      flashVia: [
        'rk-root',
        'dd-root',
        'rk-loader',
        'rk-spi',
        'rk-idbloader-uboot',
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
      flashVia: ['dd-a733'],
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
