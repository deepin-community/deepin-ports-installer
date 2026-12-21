import 'dart:async';

import 'package:deepin_ports_installer/app.dart';
import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/core/models/flash_state.dart';
import 'package:deepin_ports_installer/core/state/installer_providers.dart';
import 'package:deepin_ports_installer/features/home/widgets/flash_wizard.dart';
import 'package:deepin_ports_installer/features/home/widgets/manifest_loading_view.dart';
import 'package:deepin_ports_installer/rust/api/flash.dart';
import 'package:deepin_ports_installer/widgets/app_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import '../../helpers/mock_rust_api.dart';
import '../../helpers/widget_test_helpers.dart';

void main() {
  setUp(() => initMockRustApi());

  testWidgets('renders header and three-step home wizard', (tester) async {
    setDesktopWindowSize(tester);

    await tester.pumpWidget(
      testProviderScope(child: DeepinPortsInstallerApp()),
    );
    await tester.pumpAndSettle();

    expect(find.text('deepin Ports Installer'), findsOneWidget);
    expect(find.text('Select device'), findsOneWidget);
    expect(find.text('Select local file'), findsNothing);
    expect(find.text('Select target'), findsOneWidget);
    expect(find.text('Flash!'), findsOneWidget);
  });

  testWidgets(
    'HomePage, dialogs, and panes localize all UI strings in zh locale',
    (tester) async {
      setDesktopWindowSize(tester);
      var calls = 0;
      initMockRustApi(
        onListTargets: () async {
          calls++;
          if (calls == 1) throw AnyhowException('lsblk 不可用');
          return [
            mockTarget(
              id: '/dev/sdb',
              name: 'USB Drive',
              description: '/dev/sdb',
              sizeBytes: 32000000000,
              busType: 'USB',
            ),
          ];
        },
      );

      await tester.pumpWidget(
        testProviderScope(
          child: DeepinPortsInstallerApp(locale: const Locale('zh')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('deepin Ports 安装器'), findsOneWidget);
      expect(find.byTooltip('最小化'), findsOneWidget);
      expect(find.byTooltip('关闭'), findsOneWidget);
      expect(find.text('选择设备'), findsOneWidget);
      expect(find.text('选择目标'), findsOneWidget);
      expect(find.text('开始刷写'), findsOneWidget);

      // Tapping Select target before selecting device shows localized prompt.
      await tester.tap(find.text('选择目标'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('请先选择设备。'), findsOneWidget);
      await tester.pumpAndSettle();

      // Open device dialog in zh locale.
      await tester.tap(find.text('选择设备'));
      await tester.pumpAndSettle();
      expect(find.text('全部'), findsOneWidget);
      expect(find.text('请选择设备以继续'), findsOneWidget);
      expect(find.text('确认'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '不存在的开发板');
      await tester.pumpAndSettle();
      expect(find.text('没有匹配的设备。'), findsOneWidget);

      // Clear search and select a device with multiple methods & required files.
      await tester.tap(find.byIcon(Icons.close).first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'radxa-rock-5');
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('瑞莎 ROCK 5'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('最新'), findsOneWidget);
      expect(find.text('刷写方式'), findsOneWidget);

      await tester.ensureVisible(find.text('确认'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认'));
      await tester.pumpAndSettle();
      expect(find.text('瑞莎 ROCK 5'), findsOneWidget);

      // Open target dialog: first scan fails -> shows localized error & retry.
      await tester.tap(find.text('选择目标'));
      await tester.pumpAndSettle();
      expect(find.text('扫描目标设备失败：lsblk 不可用'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);
      expect(find.text('刷新'), findsOneWidget);
      expect(find.text('取消'), findsNothing);
      expect(find.text('确认'), findsNothing);

      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.byType(AppDialog), findsNothing);
    },
  );

  testWidgets('title bar supports drag, minimize, and close controls', (
    tester,
  ) async {
    setDesktopWindowSize(tester);
    final fakeWindow = FakeWindow();

    await tester.pumpWidget(
      testProviderScope(child: DeepinPortsInstallerApp(window: fakeWindow)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Minimize'));
    await tester.tap(find.byTooltip('Close'));
    await tester.drag(find.text('deepin Ports Installer'), const Offset(40, 0));
    await tester.pumpAndSettle();

    expect(fakeWindow.calls, ['minimize', 'close', 'startDragging']);
  });

  testWidgets(
    'window close while idle proceeds immediately without confirmation dialog',
    (tester) async {
      setDesktopWindowSize(tester);
      final fakeWindow = FakeWindow();

      await tester.pumpWidget(
        testProviderScope(child: DeepinPortsInstallerApp(window: fakeWindow)),
      );
      await tester.pumpAndSettle();

      final request = FakeEventRequest();
      await fakeWindow.dispatchEvent(
        WindowCloseRequestedEvent(windowId: 1, request: request),
      );
      await tester.pumpAndSettle();

      expect(request.cancelled, isFalse);
      expect(find.byType(AppDialog), findsNothing);
    },
  );

  testWidgets(
    'window close during active flash prompts confirmation, supports keep flashing and stop & exit',
    (tester) async {
      setDesktopWindowSize(tester);
      final fakeWindow = FakeWindow();
      final controller = StreamController<FlashEventDto>();
      late MockRustLibApi api;
      api = initMockRustApi(
        onFlash: (_) => controller.stream,
        onCancelFlash: () {
          controller.add(
            FlashEventDto(
              phase: FlashPhaseDto.cancelled,
              doneBytes: BigInt.from(40),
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

      await tester.pumpWidget(
        testProviderScope(child: DeepinPortsInstallerApp(window: fakeWindow)),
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

      // 1. Trigger close -> shows app-styled confirmation dialog; Keep flashing cancels close.
      final keepRequest = FakeEventRequest();
      final firstCloseFuture = fakeWindow.dispatchEvent(
        WindowCloseRequestedEvent(windowId: 1, request: keepRequest),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(AppDialog), findsOneWidget);
      expect(find.text('Cancel flashing and exit?'), findsOneWidget);
      expect(
        find.text(
          'Writing to the target device is in progress. Exiting now will safely stop the write, which may leave the target device incomplete.',
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Keep flashing'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await firstCloseFuture;

      expect(keepRequest.cancelled, isTrue);
      expect(api.cancelFlashCalls, 0);

      // 2. Trigger close again -> Stop and exit invokes cancelFlash and allows close.
      final exitRequest = FakeEventRequest();
      final secondCloseFuture = fakeWindow.dispatchEvent(
        WindowCloseRequestedEvent(windowId: 1, request: exitRequest),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('Stop and exit'));
      await tester.pumpAndSettle();
      await secondCloseFuture;

      expect(api.cancelFlashCalls, 1);
      expect(exitRequest.cancelled, isFalse);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(DeepinPortsInstallerApp)),
      );
      expect(container.read(flashProvider)?.phase, FlashPhase.cancelled);
    },
  );

  testWidgets(
    'startup shows manifest loading view, handles error, and recovers on Retry',
    (tester) async {
      setDesktopWindowSize(tester);
      final firstAttempt = Completer<ManifestStatusDto>();
      var attempts = 0;
      initMockRustApi(
        onEnsureManifest: () {
          attempts++;
          if (attempts == 1) return firstAttempt.future;
          return Future.value(
            ManifestStatusDto(fromCache: false, imageCount: BigInt.from(205)),
          );
        },
      );

      await tester.pumpWidget(
        testProviderScope(child: DeepinPortsInstallerApp()),
      );
      await tester.pump();

      expect(find.byType(ManifestLoadingView), findsOneWidget);
      expect(find.byType(FlashWizard), findsNothing);

      firstAttempt.completeError(AnyhowException('network unreachable'));
      await tester.pumpAndSettle();

      expect(find.byType(ManifestErrorView), findsOneWidget);
      expect(find.textContaining('network unreachable'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'Retry'));
      await tester.pumpAndSettle();

      expect(find.byType(FlashWizard), findsOneWidget);
      expect(attempts, 2);
    },
  );

  testWidgets(
    'Continue offline opens FlashWizard and retrying images refreshes manifest',
    (tester) async {
      setDesktopWindowSize(tester);
      var manifestReady = false;
      final api = initMockRustApi(
        onEnsureManifest: () async => throw AnyhowException('offline'),
        onRefreshManifest: () async {
          manifestReady = true;
          return ManifestStatusDto(
            fromCache: false,
            imageCount: BigInt.from(205),
          );
        },
        onListImages: (arch, soc) async {
          if (!manifestReady) {
            throw AnyhowException('cached image manifest is missing');
          }
          return [
            mockImage(
              variant: '25-crimson-preview',
              sizeBytes: 3652822392,
              date: '20250603-113217',
            ),
          ];
        },
      );

      await tester.pumpWidget(
        testProviderScope(child: DeepinPortsInstallerApp()),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, 'Continue offline'));
      await tester.pumpAndSettle();
      expect(find.byType(FlashWizard), findsOneWidget);

      await tester.tap(find.text('Select device'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('VisionFive 2'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Failed to load image versions.'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'Retry'));
      await tester.pumpAndSettle();

      expect(api.refreshManifestCalls, 1);
      expect(find.text('25 预览版'), findsOneWidget);
    },
  );

  testWidgets(
    'first device dialog open does not reload images after unchanged background manifest refresh',
    (tester) async {
      setDesktopWindowSize(tester);
      final refresh = Completer<ManifestStatusDto>();
      var imageLoads = 0;
      initMockRustApi(
        onEnsureManifest: () async =>
            ManifestStatusDto(fromCache: true, imageCount: BigInt.from(205)),
        onRefreshManifest: () => refresh.future,
        onListImages: (arch, soc) async {
          imageLoads++;
          return [
            mockImage(
              variant: '25-crimson-preview',
              sizeBytes: 3652822392,
              date: '20250603-113217',
              isLatest: true,
            ),
          ];
        },
      );

      await tester.pumpWidget(
        testProviderScope(child: DeepinPortsInstallerApp()),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Select device'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('VisionFive 2'));
      await tester.pumpAndSettle();
      expect(imageLoads, 1);

      refresh.complete(
        ManifestStatusDto(fromCache: false, imageCount: BigInt.from(205)),
      );
      await tester.pumpAndSettle();
      expect(imageLoads, 1);
    },
  );
}
