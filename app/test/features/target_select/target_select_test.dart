import 'dart:async';

import 'package:deepin_ports_installer/app.dart';
import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/core/models/target.dart';
import 'package:deepin_ports_installer/core/state/installer_providers.dart';
import 'package:deepin_ports_installer/widgets/app_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/mock_rust_api.dart';
import '../../helpers/widget_test_helpers.dart';

void main() {
  setUp(() => initMockRustApi());

  testWidgets(
    'Step 2 filters targets by Step 1 flash method and clears incompatible targets',
    (tester) async {
      setDesktopWindowSize(tester);

      await tester.pumpWidget(
        testProviderScope(child: DeepinPortsInstallerApp()),
      );
      await tester.pumpAndSettle();

      // 1. Select visionfive-2 (dd-whole -> block): only block targets are visible.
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

      await tester.tap(find.text('Select target'));
      await tester.pumpAndSettle();
      expect(find.text('Mock USB Drive'), findsOneWidget);
      expect(find.text('Mock SD Card'), findsOneWidget);
      expect(find.text('Mock Fastboot Device'), findsNothing);
      expect(find.text('Mock RockUSB Device'), findsNothing);

      await tester.tap(find.text('Mock USB Drive'));
      await tester.pumpAndSettle();
      expect(find.byType(AppDialog), findsNothing);
      expect(find.text('Mock USB Drive'), findsOneWidget);

      // 2. Switch Step 1 to radxa-rock-5 (rk-root -> rockusb): previous block target is cleared.
      await tester.tap(find.text('VisionFive 2'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'radxa-rock-5');
      await tester.pumpAndSettle();
      expect(find.text('Rockchip'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('Radxa ROCK 5'),
        ),
      );
      await tester.pumpAndSettle();
      final confirmFinder = find.widgetWithText(FilledButton, 'Confirm');
      await tester.ensureVisible(confirmFinder);
      await tester.pumpAndSettle();
      await tester.tap(confirmFinder);
      await tester.pumpAndSettle();

      expect(find.text('Mock USB Drive'), findsNothing);
      expect(find.text('Select target'), findsOneWidget);

      await tester.tap(find.text('Select target'));
      await tester.pumpAndSettle();
      expect(find.text('Mock RockUSB Device'), findsOneWidget);
      expect(find.text('Mock USB Drive'), findsNothing);
      expect(find.text('Mock SD Card'), findsNothing);
      expect(find.text('Mock Fastboot Device'), findsNothing);

      await tester.tap(find.text('Mock RockUSB Device'));
      await tester.pumpAndSettle();
      expect(find.byType(AppDialog), findsNothing);
      expect(find.text('Mock RockUSB Device'), findsOneWidget);

      // 3. Switch Step 1 to eic7700-sbc with Fastboot (fastboot): shows only Fastboot target.
      await tester.tap(find.text('Radxa ROCK 5'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'eic7700-sbc');
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('EIC7700 SBC'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fastboot'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(confirmFinder);
      await tester.pumpAndSettle();
      await tester.tap(confirmFinder);
      await tester.pumpAndSettle();

      expect(find.text('Select target'), findsOneWidget);
      await tester.tap(find.text('Select target'));
      await tester.pumpAndSettle();
      expect(find.text('Mock Fastboot Device'), findsOneWidget);
      expect(find.text('Mock USB Drive'), findsNothing);
      expect(find.text('Mock RockUSB Device'), findsNothing);
    },
  );

  testWidgets(
    'TargetSelectContent shows method-specific prompts when no matching targets exist',
    (tester) async {
      setDesktopWindowSize(tester);

      final blockOnlyTargets = [
        mockTarget(
          id: '/dev/sdb',
          name: 'USB Drive',
          description: '/dev/sdb',
          sizeBytes: 32000000000,
          busType: 'USB',
        ),
      ];
      final th1520 = MockRustLibApi.defaultGroups.firstWhere(
        (g) => g.soc == 'th1520',
      );
      final rockchip = MockRustLibApi.defaultGroups.firstWhere(
        (g) => g.soc == 'rockchip',
      );
      final jh7110 = MockRustLibApi.defaultGroups.firstWhere(
        (g) => g.soc == 'jh7110',
      );

      // Fastboot mode with only block drives connected -> shows Fastboot prompt.
      initMockRustApi(onListTargets: () async => blockOnlyTargets);
      final fastbootContainer = ProviderContainer.test(
        retry: noProviderRetry,
        observers: const [AppProviderObserver()],
      );
      fastbootContainer
          .read(selectionProvider.notifier)
          .selectDevice(
            SelectedDevice(
              group: th1520,
              model: 'licheepi-4a',
              flashVia: 'fastboot-th1520',
            ),
          );
      await pumpTargetSelectContent(tester, container: fastbootContainer);
      await tester.pumpAndSettle();

      expect(find.text('USB Drive'), findsNothing);
      expect(find.text('No Fastboot devices detected.'), findsOneWidget);
      expect(
        find.text(
          'Boot the board into Fastboot mode, connect via USB, then click Refresh.',
        ),
        findsOneWidget,
      );
      expect(find.widgetWithText(FilledButton, 'Confirm'), findsNothing);

      // RockUSB mode in Chinese locale -> shows localized RockUSB prompt.
      initMockRustApi(onListTargets: () async => blockOnlyTargets);
      final rockusbContainer = ProviderContainer.test(
        retry: noProviderRetry,
        observers: const [AppProviderObserver()],
      );
      rockusbContainer
          .read(selectionProvider.notifier)
          .selectDevice(
            SelectedDevice(
              group: rockchip,
              model: 'radxa-rock-5',
              flashVia: 'rk-loader',
            ),
          );
      await pumpTargetSelectContent(
        tester,
        container: rockusbContainer,
        locale: const Locale('zh'),
      );
      await tester.pumpAndSettle();

      expect(find.text('未检测到 RockUSB 设备。'), findsOneWidget);
      expect(
        find.text('请将开发板进入 MaskROM 或 Loader 模式并通过 USB 连接后点击刷新。'),
        findsOneWidget,
      );

      // Block mode with empty target list -> shows removable storage prompt.
      initMockRustApi(onListTargets: () async => const []);
      final blockContainer = ProviderContainer.test(
        retry: noProviderRetry,
        observers: const [AppProviderObserver()],
      );
      blockContainer
          .read(selectionProvider.notifier)
          .selectDevice(
            SelectedDevice(
              group: jh7110,
              model: 'visionfive-2',
              flashVia: 'dd-whole',
            ),
          );
      await pumpTargetSelectContent(tester, container: blockContainer);
      await tester.pumpAndSettle();

      expect(
        find.text('No removable storage devices detected.'),
        findsOneWidget,
      );
      expect(
        find.text('Insert an SD card or USB drive, then click Refresh.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'TargetSelectContent handles loading, error, retry, and refresh',
    (tester) async {
      setDesktopWindowSize(tester);
      final firstLoad = Completer<List<TargetDeviceDto>>();
      var calls = 0;
      final api = initMockRustApi(
        onListTargets: () async {
          calls++;
          if (calls == 1) return firstLoad.future;
          if (calls == 2) throw AnyhowException('lsblk unavailable');
          return [
            mockTarget(
              id: '/dev/bus/usb/001/004',
              name: 'T-Head Fastboot (1234:5678)',
              description: 'Fastboot · /dev/bus/usb/001/004',
              sizeBytes: null,
              busType: 'USB',
              kind: TargetKindDto.fastboot,
            ),
          ];
        },
      );

      TargetDeviceDto? confirmed;
      await pumpTargetSelectContent(
        tester,
        onConfirm: (target) => confirmed = target,
      );

      // Loading state shows spinner while Refresh is disabled.
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // First load completes with empty list, then Refresh hits error state.
      firstLoad.complete(const []);
      await tester.pumpAndSettle();
      expect(find.text('No target drives detected.'), findsOneWidget);

      await tester.tap(find.text('Refresh'));
      await tester.pumpAndSettle();
      expect(find.textContaining('lsblk unavailable'), findsOneWidget);

      // Retry loads Fastboot target without "Unknown size".
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('T-Head Fastboot (1234:5678)'), findsOneWidget);
      expect(find.text('Fastboot · /dev/bus/usb/001/004'), findsOneWidget);
      expect(find.textContaining('Unknown size'), findsNothing);

      await tester.tap(find.text('T-Head Fastboot (1234:5678)'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.radio_button_checked), findsNothing);
      expect(find.byIcon(Icons.radio_button_unchecked), findsNothing);
      expect(find.widgetWithText(FilledButton, 'Confirm'), findsNothing);
      expect(confirmed?.id, '/dev/bus/usb/001/004');
      expect(api.listTargetsCalls, 3);
    },
  );

  test(
    'TargetDeviceDto.subtitle omits Unknown size when sizeBytes is null',
    () {
      const fastboot = TargetDeviceDto(
        id: '/dev/bus/usb/001/004',
        name: 'Fastboot Device',
        description: 'Fastboot · /dev/bus/usb/001/004',
        sizeBytes: null,
        busType: 'USB',
        kind: TargetKindDto.fastboot,
        mountpoints: [],
      );
      expect(fastboot.subtitle, 'Fastboot · /dev/bus/usb/001/004');

      final block = mockTarget(
        id: '/dev/sdb',
        name: 'SanDisk Ultra',
        description: '/dev/sdb',
        sizeBytes: 32000000000,
        busType: 'USB',
      );
      expect(block.subtitle, '/dev/sdb · 32.0 GB');
    },
  );

  testWidgets(
    'TargetSelectContent loading state stays visible for minimum duration on fast async responses and during refresh',
    (tester) async {
      setDesktopWindowSize(tester);

      await pumpTargetSelectContent(tester);

      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Mock USB Drive'), findsNothing);

      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Mock USB Drive'), findsNothing);

      await tester.pumpAndSettle();
      expect(find.text('Mock USB Drive'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      // Tap Refresh -> Refresh button disables and spinner shows.
      await tester.tap(find.text('Refresh'));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(
        tester
            .widget<ButtonStyleButton>(
              find.ancestor(
                of: find.text('Refresh'),
                matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
              ),
            )
            .onPressed,
        isNull,
      );

      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await tester.pumpAndSettle();
      expect(find.text('Mock USB Drive'), findsOneWidget);
    },
  );

  testWidgets(
    'slow async response exceeding minimum duration displays without extra delay',
    (tester) async {
      setDesktopWindowSize(tester);
      final slowTargets = Completer<List<TargetDeviceDto>>();
      initMockRustApi(onListTargets: () => slowTargets.future);

      await pumpTargetSelectContent(tester);

      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      slowTargets.complete([
        mockTarget(
          id: '/dev/sdb',
          name: 'Slow USB Drive',
          description: '/dev/sdb',
          sizeBytes: 32000000000,
          busType: 'USB',
        ),
      ]);

      // Allow microtask + 150ms cross-fade, well under another 300ms delay.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));
      expect(find.text('Slow USB Drive'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    },
  );

  testWidgets(
    'closing TargetSelectDialog early during loading settles cleanly',
    (tester) async {
      setDesktopWindowSize(tester);

      await tester.pumpWidget(
        testProviderScope(child: DeepinPortsInstallerApp()),
      );
      await tester.pumpAndSettle();

      // Select a device first so TargetSelectDialog can open.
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

      // Open target dialog and dismiss it via barrier tap after 50ms (mid-hold).
      await tester.tap(find.text('Select target'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Cancel'), findsNothing);

      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.byType(AppDialog), findsNothing);
    },
  );

  testWidgets('mounted targets display mountpoints inline in target list', (
    tester,
  ) async {
    setDesktopWindowSize(tester);
    initMockRustApi(
      onListTargets: () async => [
        mockTarget(
          id: '/dev/sdb',
          name: 'Mounted USB',
          description: '/dev/sdb',
          sizeBytes: 32000000000,
          busType: 'USB',
          mountpoints: const ['/media/leo/DEEPIN'],
        ),
      ],
    );

    await pumpTargetSelectContent(tester);
    await tester.pumpAndSettle();

    expect(find.text('Mounted USB'), findsOneWidget);
    expect(find.text('/dev/sdb · 32.0 GB · /media/leo/DEEPIN'), findsOneWidget);
  });
}
