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
    expect(jh7110.flashMethods.single.via, FlashViaKind.ddWhole);
    expect(jh7110.flashMethods.single.id, 'dd-whole');
    expect(jh7110.flashMethods.single.needsImage, isTrue);
    expect(jh7110.flashMethods.single.extraRoles, isEmpty);

    final k1 = groups.firstWhere((g) => g.soc == 'k1');
    expect(k1.flashMethods, hasLength(1));
    expect(k1.flashMethods.single.via, FlashViaKind.fastbootSpacemit);
    expect(k1.flashMethods.single.id, 'fastboot-spacemit');
    expect(k1.flashMethods.single.needsImage, isTrue);
    expect(
      k1.flashMethods.single.extraRoles,
      [
        ExtraFileRole.bootinfo,
        ExtraFileRole.fsbl,
        ExtraFileRole.env,
        ExtraFileRole.opensbi,
        ExtraFileRole.uboot,
      ],
    );

    final rockchip = groups.firstWhere((g) => g.soc == 'rockchip');
    expect(rockchip.arch, DeviceArch.arm64);
    expect(rockchip.devices, contains('radxa-rock-5'));
    final rkLoader = rockchip.flashMethods.firstWhere(
      (m) => m.via == FlashViaKind.rkLoader,
    );
    expect(rkLoader.id, 'rk-loader');
    expect(rkLoader.needsImage, isFalse);
    expect(rkLoader.extraRoles, [ExtraFileRole.loader]);

    final rkIdbloaderUboot = rockchip.flashMethods.firstWhere(
      (m) => m.via == FlashViaKind.rkIdbloaderUboot,
    );
    expect(rkIdbloaderUboot.id, 'rk-idbloader-uboot');
    expect(rkIdbloaderUboot.needsImage, isFalse);
    expect(
      rkIdbloaderUboot.extraRoles,
      [ExtraFileRole.idbloader, ExtraFileRole.uboot],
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

  test('flash emits preview progress sequence until real flashing is connected',
      () async {
    const fastCore = RustInstallerCore(flashTickInterval: Duration.zero);
    final groups = await fastCore.listDeviceGroups();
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

    final statuses = await fastCore
        .flash(source: CatalogDeviceSource(selected), target: target)
        .toList();

    expect(statuses.length, greaterThan(1));
    double previousProgress = -1;
    for (final status in statuses.take(statuses.length - 1)) {
      expect(status.phase.isActive, isTrue);
      expect(status.progress, isNotNull);
      expect(status.progress!, greaterThan(previousProgress));
      previousProgress = status.progress!;
    }
    expect(statuses.last.phase, FlashPhase.completed);
    expect(statuses.last.progress, 1.0);
    expect(statuses.last.message, contains('Real flashing is not connected yet'));
  });
}
