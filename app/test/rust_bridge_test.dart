import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:deepin_ports_installer/core/error/app_error.dart';
import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/core/models/flash_state.dart';
import 'package:deepin_ports_installer/core/models/target.dart';
import 'package:deepin_ports_installer/core/repository/rust_installer_core.dart';
import 'package:deepin_ports_installer/l10n/app_localizations.dart';
import 'package:deepin_ports_installer/l10n/catalog_l10n.dart';
import 'package:deepin_ports_installer/rust/frb_generated.dart';
import 'package:deepin_ports_installer/rust/rust_bridge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';

List<int> _buildTar(Map<String, List<int>> entries) {
  final out = <int>[];
  for (final entry in entries.entries) {
    final header = List<int>.filled(512, 0);
    final nameBytes = utf8.encode(entry.key);
    header.setRange(0, nameBytes.length, nameBytes);
    header.setRange(100, 108, ascii.encode('0000644\x00'));
    header.setRange(108, 116, ascii.encode('0000000\x00'));
    header.setRange(116, 124, ascii.encode('0000000\x00'));
    final sizeOctal = entry.value.length.toRadixString(8).padLeft(11, '0');
    header.setRange(124, 136, ascii.encode('$sizeOctal\x00'));
    header.setRange(136, 148, ascii.encode('00000000000\x00'));
    for (var i = 148; i < 156; i++) {
      header[i] = 0x20;
    }
    header[156] = 0x30; // '0'
    header.setRange(257, 263, ascii.encode('ustar\x00'));
    header.setRange(263, 265, ascii.encode('00'));

    final checksum = header.fold<int>(0, (sum, b) => sum + b);
    final cksumOctal = checksum.toRadixString(8).padLeft(6, '0');
    header.setRange(148, 156, ascii.encode('$cksumOctal\x00 '));

    out.addAll(header);
    out.addAll(entry.value);
    final rem = entry.value.length % 512;
    if (rem != 0) {
      out.addAll(List<int>.filled(512 - rem, 0));
    }
  }
  out.addAll(List<int>.filled(1024, 0));
  return out;
}

Future<SelectedDevice> _localJh7110Device(
  RustInstallerCore core,
  String localImagePath,
) async {
  final groups = core.listDeviceGroups();
  final jh7110 = groups.firstWhere((g) => g.soc == 'jh7110');
  return SelectedDevice(
    group: jh7110,
    model: 'visionfive-2',
    flashVia: 'dd-boot-root',
    localImagePath: localImagePath,
  );
}

