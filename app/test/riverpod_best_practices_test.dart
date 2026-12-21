import 'dart:async';

import 'package:deepin_ports_installer/core/error/app_error.dart';
import 'package:deepin_ports_installer/core/models/cache.dart';
import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/core/models/flash_state.dart';
import 'package:deepin_ports_installer/core/state/installer_providers.dart';
import 'package:deepin_ports_installer/features/settings/widgets/cache_settings_pane.dart';
import 'package:deepin_ports_installer/l10n/app_localizations.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/rust/api/flash.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:result_dart/result_dart.dart';

import 'helpers/mock_rust_api.dart';
import 'helpers/widget_test_helpers.dart';

void main() {
  setUp(() => initMockRustApi());

  test('AppProviderObserver logs CatalogError, TargetScanError, and CacheError on failure', () async {
    initMockRustApi(
      onListDeviceGroups: () async => throw AnyhowException('catalog boom'),
      onListTargets: () async => throw AnyhowException('targets boom'),
      onGetCacheInfo: () async => throw AnyhowException('cache boom'),
    );

    final previousLevel = Logger.root.level;
    Logger.root.level = Level.WARNING;
    final records = <LogRecord>[];
    final sub = Logger.root.onRecord.listen(records.add);
    addTearDown(() async {
      await sub.cancel();
      Logger.root.level = previousLevel;
    });

    final container = ProviderContainer.test(
      retry: noProviderRetry,
      observers: const [AppProviderObserver()],
    );

    await expectLater(
      container.read(deviceGroupsProvider.future),
      throwsA(isA<CatalogError>()),
    );
    await expectLater(
      container.read(targetsProvider.future),
      throwsA(isA<TargetScanError>()),
    );
    await expectLater(
      container.read(cacheInfoProvider.future),
      throwsA(isA<CacheError>()),
    );

    expect(records.map((r) => r.message), [
      '[CatalogError] catalog boom',
      '[TargetScanError] targets boom',
      '[CacheError] cache boom',
    ]);
  });

  test(
    'deviceGroupsProvider auto-disposes on failure and keeps alive on success',
    () async {
      var calls = 0;
      initMockRustApi(
        onListDeviceGroups: () async {
          calls++;
          if (calls == 1) {
            throw AnyhowException('temporary error');
          }
          return MockRustLibApi.defaultGroups;
        },
      );

      final container = ProviderContainer.test(
        retry: noProviderRetry,
        observers: const [AppProviderObserver()],
      );

      // First listen fails -> auto-disposes once listener closes.
      final firstSub = container.listen(deviceGroupsProvider, (_, _) {});
      await expectLater(
        container.read(deviceGroupsProvider.future),
        throwsA(isA<CatalogError>()),
      );
      firstSub.close();
      await container.pump();

      // Second listen retries automatically and succeeds, then stays alive.
      final secondSub = container.listen(deviceGroupsProvider, (_, _) {});
      final groups = await container.read(deviceGroupsProvider.future);
      expect(groups, hasLength(MockRustLibApi.defaultGroups.length));
      secondSub.close();
      await container.pump();

      // Third read after all listeners closed reuses cached value without refetching.
      final cachedGroups = await container.read(deviceGroupsProvider.future);
      expect(cachedGroups, hasLength(MockRustLibApi.defaultGroups.length));
      expect(calls, 2);
    },
  );

  test('deviceImagesProvider auto-disposes when listeners leave', () async {
    var calls = 0;
    initMockRustApi(
      onListImages: (arch, soc) async {
        calls++;
        return [
          mockImage(
            variant: '25-crimson-preview',
            sizeBytes: 1024,
            date: '20250603-113217',
          ),
        ];
      },
    );

    final container = ProviderContainer.test(
      retry: noProviderRetry,
      observers: const [AppProviderObserver()],
    );

    final provider = deviceImagesProvider(
      arch: DeviceArchDto.riscv,
      soc: 'jh7110',
    );
    final sub1 = container.listen(provider, (_, _) {});
    await container.read(provider.future);
    expect(calls, 1);
    sub1.close();
    await container.pump();

    final sub2 = container.listen(provider, (_, _) {});
    await container.read(provider.future);
    expect(calls, 2);
    sub2.close();
  });

  test('CacheInfoNotifier safely completes setCacheDir and clearCache after container dispose', () async {
    final setCompleter = Completer<CacheInfoDto>();
    final clearCompleter = Completer<CacheClearResultDto>();
    initMockRustApi(
      onSetCacheDir: (_) => setCompleter.future,
      onClearCache: () => clearCompleter.future,
    );

    final container1 = ProviderContainer.test(
      retry: noProviderRetry,
      observers: const [AppProviderObserver()],
    );
    await container1.read(cacheInfoProvider.future);
    final setFuture = container1
        .read(cacheInfoProvider.notifier)
        .setCacheDir('/tmp/new-cache');
    container1.dispose();
    setCompleter.complete(
      CacheInfoDto(
        cacheDir: '/tmp/new-cache',
        defaultCacheDir: MockRustLibApi.defaultCacheInfo.defaultCacheDir,
        configPath: MockRustLibApi.defaultCacheInfo.configPath,
        isCustom: true,
        sizeBytes: BigInt.zero,
        fileCount: BigInt.zero,
      ),
    );
    final setResult = await setFuture;
    expect(setResult.isSuccess(), isTrue);

    final container2 = ProviderContainer.test(
      retry: noProviderRetry,
      observers: const [AppProviderObserver()],
    );
    await container2.read(cacheInfoProvider.future);
    final clearFuture = container2
        .read(cacheInfoProvider.notifier)
        .clearCache();
    container2.dispose();
    clearCompleter.complete(
      CacheClearResultDto(
        freedBytes: BigInt.from(100),
        removedFiles: BigInt.one,
      ),
    );
    final clearResult = await clearFuture;
    expect(clearResult.isSuccess(), isTrue);
  });

  test('FlashNotifier sets preparing state immediately before first event and completes with Failure on dispose', () async {
    final controller = StreamController<FlashEventDto>();
    final api = initMockRustApi(
      onFlash: (_) => controller.stream,
      onCancelFlash: () => true,
    );
    addTearDown(() {
      if (!controller.isClosed) {
        unawaited(controller.close());
      }
    });

    final container = ProviderContainer.test(
      retry: noProviderRetry,
      observers: const [AppProviderObserver()],
    );
    final group = MockRustLibApi.defaultGroups.first;
    container
        .read(selectionProvider.notifier)
        .selectDevice(SelectedDevice(group: group, model: group.devices.first));
    container
        .read(selectionProvider.notifier)
        .selectTarget(MockRustLibApi.defaultTargets.first);

    final flashFuture = container.read(flashProvider.notifier).startFlash();
    final immediateStatus = container.read(flashProvider);
    expect(immediateStatus, isNotNull);
    expect(immediateStatus!.phase, FlashPhase.preparing);
    expect(immediateStatus.phase.isActive, isTrue);

    container.dispose();
    final result = await flashFuture;
    expect(api.cancelFlashCalls, 1);
    expect(result.isError(), isTrue);
    expect(result.exceptionOrNull(), isA<FlashError>());
  });

  test(
    'FlashNotifier reactively resets terminal status when selection changes',
    () async {
      final container = ProviderContainer.test(
        retry: noProviderRetry,
        observers: const [AppProviderObserver()],
      );
      final group = MockRustLibApi.defaultGroups.first;
      final selection = container.read(selectionProvider.notifier);

      selection.selectDevice(
        SelectedDevice(group: group, model: group.devices.first),
      );
      selection.selectTarget(MockRustLibApi.defaultTargets.first);

      final result = await container.read(flashProvider.notifier).startFlash();
      expect(result.isSuccess(), isTrue);
      expect(container.read(flashProvider)?.phase, FlashPhase.completed);

      selection.selectTarget(MockRustLibApi.defaultTargets[1]);
      expect(container.read(flashProvider), isNull);
    },
  );

  test('SelectionState and FlashStatus implement value equality', () {
    final group = MockRustLibApi.defaultGroups.first;
    final device = SelectedDevice(group: group, model: group.devices.first);
    final target = MockRustLibApi.defaultTargets.first;

    final s1 = SelectionState(selectedDevice: device, selectedTarget: target);
    final s2 = SelectionState(selectedDevice: device, selectedTarget: target);
    expect(s1, equals(s2));
    expect(s1.hashCode, equals(s2.hashCode));

    const f1 = FlashStatus(
      phase: FlashPhase.writing,
      progress: 0.5,
      stepIndex: 2,
      totalSteps: 4,
      message: 'msg',
    );
    const f2 = FlashStatus(
      phase: FlashPhase.writing,
      progress: 0.5,
      stepIndex: 2,
      totalSteps: 4,
      message: 'msg',
    );
    const f3 = FlashStatus(
      phase: FlashPhase.writing,
      progress: 0.6,
      stepIndex: 2,
      totalSteps: 4,
      message: 'msg',
    );
    expect(f1, equals(f2));
    expect(f1.hashCode, equals(f2.hashCode));
    expect(f1, isNot(equals(f3)));
  });

  testWidgets(
    'DeviceIdentifyContent skips listImages when Local mode or needsImage is false',
    (tester) async {
      setDesktopWindowSize(tester);
      final requestedImages = <(DeviceArchDto, String)>[];
      initMockRustApi(
        onListImages: (arch, soc) async {
          requestedImages.add((arch, soc));
          return [
            mockImage(
              variant: '25-crimson-preview',
              sizeBytes: 1024,
              date: '20250603-113217',
            ),
          ];
        },
      );

      await pumpDeviceIdentifyContent(
        tester,
        filePicker: ({
          String? dialogTitle,
          required List<String> allowedExtensions,
        }) async => const Success(FilePicked('/tmp/local.img')),
      );
      await tester.pumpAndSettle();

      // Selecting rockchip first calls listImages once for (arm64, rockchip).
      await tester.enterText(find.byType(TextField), 'radxa-rock-5');
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('Radxa ROCK 5'),
        ),
      );
      await tester.pumpAndSettle();
      expect(requestedImages, [(DeviceArchDto.arm64, 'rockchip')]);

      // Switch to rk-loader (needsImage = false) and pick another device? Instead,
      // verify toggling Local and switching to another SoC while Local is selected
      // or choosing rk-loader before switching back does not trigger extra calls.
      await tester.tap(find.text('Local'));
      await tester.pumpAndSettle();
      expect(requestedImages, [(DeviceArchDto.arm64, 'rockchip')]);

      // Switch to rk-loader (needsImage = false) -> no additional listImages calls.
      await tester.ensureVisible(find.text('RockUSB SPL Loader'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('RockUSB SPL Loader'));
      await tester.pumpAndSettle();
      expect(requestedImages, [(DeviceArchDto.arm64, 'rockchip')]);
    },
  );

  testWidgets(
    'CacheSettingsPane does not rebuild on flash progress ticks while active',
    (tester) async {
      setDesktopWindowSize(tester);
      final controller = StreamController<FlashEventDto>();
      initMockRustApi(onFlash: (_) => controller.stream);
      addTearDown(() {
        if (!controller.isClosed) {
          unawaited(controller.close());
        }
      });

      var cacheConsumerBuilds = 0;
      final container = ProviderContainer.test(
        retry: noProviderRetry,
        observers: const [AppProviderObserver()],
      );

      final group = MockRustLibApi.defaultGroups.first;
      container
          .read(selectionProvider.notifier)
          .selectDevice(
            SelectedDevice(group: group, model: group.devices.first),
          );
      container
          .read(selectionProvider.notifier)
          .selectTarget(MockRustLibApi.defaultTargets.first);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: buildAppTheme(),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  ref.watch(
                    flashProvider.select((s) => s?.phase.isActive ?? false),
                  );
                  cacheConsumerBuilds++;
                  return const CacheSettingsPane();
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final buildsBeforeFlash = cacheConsumerBuilds;

      unawaited(container.read(flashProvider.notifier).startFlash());
      await tester.pump();
      expect(cacheConsumerBuilds, buildsBeforeFlash + 1);

      // Emit multiple active progress ticks -> isActive stays true, so no rebuild!
      for (var i = 1; i <= 5; i++) {
        controller.add(
          FlashEventDto(
            phase: FlashPhaseDto.writing,
            doneBytes: BigInt.from(i * 10),
            totalBytes: BigInt.from(100),
            stepIndex: 2,
            totalSteps: 3,
          ),
        );
        await tester.pump();
      }
      expect(cacheConsumerBuilds, buildsBeforeFlash + 1);

      controller.add(
        FlashEventDto(
          phase: FlashPhaseDto.completed,
          doneBytes: BigInt.one,
          totalBytes: BigInt.one,
          stepIndex: 3,
          totalSteps: 3,
        ),
      );
      await controller.close();
      await tester.pumpAndSettle();
      expect(cacheConsumerBuilds, buildsBeforeFlash + 2);
    },
  );
}
