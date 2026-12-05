import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/core/models/flash_state.dart';
import 'package:deepin_ports_installer/core/models/target.dart';
import 'package:deepin_ports_installer/core/repository/rust_installer_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const core = RustInstallerCore();
  const allTargetsCore = RustInstallerCore(includeAllTargets: true);

  test('listDeviceGroups loads real embedded devices.toml via FFI', () async {
    final groups = (await core.listDeviceGroups()).getOrThrow();

    expect(groups, hasLength(12));

    final jh7110 = groups.firstWhere((g) => g.soc == 'jh7110');
    expect(jh7110.arch, DeviceArch.riscv);
    expect(jh7110.devices, contains('visionfive-2'));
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

  test('listImages loads embedded images.toml entries newest first via FFI',
      () async {
    final jh7110Images = (await core.listImages(
      arch: DeviceArch.riscv,
      soc: 'jh7110',
    ))
        .getOrThrow();
    expect(jh7110Images.length, greaterThan(1));
    expect(jh7110Images.first.variant, '25-crimson-preview');
    expect(
      jh7110Images.any((img) => img.variant == '23-beige-preview'),
      isTrue,
    );
    for (var i = 0; i < jh7110Images.length; i++) {
      final image = jh7110Images[i];
      expect(image.arch, DeviceArch.riscv);
      expect(image.device, 'jh7110');
      expect(image.variant, isNotEmpty);
      expect(image.sizeBytes, greaterThan(0));
      expect(image.date, isNotEmpty);
      expect(image.link, isNotEmpty);
      if (i > 0) {
        expect(jh7110Images[i - 1].date.compareTo(image.date), greaterThanOrEqualTo(0));
      }
    }

    final k1Images = (await core.listImages(
      arch: DeviceArch.riscv,
      soc: 'k1',
    ))
        .getOrThrow();
    expect(k1Images, isNotEmpty);
    expect(k1Images.every((img) => img.device == 'k1'), isTrue);
  });

  test('listTargets scans real local block and USB targets via FFI', () async {
    final flashable = (await core.listTargets()).getOrThrow();
    final allTargets = (await allTargetsCore.listTargets()).getOrThrow();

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
    final groups = (await fastCore.listDeviceGroups()).getOrThrow();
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

    final events = await fastCore
        .flash(source: CatalogDeviceSource(selected), target: target)
        .toList();
    expect(events.every((event) => event.isSuccess()), isTrue);
    final statuses = events.map((event) => event.getOrThrow()).toList();

    expect(statuses.length, greaterThan(1));
    double previousProgress = -1;
    for (final status in statuses.take(statuses.length - 1)) {
      expect(status.phase.isActive, isTrue);
      if (status.phase == FlashPhase.syncing) {
        expect(status.progress, isNull);
      } else {
        expect(status.progress, isNotNull);
        expect(status.progress!, greaterThan(previousProgress));
        previousProgress = status.progress!;
      }
    }
    expect(statuses.any((s) => s.phase == FlashPhase.syncing), isTrue);
    expect(statuses.last.phase, FlashPhase.completed);
    expect(statuses.last.progress, 1.0);
    expect(statuses.last.message, contains('Real flashing is not connected yet'));
  });
}