void main() {
  const core = RustInstallerCore();

  setUpAll(() async {
    (await ensureRustBridgeInitialized()).getOrThrow();
  });

  tearDownAll(() {
    if (RustLib.instance.initialized) {
      RustLib.dispose();
    }
  });

  test('forwards Rust error log records to Dart logging over FFI', () async {
    final previousLevel = Logger.root.level;
    Logger.root.level = Level.WARNING;
    addTearDown(() => Logger.root.level = previousLevel);

    final futureRecord = Logger.root.onRecord
        .where(
          (record) =>
              record.loggerName == 'bridge::api::flash' &&
              record.level == Level.SEVERE &&
              record.message.contains('flash failed'),
        )
        .first
        .timeout(const Duration(seconds: 5));

    const dummyTarget = TargetDeviceDto(
      id: '/dev/null',
      name: 'Null Target',
      description: '/dev/null',
      sizeBytes: null,
      busType: 'USB',
      kind: TargetKindDto.block,
      mountpoints: [],
    );
    final missingPath =
        '${Directory.systemTemp.path}/nonexistent-log-test-${DateTime.now().microsecondsSinceEpoch}.tar.xz';

    await core
        .flash(
          device: await _localJh7110Device(core, missingPath),
          target: dummyTarget,
        )
        .toList();

    final record = await futureRecord;
    expect(record.level, Level.SEVERE);
    expect(record.message, contains('flash failed'));
  });

  test('listDeviceGroups loads real embedded devices.toml via FFI', () {
    final groups = core.listDeviceGroups();

    expect(groups, hasLength(12));

    final jh7110 = groups.firstWhere((g) => g.soc == 'jh7110');
    expect(jh7110.arch, DeviceArchDto.riscv);
    expect(jh7110.devices, contains('visionfive-2'));
    expect(jh7110.flashMethods, hasLength(1));
    expect(jh7110.flashMethods.single.via, FlashViaDto.ddBootRoot);
    expect(jh7110.flashMethods.single.id, 'dd-boot-root');
    expect(jh7110.flashMethods.single.targetKind, TargetKindDto.block);
    expect(jh7110.flashMethods.single.needsImage, isTrue);
    expect(jh7110.flashMethods.single.supportsCustomFiles, isTrue);
    expect(jh7110.flashMethods.single.packageExtensions, [
      'tar.xz',
      'tar.gz',
      'txz',
      'tgz',
      'tar',
    ]);
    expect(jh7110.flashMethods.single.imageFiles.map((e) => e.role).toList(), [
      ArtifactRoleDto.boot,
      ArtifactRoleDto.root,
    ]);
    expect(jh7110.flashMethods.single.extras, isEmpty);

    final generic = groups.firstWhere((g) => g.soc == 'generic');
    expect(generic.flashMethods.single.via, FlashViaDto.isoWrite);
    expect(generic.flashMethods.single.supportsCustomFiles, isFalse);
    expect(generic.flashMethods.single.packageExtensions, ['iso']);

    final k1 = groups.firstWhere((g) => g.soc == 'k1');
    expect(k1.flashMethods, hasLength(1));
    expect(k1.flashMethods.single.via, FlashViaDto.fastbootSpacemit);
    expect(k1.flashMethods.single.id, 'fastboot-spacemit');
    expect(k1.flashMethods.single.targetKind, TargetKindDto.fastboot);
    expect(k1.flashMethods.single.needsImage, isTrue);
    expect(k1.flashMethods.single.extras.map((e) => e.role).toList(), [
      ArtifactRoleDto.bootinfo,
      ArtifactRoleDto.fsbl,
      ArtifactRoleDto.env,
      ArtifactRoleDto.opensbi,
      ArtifactRoleDto.uboot,
    ]);
    expect(k1.flashMethods.single.extras.last.hint, 'u-boot.itb');

    final rockchip = groups.firstWhere((g) => g.soc == 'rockchip');
    expect(rockchip.arch, DeviceArchDto.arm64);
    expect(rockchip.devices, contains('radxa-rock-5'));
    final rkLoader = rockchip.flashMethods.firstWhere(
      (m) => m.via == FlashViaDto.rkLoader,
    );
    expect(rkLoader.id, 'rk-loader');
    expect(rkLoader.targetKind, TargetKindDto.rockusb);
    expect(rkLoader.needsImage, isFalse);
    expect(rkLoader.supportsCustomFiles, isFalse);
    expect(rkLoader.extras.map((e) => e.role).toList(), [
      ArtifactRoleDto.loader,
    ]);
    expect(rkLoader.extras.single.hint, 'rk35XX_spl_loader_*.bin');

    final rkIdbloaderUboot = rockchip.flashMethods.firstWhere(
      (m) => m.via == FlashViaDto.rkIdbloaderUboot,
    );
    expect(rkIdbloaderUboot.id, 'rk-idbloader-uboot');
    expect(rkIdbloaderUboot.targetKind, TargetKindDto.rockusb);
    expect(rkIdbloaderUboot.needsImage, isFalse);
    expect(rkIdbloaderUboot.extras.map((e) => e.role).toList(), [
      ArtifactRoleDto.idbloader,
      ArtifactRoleDto.uboot,
    ]);
  });

  test('listTargets scans real local block and USB targets via FFI', () async {
    final flashable = (await core.listTargets()).getOrThrow();

    for (final target in flashable) {
      expect(target.id, isNotEmpty);
      expect(target.name, isNotEmpty);
      expect(target.busType, isNotEmpty);
    }
  });

  test(
    'getConfig and getCacheUsage read state via FFI without mutating disk',
    () async {
      final config = core.getConfig().getOrThrow();
      expect(config.cacheDir, isNotEmpty);
      expect(config.defaultCacheDir, isNotEmpty);
      expect(config.configPath, endsWith('config.toml'));

      final usage = await core.getCacheUsage();
      expect(usage.isSuccess(), isTrue);
    },
  );

  test(
    'every catalog platform and model has EN and ZH localizations',
    () async {
      final groups = core.listDeviceGroups();
      final en = await AppLocalizations.delegate.load(const Locale('en'));
      final zh = await AppLocalizations.delegate.load(const Locale('zh'));

      for (final group in groups) {
        expect(en.devicePlatformLabel(group.soc), isNot(group.soc));
        expect(zh.devicePlatformLabel(group.soc), isNot(group.soc));
        for (final model in group.devices) {
          expect(en.deviceModelLabel(model), isNot(model));
          expect(zh.deviceModelLabel(model), isNot(model));
        }
      }

      expect(en.devicePlatformLabel('rockchip'), 'Rockchip');
      expect(zh.devicePlatformLabel('rockchip'), '瑞芯微');
      expect(
        en.deviceModelLabel('other-rockchip-devices'),
        'Other Rockchip Devices',
      );
      expect(zh.deviceModelLabel('other-rockchip-devices'), '其他瑞芯微设备');
    },
  );

  group('flash over real FFI', () {
    const dummyBlockTarget = TargetDeviceDto(
      id: '/dev/null',
      name: 'Null Target',
      description: '/dev/null',
      sizeBytes: null,
      busType: 'USB',
      kind: TargetKindDto.block,
      mountpoints: [],
    );

    const dummyRockusbTarget = TargetDeviceDto(
      id: '/dev/bus/usb/001/005',
      name: 'RockUSB Target',
      description: 'RockUSB · /dev/bus/usb/001/005',
      sizeBytes: null,
      busType: 'USB',
      kind: TargetKindDto.rockusb,
      mountpoints: [],
    );

    test(
      'validates packages, archive structure, and role files over FFI',
      () async {
        final tempDir = Directory.systemTemp.createTempSync(
          'deepin-ports-frb-validate-',
        );
        addTearDown(() {
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        });

        final diskTar = File('${tempDir.path}/disk.tar')
          ..writeAsBytesSync(_buildTar({'disk.img': utf8.encode('disk')}));
        final corruptTar = File('${tempDir.path}/corrupt.tar')
          ..writeAsBytesSync(List<int>.filled(1024, 0xAA));
        final rawImg = File('${tempDir.path}/raw.img')
          ..writeAsBytesSync(utf8.encode('raw'));
        final invalidIso = File('${tempDir.path}/image.iso')
          ..writeAsBytesSync(utf8.encode('not an iso'));
        final validIso = File('${tempDir.path}/valid.iso')
          ..writeAsBytesSync([
            ...List<int>.filled(0x8000, 0),
            0x01,
            ...ascii.encode('CD001'),
          ]);
        final validBoot = File('${tempDir.path}/my-boot.ext4')
          ..writeAsBytesSync([...List<int>.filled(0x438, 0), 0x53, 0xEF]);
        final emptyBin = File('${tempDir.path}/spl.bin')
          ..writeAsBytesSync(const []);

        expect(
          (await core.checkPackageFile(
            diskTar.path,
            via: FlashViaDto.ddWhole,
          )).getOrThrow(),
          FileCheckDto.valid,
        );
        expect(
          (await core.checkPackageFile(
            diskTar.path,
            via: FlashViaDto.ddBootRoot,
          )).getOrThrow(),
          FileCheckDto.valid,
        );
        expect(
          (await core.checkPackageFile(
            corruptTar.path,
            via: FlashViaDto.ddWhole,
          )).getOrThrow(),
          FileCheckDto.invalidContent,
        );
        expect(
          (await core.checkPackageFile(
            rawImg.path,
            via: FlashViaDto.ddWhole,
          )).getOrThrow(),
          FileCheckDto.unsupportedFormat,
        );
        expect(
          (await core.checkPackageFile(
            invalidIso.path,
            via: FlashViaDto.isoWrite,
          )).getOrThrow(),
          FileCheckDto.invalidContent,
        );
        expect(
          (await core.checkPackageFile(
            validIso.path,
            via: FlashViaDto.isoWrite,
          )).getOrThrow(),
          FileCheckDto.valid,
        );

        expect(
          (await core.checkRoleFile(
            validBoot.path,
            role: ArtifactRoleDto.boot,
          )).getOrThrow(),
          FileCheckDto.valid,
        );
        expect(
          (await core.checkRoleFile(
            '${tempDir.path}/u-boot.bin',
            role: ArtifactRoleDto.opensbi,
          )).getOrThrow(),
          FileCheckDto.unsupportedFormat,
        );
        expect(
          (await core.checkRoleFile(
            '${tempDir.path}/missing.ext4',
            role: ArtifactRoleDto.root,
          )).getOrThrow(),
          FileCheckDto.unreadable,
        );
        expect(
          (await core.checkRoleFile(
            emptyBin.path,
            role: ArtifactRoleDto.loader,
          )).getOrThrow(),
          FileCheckDto.empty,
        );
      },
    );

    test('fails with FlashError when custom image files are missing required role', () async {
      final tempDir = Directory.systemTemp.createTempSync(
        'deepin-ports-frb-custom-',
      );
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final validBoot = File('${tempDir.path}/boot.ext4')
        ..writeAsBytesSync([...List<int>.filled(0x438, 0), 0x53, 0xEF]);
      final groups = core.listDeviceGroups();
      final eic7700 = groups.firstWhere((g) => g.soc == 'eic7700');
      final selected = SelectedDevice(
        group: eic7700,
        model: eic7700.devices.first,
        flashVia: 'dd-boot-root',
        customImageFiles: {ArtifactRoleDto.boot: validBoot.path},
      );

      final events = await core
          .flash(device: selected, target: dummyBlockTarget)
          .toList();
      expect(events.last.isError(), isTrue);
      expect(events.last.exceptionOrNull()?.message, contains('root'));
    });

    test('fails with FlashError when local package file does not exist', () async {
      final missingPath =
          '${Directory.systemTemp.path}/nonexistent-deepin-image-${DateTime.now().microsecondsSinceEpoch}.tar.xz';

      final events = await core
          .flash(
            device: await _localJh7110Device(core, missingPath),
            target: dummyBlockTarget,
          )
          .toList();

      expect(events, hasLength(1));
      expect(events.single.isError(), isTrue);
      expect(events.single.exceptionOrNull(), isA<FlashError>());
    });

    test('streams preparing, extracting, and verifying over FFI before failing on checksum mismatch', () async {
      final tempDir = Directory.systemTemp.createTempSync(
        'deepin-ports-frb-flash-',
      );
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final tarPath = '${tempDir.path}/image.tar';
      File(tarPath).writeAsBytesSync(
        _buildTar({
          'disk.img': utf8.encode('corrupted-payload'),
          'disk.sha256sum': utf8.encode('${'0' * 64}  disk.img\n'),
        }),
      );

      final events = await core
          .flash(
            device: await _localJh7110Device(core, tarPath),
            target: dummyBlockTarget,
          )
          .toList();

      expect(events.length, greaterThanOrEqualTo(3));
      expect(events.last.isError(), isTrue);
      final err = events.last.exceptionOrNull();
      expect(err, isA<FlashError>());
      expect(err!.message, contains('sha256'));

      final statuses = events
          .take(events.length - 1)
          .map((e) => e.getOrThrow())
          .toList();
      final phases = statuses.map((s) => s.phase).toList();
      expect(phases, contains(FlashPhase.preparing));
      expect(phases, contains(FlashPhase.extracting));
      expect(phases, contains(FlashPhase.verifying));
      for (final status in statuses) {
        expect(status.totalSteps, 5);
      }
    });

    test('fails with FlashError when extras-only method is missing required extra file', () async {
      final groups = core.listDeviceGroups();
      final rockchip = groups.firstWhere((g) => g.soc == 'rockchip');
      final selected = SelectedDevice(
        group: rockchip,
        model: rockchip.devices.first,
        flashVia: 'rk-loader',
      );

      final events = await core
          .flash(device: selected, target: dummyRockusbTarget)
          .toList();

      expect(events.last.isError(), isTrue);
      final err = events.last.exceptionOrNull();
      expect(err, isA<FlashError>());
      expect(err!.message, contains('loader'));
    });

    test('cancelFlash stops an active Rust bridge operation cleanly', () async {
      final tempDir = Directory.systemTemp.createTempSync(
        'deepin-ports-frb-cancel-',
      );
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      // Large enough payload so extraction/verification is still active when cancelled.
      final tarPath = '${tempDir.path}/image.tar';
      final payload = List<int>.filled(32 * 1024 * 1024, 0x2A);
      File(tarPath).writeAsBytesSync(
        _buildTar({
          'disk.img': payload,
          'disk.sha256sum': utf8.encode('${'0' * 64}  disk.img\n'),
        }),
      );

      final events = <AppResult<FlashStatus>>[];
      var cancelCalled = false;
      var cancelReturned = false;
      await for (final event in core.flash(
        device: await _localJh7110Device(core, tarPath),
        target: dummyBlockTarget,
      )) {
        events.add(event);
        if (!cancelCalled) {
          cancelCalled = true;
          cancelReturned = core.cancelFlash();
        }
      }

      expect(cancelReturned, isTrue);
      expect(events, isNotEmpty);
      expect(events.every((e) => e.isSuccess()), isTrue);
      expect(events.last.getOrThrow().phase, FlashPhase.cancelled);
    });
  });
}
