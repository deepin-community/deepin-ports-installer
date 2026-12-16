import 'dart:async';
import 'dart:ui';

import 'package:deepin_ports_installer/app.dart';
import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/core/repository/rust_installer_core.dart';
import 'package:deepin_ports_installer/features/home/widgets/flash_error_dialog.dart';
import 'package:deepin_ports_installer/features/home/widgets/flash_progress_bar.dart';
import 'package:deepin_ports_installer/rust/api/flash.dart';
import 'package:deepin_ports_installer/rust/api/targets.dart';
import 'package:deepin_ports_installer/widgets/app_dialog.dart';
import 'package:flutter/services.dart';
import 'package:flutter_confetti/flutter_confetti.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/mock_rust_api.dart';
import '../../helpers/widget_test_helpers.dart';

void main() {
  setUp(() => initMockRustApi());

  testWidgets('target selection and flash flow show status feedback', (
    tester,
  ) async {
    setDesktopWindowSize(tester);
    final api = initMockRustApi();

    await tester.pumpWidget(
      testProviderScope(child: DeepinPortsInstallerApp()),
    );
    await tester.pumpAndSettle();

    // Tapping Select target before selecting a device prompts user without opening dialog.
    await tester.tap(find.text('Select target'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(AppDialog), findsNothing);
    expect(find.text('Please select a device first.'), findsOneWidget);
    await tester.pumpAndSettle();

    // Tapping Flash! before selecting source prompts user.
    await tester.tap(find.text('Flash!'));
    await tester.pump();
    expect(find.text('Please select a device first.'), findsOneWidget);

    // Pick a device.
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

    // Pick a mock target.
    await tester.tap(find.text('Select target'));
    await tester.pumpAndSettle();
    expect(find.text('Select target device'), findsNothing);
    expect(find.text('Preview mode — mock removable drives'), findsNothing);

    await tester.tap(find.text('Mock USB Drive'));
    await tester.pumpAndSettle();

    expect(find.byType(AppDialog), findsNothing);
    expect(find.text('Mock USB Drive'), findsOneWidget);
    expect(find.byIcon(Icons.usb_rounded), findsOneWidget);

    // Trigger Flash! through RustInstallerCore -> MockRustLibApi.
    await tester.tap(find.text('Flash!'));
    await tester.pumpAndSettle();

    expect(find.byType(FlashProgressBar), findsOneWidget);
    expect(
      find.text('Flashed VisionFive 2 to Mock USB Drive.'),
      findsOneWidget,
    );
    expect(api.flashRequests, hasLength(1));
    expect(api.flashRequests.single.source, 'visionfive-2');
    expect(api.flashRequests.single.target, '/dev/sdb');
    expect(api.flashRequests.single.via, FlashViaDto.ddWhole);
    expect(api.flashRequests.single.skipVerify, isFalse);
  });

  testWidgets(
    'launches confetti cannons on flash success and settles cleanly',
    (tester) async {
      setDesktopWindowSize(tester);
      final controller = StreamController<FlashEventDto>();
      initMockRustApi(onFlash: (_) => controller.stream);
      addTearDown(() {
        if (!controller.isClosed) {
          unawaited(controller.close());
        }
      });

      await tester.pumpWidget(
        testProviderScope(child: DeepinPortsInstallerApp()),
      );
      await tester.pumpAndSettle();

      await selectDefaultDeviceAndTarget(tester);

      await tester.tap(find.text('Flash!'));
      await tester.pump();
      expect(find.byType(Confetti), findsNothing);

      controller.add(
        FlashEventDto(
          phase: FlashPhaseDto.completed,
          doneBytes: BigInt.one,
          totalBytes: BigInt.one,
          stepIndex: 5,
          totalSteps: 5,
        ),
      );
      await controller.close();
      await tester.pump();
      await tester.pump();

      expect(find.byType(Confetti), findsNWidgets(2));
      expect(
        find.text('Flashed VisionFive 2 to Mock USB Drive.'),
        findsOneWidget,
      );

      await tester.pumpAndSettle();
      expect(find.byType(Confetti), findsNothing);
    },
  );

  testWidgets('does not launch confetti when flash fails', (tester) async {
    setDesktopWindowSize(tester);
    final controller = StreamController<FlashEventDto>();
    initMockRustApi(onFlash: (_) => controller.stream);
    addTearDown(() {
      if (!controller.isClosed) {
        unawaited(controller.close());
      }
    });

    await tester.pumpWidget(
      testProviderScope(child: DeepinPortsInstallerApp()),
    );
    await tester.pumpAndSettle();

    await selectDefaultDeviceAndTarget(tester);

    await tester.tap(find.text('Flash!'));
    await tester.pump();

    controller.addError(AnyhowException('Write failed on /dev/sdb'));
    await controller.close();
    await tester.pump();
    await tester.pump();

    expect(find.byType(Confetti), findsNothing);
    expect(find.text('Write failed on /dev/sdb'), findsOneWidget);
  });

  test(
    'RustInstallerCore forwards skipVerify and sectorSize in FlashRequestDto',
    () async {
      final api = initMockRustApi();
      const core = RustInstallerCore();
      final eic7700 = MockRustLibApi.defaultGroups.firstWhere(
        (g) => g.soc == 'eic7700',
      );
      final target = MockRustLibApi.defaultTargets.firstWhere(
        (t) => t.kind == TargetKindDto.block,
      );
      final device = SelectedDevice(
        group: eic7700,
        model: 'eic7700-evb',
        flashVia: 'dd-boot-root',
        sectorSize: 4096,
        verifyFiles: false,
      );

      final statuses =
          (await core.flash(device: device, target: target).toList())
              .map((e) => e.getOrThrow())
              .toList();

      expect(statuses.last.phase.isActive, isFalse);
      expect(api.flashRequests, hasLength(1));
      expect(api.flashRequests.single.skipVerify, isTrue);
      expect(api.flashRequests.single.sectorSize, BigInt.from(4096));
      expect(api.flashRequests.single.via, FlashViaDto.ddBootRoot);
    },
  );

  for (final (locale, expectedMessage) in [
    (const Locale('en'), 'Flashed VisionFive 2 to Mock USB Drive.'),
    (const Locale('zh'), '已将 昉·星光 2 刷写至 Mock USB Drive。'),
  ]) {
    testWidgets(
      'HomePage formats localized completion SnackBar when completed message is empty (${locale.languageCode})',
      (tester) async {
        setDesktopWindowSize(tester);
        final controller = StreamController<FlashEventDto>();
        initMockRustApi(onFlash: (_) => controller.stream);
        addTearDown(() {
          if (!controller.isClosed) {
            unawaited(controller.close());
          }
        });

        await tester.pumpWidget(
          testProviderScope(child: DeepinPortsInstallerApp(locale: locale)),
        );
        await tester.pumpAndSettle();

        final isZh = locale.languageCode == 'zh';
        await selectDefaultDeviceAndTarget(tester, isZh: isZh);

        await tester.tap(find.text(isZh ? '开始刷写' : 'Flash!'));
        await tester.pump();

        controller.add(
          FlashEventDto(
            phase: FlashPhaseDto.completed,
            doneBytes: BigInt.one,
            totalBytes: BigInt.one,
            stepIndex: 4,
            totalSteps: 4,
          ),
        );
        await controller.close();
        await tester.pump();
        await tester.pump();

        expect(find.byType(Confetti), findsNWidgets(2));
        expect(find.text(expectedMessage), findsOneWidget);

        await tester.pumpAndSettle();
      },
    );
  }

  testWidgets(
    'flash button allows cancelling during active flash with confirmation dialog and cancelling state',
    (tester) async {
      setDesktopWindowSize(tester);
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

      await tester.pumpWidget(
        testProviderScope(child: DeepinPortsInstallerApp()),
      );
      await tester.pumpAndSettle();

      await selectDefaultDeviceAndTarget(tester);

      await tester.tap(find.text('Flash!'));
      await tester.pump();

      controller.add(
        FlashEventDto(
          phase: FlashPhaseDto.writing,
          doneBytes: BigInt.from(40),
          totalBytes: BigInt.from(100),
          stepIndex: 2,
          totalSteps: 3,
        ),
      );
      await tester.pump();

      expect(find.text('Flashing...'), findsOneWidget);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);

      await mouse.moveTo(tester.getCenter(find.text('Flashing...')));
      await tester.pump();
      expect(find.text('Cancel'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(AppDialog), findsOneWidget);
      expect(find.text('Cancel flashing?'), findsOneWidget);

      await tester.tap(find.text('Keep flashing'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(AppDialog), findsNothing);
      expect(api.cancelFlashCalls, 0);

      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Stop flashing'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(api.cancelFlashCalls, 1);
      expect(find.text('Cancelling...'), findsOneWidget);
      final cancellingBtnFinder = find.ancestor(
        of: find.text('Cancelling...'),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      );
      expect(
        tester.widget<ButtonStyleButton>(cancellingBtnFinder).onPressed,
        isNull,
      );

      controller.add(
        FlashEventDto(
          phase: FlashPhaseDto.cancelled,
          doneBytes: BigInt.from(40),
          totalBytes: BigInt.from(100),
          stepIndex: 2,
          totalSteps: 3,
        ),
      );
      await controller.close();
      await tester.pumpAndSettle();

      expect(find.text('Flash!'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.text('Flashing cancelled.'),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'cancelFlash timeout recovers from Cancelling... to failed and re-enables Flash button',
    (tester) async {
      setDesktopWindowSize(tester);
      final controller = StreamController<FlashEventDto>();
      initMockRustApi(
        onFlash: (_) => controller.stream,
        onCancelFlash: () => true,
      );
      addTearDown(() {
        if (!controller.isClosed) {
          unawaited(controller.close());
        }
      });

      await tester.pumpWidget(
        testProviderScope(child: DeepinPortsInstallerApp()),
      );
      await tester.pumpAndSettle();

      await selectDefaultDeviceAndTarget(tester);

      await tester.tap(find.text('Flash!'));
      await tester.pump();

      controller.add(
        FlashEventDto(
          phase: FlashPhaseDto.writing,
          doneBytes: BigInt.from(40),
          totalBytes: BigInt.from(100),
          stepIndex: 2,
          totalSteps: 3,
        ),
      );
      await tester.pump();

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.text('Flashing...')));
      await tester.pump();

      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Stop flashing'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Cancelling...'), findsOneWidget);

      await tester.pump(const Duration(seconds: 60));
      await tester.pumpAndSettle();

      expect(find.text('Cancelling...'), findsNothing);
      expect(find.text('Flash!'), findsOneWidget);
      final flashBtnFinder = find.ancestor(
        of: find.text('Flash!'),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      );
      expect(
        tester.widget<ButtonStyleButton>(flashBtnFinder).onPressed,
        isNotNull,
      );
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.textContaining('timed out'),
        ),
        findsOneWidget,
      );
    },
  );

  for (final (
        locale,
        flashLabel,
        expectedPhaseLabel,
        expectedCopyLabel,
        expectedCopiedLabel,
      )
      in [
        (const Locale('en'), 'Flash!', 'Failed', 'Copy', 'Copied'),
        (const Locale('zh'), '开始刷写', '刷写失败', '复制', '已复制'),
      ]) {
    testWidgets(
      'clicking failed progress bar opens error details dialog with copy support (${locale.languageCode})',
      (tester) async {
        setDesktopWindowSize(tester);
        const rawError =
            'failed to write image to /dev/sdb\nCaused by:\n    Permission denied (os error 13)';

        String? copiedText;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copiedText = (call.arguments as Map)['text'] as String?;
            }
            return null;
          },
        );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          );
        });

        final controller = StreamController<FlashEventDto>();
        initMockRustApi(onFlash: (_) => controller.stream);
        addTearDown(() {
          if (!controller.isClosed) {
            unawaited(controller.close());
          }
        });

        await tester.pumpWidget(
          testProviderScope(child: DeepinPortsInstallerApp(locale: locale)),
        );
        await tester.pumpAndSettle();

        await selectDefaultDeviceAndTarget(
          tester,
          isZh: locale.languageCode == 'zh',
        );

        await tester.tap(find.text(flashLabel));
        await tester.pump();

        controller.add(
          FlashEventDto(
            phase: FlashPhaseDto.writing,
            doneBytes: BigInt.from(40),
            totalBytes: BigInt.from(100),
            stepIndex: 2,
            totalSteps: 3,
          ),
        );
        await tester.pump();

        controller.addError(AnyhowException(rawError));
        await controller.close();
        await tester.pumpAndSettle();

        expect(find.byType(SnackBar), findsOneWidget);

        // Simulate the SnackBar disappearing after timeout/dismissal.
        ScaffoldMessenger.of(tester.element(find.byType(Scaffold)))
            .hideCurrentSnackBar();
        await tester.pumpAndSettle();
        expect(find.byType(SnackBar), findsNothing);

        final barFinder = find.byType(FlashProgressBar);
        expect(barFinder, findsOneWidget);

        // Hover failed progress bar: shows phase label without extra hint text.
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);
        await mouse.moveTo(tester.getCenter(barFinder));
        await tester.pumpAndSettle();
        expect(find.text(expectedPhaseLabel), findsOneWidget);

        // Click progress bar to open simplified error details dialog.
        await tester.tap(barFinder);
        await tester.pumpAndSettle();

        expect(find.byType(AppDialog), findsOneWidget);
        expect(find.byType(FlashErrorDialogContent), findsOneWidget);
        expect(find.text(rawError), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(FlashErrorDialogContent),
            matching: find.byIcon(Icons.error_rounded),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byType(FlashErrorDialogContent),
            matching: find.text('2/3'),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byType(FlashErrorDialogContent),
            matching: find.byType(FilledButton),
          ),
          findsNothing,
        );

        // Copy raw error text and verify transient copied feedback resets cleanly.
        await tester.tap(find.text(expectedCopyLabel));
        await tester.pump();
        expect(copiedText, rawError);
        expect(find.text(expectedCopiedLabel), findsOneWidget);

        await tester.pump(const Duration(seconds: 2));
        expect(find.text(expectedCopyLabel), findsOneWidget);

        // Dismiss dialog via barrier tap.
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
        expect(find.byType(AppDialog), findsNothing);
      },
    );
  }

  testWidgets(
    'flashing a mounted target requires confirmation before starting',
    (tester) async {
      setDesktopWindowSize(tester);
      final api = initMockRustApi(
        onListTargets: () async => [
          mockTarget(
            id: '/dev/sdb',
            name: 'Mock USB Drive',
            description: '/dev/sdb',
            sizeBytes: 32000000000,
            busType: 'USB',
            mountpoints: const ['/media/leo/USB'],
          ),
        ],
      );

      await tester.pumpWidget(
        testProviderScope(child: DeepinPortsInstallerApp()),
      );
      await tester.pumpAndSettle();

      await selectDefaultDeviceAndTarget(tester);

      // Cancel in confirmation dialog -> does not start flash.
      await tester.tap(find.text('Flash!'));
      await tester.pumpAndSettle();
      expect(find.byType(AppDialog), findsOneWidget);
      expect(find.text('Target drive is mounted'), findsOneWidget);
      expect(find.textContaining('/media/leo/USB'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(AppDialog), findsNothing);
      expect(api.flashRequests, isEmpty);

      // Confirm unmount & flash -> starts flash.
      await tester.tap(find.text('Flash!'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unmount & flash'));
      await tester.pumpAndSettle();

      expect(api.flashRequests, hasLength(1));
      expect(api.flashRequests.single.target, '/dev/sdb');
    },
  );
}
