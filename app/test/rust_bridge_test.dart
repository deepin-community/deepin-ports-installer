import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/core/models/flash_state.dart';
import 'package:deepin_ports_installer/core/models/target.dart';
import 'package:deepin_ports_installer/core/repository/rust_installer_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const core = RustInstallerCore();
  const allTargetsCore = RustInstallerCore(includeAllTargets: true);

  test('listDeviceGroups loads real embedded devices.toml via FFI', () async {
    final groups = await core.listDeviceGroups();

    expect(groups, hasLength(12));

    final jh7110 = groups.firstWhere((g) => g.soc == 'jh7110');
    expect(jh7110.arch, DeviceArch.riscv);
    expect(jh7110.devices, contains('visionfive-2'));
    expect(jh7110.flashVia, ['dd-whole']);
    expect(jh7110.flashMethods, hasLength(1));
    expect(jh7110.flashMethods.single.id, 'dd-whole');
    expect(jh7110.flashMethods.single.label, 'Whole-Disk Write');
    expect(jh7110.flashMethods.single.needsImage, isTrue);
    expect(jh7110.flashMethods.single.extraFiles, isEmpty);

    final k1 = groups.firstWhere((g) => g.soc == 'k1');
    expect(k1.flashMethods, hasLength(1));
    expect(k1.flashMethods.single.id, 'fastboot-spacemit');
    expect(k1.flashMethods.single.label, 'Fastboot (SpacemiT)');
    expect(k1.flashMethods.single.needsImage, isTrue);
    expect(
      k1.flashMethods.single.extraFiles.map((e) => e.role).toList(),
      ['bootinfo', 'fsbl', 'env', 'opensbi', 'uboot'],
    );

    final rockchip = groups.firstWhere((g) => g.soc == 'rockchip');
    expect(rockchip.arch, DeviceArch.arm64);
    expect(rockchip.devices, contains('radxa-rock-5'));
    final rkLoader = rockchip.flashMethods.firstWhere(
      (m) => m.id == 'rk-loader',
    );
    expect(rkLoader.label, 'RockUSB SPL Loader');
    expect(rkLoader.needsImage, isFalse);
    expect(rkLoader.extraFiles.map((e) => e.role).toList(), ['loader']);

    final rkIdbloaderUboot = rockchip.flashMethods.firstWhere(
      (m) => m.id == 'rk-idbloader-uboot',
    );
    expect(rkIdbloaderUboot.label, 'RockUSB IDBLoader & U-Boot');
    expect(rkIdbloaderUboot.needsImage, isFalse);
    expect(
      rkIdbloaderUboot.extraFiles.map((e) => e.role).toList(),
      ['idbloader', 'uboot'],
    );
  });

  test('listTargets scans real local block and USB targets via FFI', () async {
    final flashable = await core.listTargets();
    final allTargets = await allTargetsCore.listTargets();

    expect(allTargets.length, greaterThanOrEqualTo(flashable.length));
    for (final target in allTargets) {
      expect(target.id, isNotEmpty);
      expect(target.name, isNotEmpty);
      expect(target.busType, isNotEmpty);
    }
  });

  test('flash stays unimplemented and emits placeholder status', () async {
    final groups = await core.listDeviceGroups();
    final selected = SelectedDevice(
      group: groups.first,
      model: groups.first.devices.first,
    );
    const target = TargetDevice(
      id: '/dev/null',
      name: 'Null Target',
      description: '/dev/null',
      sizeBytes: null,
      busType: 'USB',
    );

    final statuses = await core
        .flash(source: CatalogDeviceSource(selected), target: target)
        .toList();

    expect(statuses, hasLength(1));
    expect(statuses.single.phase, FlashPhase.failed);
    expect(statuses.single.message, contains('Flashing is not implemented yet'));
  });
}
