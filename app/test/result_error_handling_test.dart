import 'dart:async';

import 'package:deepin_ports_installer/app.dart';
import 'package:deepin_ports_installer/core/error/app_error.dart';
import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/core/models/flash_state.dart';
import 'package:deepin_ports_installer/core/state/installer_providers.dart';
import 'package:deepin_ports_installer/features/device_identify/device_identify_content.dart';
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
  void setDesktopWindowSize(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 480);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  group('AppError and guard helpers', () {
    test(
      'guardSync captures thrown objects and preserves existing AppError',
      () {
        final ok = guardSync(() => 42);
        expect(ok.getOrNull(), 42);

        final custom = const CatalogError('catalog corrupted');
        final preserved = guardSync<int>(() => throw custom);
        expect(preserved.exceptionOrNull(), same(custom));

        final wrapped = guardSync<int>(
          () => throw StateError('bad state'),
          onError: (err, st) =>
              TargetScanError('scan failed: $err', cause: err, stackTrace: st),
        );
        expect(wrapped.exceptionOrNull(), isA<TargetScanError>());
        expect(wrapped.exceptionOrNull()!.message, contains('bad state'));
      },
    );

    test(
      'guardAsync and guardAsyncResult wrap failures without double-wrapping',
      () async {
        final asyncOk = await guardAsync(() async => 'ready');
        expect(asyncOk.getOrNull(), 'ready');

        final asyncErr = await guardAsync<String>(
          () async => throw Exception('boom'),
          onError: (err, st) => BridgeInitError('init: $err', cause: err),
        );
        expect(asyncErr.exceptionOrNull(), isA<BridgeInitError>());

        final innerFail = await guardAsyncResult<String>(
          () async => const Failure(CatalogError('missing index')),
        );
        expect(
          innerFail.exceptionOrNull(),
          const CatalogError('missing index'),
        );

        final thrownInResult = await guardAsyncResult<String>(
          () async => throw 'raw error',
        );
        expect(thrownInResult.exceptionOrNull(), isA<UnexpectedError>());
        expect(thrownInResult.exceptionOrNull()!.message, 'raw error');
      },
    );

    test(
      'guardResultStream and toResultStream convert stream errors to Failure',
      () async {
        final raw = Stream<int>.fromIterable([1, 2]).map((n) {
          if (n == 2) throw StateError('io broken');
          return n;
        });
        final results = await raw
            .toResultStream(
              onError: (err, st) => FlashError('stream: $err', cause: err),
            )
            .toList();

        expect(results, hasLength(2));
        expect(results[0].getOrNull(), 1);
        expect(results[1].exceptionOrNull(), isA<FlashError>());

        final guarded = await guardResultStream<int>(
          Stream<AppResult<int>>.error('unexpected stream abort'),
          onError: (err, st) => FlashError('$err', cause: err, stackTrace: st),
        ).toList();
        expect(guarded, hasLength(1));
        expect(guarded.single.exceptionOrNull(), isA<FlashError>());
        expect(
          guarded.single.exceptionOrNull()!.message,
          'unexpected stream abort',
        );
      },
    );
  });

  group('FlashNotifier & SelectionNotifier Result error handling', () {
    test(
      'returns Failure when preconditions are missing or flash fails',
      () async {
        const groups = MockRustLibApi.defaultGroups;
        final targets = MockRustLibApi.defaultTargets;
        late Stream<FlashEventDto> nextFlashStream;
        initMockRustApi(onFlash: (_) => nextFlashStream);

        final container = ProviderContainer.test(
          retry: noProviderRetry,
          observers: const [AppProviderObserver()],
        );

        final selection = container.read(selectionProvider.notifier);
        final flash = container.read(flashProvider.notifier);

        // Missing device.
        final noDevice = await flash.startFlash();
        expect(noDevice.exceptionOrNull(), isA<FlashError>());
        expect(
          noDevice.exceptionOrNull()!.message,
          'Please select a device first.',
        );

        // Missing target.
        selection.selectDevice(
          SelectedDevice(
            group: groups.first,
            model: groups.first.devices.first,
          ),
        );
        final noTarget = await flash.startFlash();
        expect(noTarget.exceptionOrNull(), isA<FlashError>());
        expect(
          noTarget.exceptionOrNull()!.message,
          'Please select a target drive first.',
        );

        // Stream yields progress then Failure -> preserves step/progress on failed status.
        selection.selectTarget(targets.first);
        nextFlashStream = Stream<FlashEventDto>.fromFutures([
          Future.value(
            FlashEventDto(
              phase: FlashPhaseDto.writing,
              doneBytes: BigInt.from(45),
              totalBytes: BigInt.from(100),
              stepIndex: 3,
              totalSteps: 4,
            ),
          ),
          Future<FlashEventDto>.error(
            AnyhowException('Device disconnected during write'),
          ),
        ]);

        final failedResult = await flash.startFlash();
        expect(failedResult.isError(), isTrue);
        expect(failedResult.exceptionOrNull(), isA<FlashError>());
        expect(
          failedResult.exceptionOrNull()!.message,
          'Device disconnected during write',
        );
        final lastStatus = container.read(flashProvider)!;
        expect(lastStatus.phase, FlashPhase.failed);
        expect(lastStatus.progress, 0.45);
        expect(lastStatus.stepIndex, 3);
        expect(lastStatus.totalSteps, 4);
        expect(lastStatus.message, 'Device disconnected during write');

        // Empty stream returns explicit Failure instead of null and sets failed state.
        nextFlashStream = const Stream<FlashEventDto>.empty();
        final emptyResult = await flash.startFlash();
        expect(emptyResult.exceptionOrNull(), isA<FlashError>());
        final emptyStatus = container.read(flashProvider)!;
        expect(emptyStatus.phase, FlashPhase.failed);
        expect(emptyStatus.message, isNotEmpty);

        // Premature stream close while still active transitions to failed.
        nextFlashStream = Stream<FlashEventDto>.fromIterable([
          FlashEventDto(
            phase: FlashPhaseDto.writing,
            doneBytes: BigInt.from(6),
            totalBytes: BigInt.from(10),
            stepIndex: 2,
            totalSteps: 3,
          ),
        ]);
        final prematureResult = await flash.startFlash();
        expect(prematureResult.exceptionOrNull(), isA<FlashError>());
        final prematureStatus = container.read(flashProvider)!;
        expect(prematureStatus.phase, FlashPhase.failed);
        expect(prematureStatus.progress, 0.6);
        expect(prematureStatus.stepIndex, 2);
        expect(prematureStatus.totalSteps, 3);
      },
    );

    test('logs runtime failures at Result boundary while ignoring UI preconditions', () async {
      const groups = MockRustLibApi.defaultGroups;
      final targets = MockRustLibApi.defaultTargets;
      late Stream<FlashEventDto> nextFlashStream;
      initMockRustApi(onFlash: (_) => nextFlashStream);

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
      final selection = container.read(selectionProvider.notifier);
      final flash = container.read(flashProvider.notifier);

      // Precondition rejection should not emit an error log.
      await flash.startFlash();
      await Future<void>.delayed(Duration.zero);
      expect(records, isEmpty);

      selection.selectDevice(
        SelectedDevice(group: groups.first, model: groups.first.devices.first),
      );
      selection.selectTarget(targets.first);

      // Stream error -> logged once at Result boundary.
      nextFlashStream = Stream<FlashEventDto>.error(
        AnyhowException('USB cable unplugged'),
      );
      await flash.startFlash();
      await Future<void>.delayed(Duration.zero);

      // Premature stream close -> also logged at Result boundary.
      nextFlashStream = Stream<FlashEventDto>.fromIterable([
        FlashEventDto(
          phase: FlashPhaseDto.writing,
          doneBytes: BigInt.from(1),
          totalBytes: BigInt.from(2),
          stepIndex: 1,
          totalSteps: 2,
        ),
      ]);
      await flash.startFlash();
      await Future<void>.delayed(Duration.zero);

      expect(records, hasLength(2));
      expect(records[0].loggerName, 'app.error');
      expect(records[0].level, Level.SEVERE);
      expect(records[0].message, '[FlashError] USB cable unplugged');
      expect(records[1].loggerName, 'app.error');
      expect(records[1].level, Level.SEVERE);
      expect(
        records[1].message,
        '[FlashError] Flash operation ended unexpectedly.',
      );
    });

    test('cancelFlash transitions through cancelling to cancelled without logging errors', () async {
      const groups = MockRustLibApi.defaultGroups;
      final targets = MockRustLibApi.defaultTargets;
      final controller = StreamController<FlashEventDto>();
      final api = initMockRustApi(
        onFlash: (_) => controller.stream,
        onCancelFlash: () {
          controller.add(
            FlashEventDto(
              phase: FlashPhaseDto.cancelled,
              doneBytes: BigInt.from(25),
              totalBytes: BigInt.from(100),
              stepIndex: 2,
              totalSteps: 3,
            ),
          );
          unawaited(controller.close());
          return true;
        },
      );
      addTearDown(() {
        if (!controller.isClosed) {
          unawaited(controller.close());
        }
      });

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
      final selection = container.read(selectionProvider.notifier);
      final flash = container.read(flashProvider.notifier);

      selection.selectDevice(
        SelectedDevice(group: groups.first, model: groups.first.devices.first),
      );
      selection.selectTarget(targets.first);

      final flashFuture = flash.startFlash();
      controller.add(
        FlashEventDto(
          phase: FlashPhaseDto.downloading,
          doneBytes: BigInt.from(25),
          totalBytes: BigInt.from(100),
          stepIndex: 2,
          totalSteps: 3,
        ),
      );
      await Future<void>.delayed(Duration.zero);

      await flash.cancelFlash();
      final result = await flashFuture;

      expect(api.cancelFlashCalls, 1);
      expect(result.isSuccess(), isTrue);
      expect(result.getOrThrow().phase, FlashPhase.cancelled);
      expect(container.read(flashProvider)?.phase, FlashPhase.cancelled);
      expect(records, isEmpty);
    });

    test('cancelFlash timeout transitions to failed, detaches stream, and allows retrying', () async {
      const groups = MockRustLibApi.defaultGroups;
      final targets = MockRustLibApi.defaultTargets;
      final stalledController = StreamController<FlashEventDto>();
      final retryController = StreamController<FlashEventDto>();
      var flashCalls = 0;
      final api = initMockRustApi(
        onFlash: (_) {
          flashCalls++;
          return flashCalls == 1
              ? stalledController.stream
              : retryController.stream;
        },
        onCancelFlash: () => true,
      );
      addTearDown(() {
        if (!stalledController.isClosed) {
          unawaited(stalledController.close());
        }
        if (!retryController.isClosed) {
          unawaited(retryController.close());
        }
      });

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
      final selection = container.read(selectionProvider.notifier);
      final flash = container.read(flashProvider.notifier);

      selection.selectDevice(
        SelectedDevice(group: groups.first, model: groups.first.devices.first),
      );
      selection.selectTarget(targets.first);

      final firstFuture = flash.startFlash();
      stalledController.add(
        FlashEventDto(
          phase: FlashPhaseDto.writing,
          doneBytes: BigInt.from(25),
          totalBytes: BigInt.from(100),
          stepIndex: 2,
          totalSteps: 3,
        ),
      );
      await Future<void>.delayed(Duration.zero);

      await flash.cancelFlash(timeout: const Duration(milliseconds: 20));
      final firstResult = await firstFuture;

      expect(api.cancelFlashCalls, 1);
      expect(container.read(flashProvider)?.phase.isActive ?? false, isFalse);
      expect(stalledController.hasListener, isFalse);
      expect(container.read(flashProvider)?.phase, FlashPhase.failed);
      expect(firstResult.isError(), isTrue);
      expect(records, hasLength(1));
      expect(records.single.message, contains('timed out'));

      final retryFuture = flash.startFlash();
      retryController.add(
        FlashEventDto(
          phase: FlashPhaseDto.completed,
          doneBytes: BigInt.from(1),
          totalBytes: BigInt.from(1),
          stepIndex: 1,
          totalSteps: 1,
        ),
      );
      await retryController.close();
      final retryResult = await retryFuture;

      expect(retryResult.isSuccess(), isTrue);
      expect(retryResult.getOrThrow().phase, FlashPhase.completed);
    });
  });

  group('UI Result error handling', () {
    testWidgets(
      'DeviceBrowserPane displays CatalogError and recovers on Retry',
      (tester) async {
        setDesktopWindowSize(tester);
        var attempts = 0;
        initMockRustApi(
          onListDeviceGroups: () async {
            attempts++;
            if (attempts == 1) {
              throw AnyhowException('devices.toml unreadable');
            }
            return MockRustLibApi.defaultGroups;
          },
        );

        await tester.pumpWidget(
          testProviderScope(
            child: MaterialApp(
              theme: buildAppTheme(),
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: SizedBox(
                  width: 672,
                  height: 384,
                  child: DeviceIdentifyContent(onConfirm: (_) {}),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Failed to load devices: devices.toml unreadable'),
          findsOneWidget,
        );

        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(find.text('VisionFive 2'), findsOneWidget);
        expect(attempts, 2);
      },
    );

    testWidgets(
      'DeviceIdentifyContent surfaces FilePickError and ignores FilePickCancelled',
      (tester) async {
        setDesktopWindowSize(tester);
        final outcomes = <AppResult<FilePickOutcome>>[
          const Success(FilePickCancelled()),
          const Failure(FilePickError('Portal service unavailable')),
        ];

        await tester.pumpWidget(
          testProviderScope(
            overrides: [
              filePickerProvider.overrideWithValue(({
                String? dialogTitle,
                required List<String> allowedExtensions,
              }) async {
                return outcomes.removeAt(0);
              }),
            ],
            child: MaterialApp(
              theme: buildAppTheme(),
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: SizedBox(
                  width: 672,
                  height: 384,
                  child: DeviceIdentifyContent(onConfirm: (_) {}),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('VisionFive 2'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Local'));
        await tester.pumpAndSettle();

        // First tap: cancelled -> no error, still placeholder.
        await tester.tap(find.text('Select local image...'));
        await tester.pumpAndSettle();
        expect(find.text('Select local image...'), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);

        // Second tap: Failure(FilePickError) -> shows SnackBar message.
        await tester.tap(find.text('Select local image...'));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(SnackBar),
            matching: find.text('Portal service unavailable'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('HomePage shows SnackBar when flash stream yields Failure', (
      tester,
    ) async {
      setDesktopWindowSize(tester);
      initMockRustApi(
        onFlash: (_) => Stream<FlashEventDto>.fromFutures([
          Future.value(
            FlashEventDto(
              phase: FlashPhaseDto.preparing,
              doneBytes: BigInt.from(1),
              totalBytes: BigInt.from(10),
              stepIndex: 1,
              totalSteps: 3,
            ),
          ),
          Future<FlashEventDto>.error(
            AnyhowException('Permission denied writing /dev/sdb'),
          ),
        ]),
      );

      await tester.pumpWidget(
        testProviderScope(child: DeepinPortsInstallerApp()),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Select device'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('VisionFive 2'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
      await tester.pumpAndSettle();
      expect(find.text('VisionFive 2'), findsOneWidget);

      await tester.tap(find.text('Select target'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mock USB Drive'));
      await tester.pumpAndSettle();
      expect(find.text('Mock USB Drive'), findsOneWidget);

      await tester.tap(find.text('Flash!'));
      await tester.pump();
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(DeepinPortsInstallerApp)),
      );
      expect(container.read(flashProvider)?.phase, FlashPhase.failed);
      expect(
        container.read(flashProvider)?.message,
        'Permission denied writing /dev/sdb',
      );
      expect(find.byType(SnackBar), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.text('Permission denied writing /dev/sdb'),
        ),
        findsOneWidget,
      );
    });
  });
}
