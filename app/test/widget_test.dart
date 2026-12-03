import 'dart:async';

import 'package:deepin_ports_installer/app.dart';
import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/core/models/flash_state.dart';
import 'package:deepin_ports_installer/core/models/target.dart';
import 'package:deepin_ports_installer/core/repository/installer_core.dart';
import 'package:deepin_ports_installer/core/repository/mock_installer_core.dart';
import 'package:deepin_ports_installer/core/state/installer_providers.dart';
import 'package:deepin_ports_installer/features/device_identify/device_identify_content.dart';
import 'package:deepin_ports_installer/features/target_select/target_select_content.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:deepin_ports_installer/widgets/app_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

class _FakeWindow extends Window {
  _FakeWindow() : super.borrowed(0);

  final calls = <String>[];

  @override
  void minimize() => calls.add('minimize');

  @override
  bool close() {
    calls.add('close');
    return true;
  }

  @override
  void startDragging() => calls.add('startDragging');
}

class _ScriptedTargetsCore implements InstallerCore {
  _ScriptedTargetsCore(this._results);

  final List<Future<List<TargetDevice>> Function()> _results;
  int calls = 0;

  @override
  Future<List<DeviceGroup>> listDeviceGroups() async => const [];

  @override
  Future<List<TargetDevice>> listTargets() {
    final index = calls < _results.length ? calls : _results.length - 1;
    calls++;
    return _results[index]();
  }

  @override
  Stream<FlashStatus> flash({
    required ImageSource source,
    required TargetDevice target,
  }) async* {}
}

void main() {
  void setDesktopWindowSize(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 480);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  testWidgets('renders header and three-step home wizard', (tester) async {
    setDesktopWindowSize(tester);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          installerCoreProvider.overrideWithValue(const MockInstallerCore()),
        ],
        child: DeepinPortsInstallerApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Deepin Ports Installer'), findsOneWidget);
    expect(find.text('Select device'), findsOneWidget);
    expect(find.text('Select local file'), findsNothing);
    expect(find.text('Select target'), findsOneWidget);
    expect(find.text('Flash!'), findsOneWidget);
  });

  testWidgets('device dialog supports tabs, search, and confirming selection', (
    tester,
  ) async {
    setDesktopWindowSize(tester);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          installerCoreProvider.overrideWithValue(const MockInstallerCore()),
        ],
        child: DeepinPortsInstallerApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Select device'));
    await tester.pumpAndSettle();

    expect(find.byType(AppDialog), findsOneWidget);
    expect(find.byType(DeviceIdentifyContent), findsOneWidget);
    expect(find.text('All'), findsOneWidget);
    expect(find.text('RISC-V'), findsOneWidget);
    expect(find.text('ARM64'), findsOneWidget);
    expect(find.text('Select a device to continue'), findsOneWidget);

    // Confirm button is disabled until a device is picked.
    final confirmButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Confirm'),
    );
    expect(confirmButton.onPressed, isNull);

    // Filter to ARM64 and search for radxa-rock-5.
    await tester.tap(find.text('ARM64'));
    await tester.pumpAndSettle();
    expect(find.text('visionfive-2'), findsNothing);
    expect(find.text('radxa-rock-5'), findsOneWidget);

    // Unmatched search shows empty message.
    await tester.enterText(find.byType(TextField), 'nonexistent-board');
    await tester.pumpAndSettle();
    expect(find.text('No matching devices.'), findsOneWidget);

    // Switch back to All, search visionfive-2, select and confirm.
    await tester.tap(find.text('All'));
    await tester.enterText(find.byType(TextField), 'visionfive-2');
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.text('visionfive-2'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('sifive-u74'), findsOneWidget);
    expect(find.text('dd-whole'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();

    expect(find.text('visionfive-2'), findsOneWidget);
  });

  testWidgets('target selection and flash preview flow show status feedback', (
    tester,
  ) async {
    setDesktopWindowSize(tester);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          installerCoreProvider.overrideWithValue(const MockInstallerCore()),
        ],
        child: DeepinPortsInstallerApp(),
      ),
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
    expect(
      find.text('Please select a device first.'),
      findsOneWidget,
    );

    // Pick a device.
    await tester.tap(find.text('Select device'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.text('visionfive-2'),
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
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();

    expect(find.text('Mock USB Drive'), findsOneWidget);
    expect(find.byIcon(Icons.usb_rounded), findsOneWidget);

    // Trigger Flash! in preview mode.
    await tester.tap(find.text('Flash!'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Core backend is not connected yet'),
      findsOneWidget,
    );
  });

  testWidgets('title bar supports drag, minimize, and close controls', (
    tester,
  ) async {
    setDesktopWindowSize(tester);
    final fakeWindow = _FakeWindow();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          installerCoreProvider.overrideWithValue(const MockInstallerCore()),
        ],
        child: DeepinPortsInstallerApp(window: fakeWindow),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Minimize'));
    await tester.tap(find.byTooltip('Close'));
    await tester.drag(
      find.text('Deepin Ports Installer'),
      const Offset(40, 0),
    );
    await tester.pumpAndSettle();

    expect(fakeWindow.calls, ['minimize', 'close', 'startDragging']);
  });

  testWidgets('DeviceIdentifyContent renders standalone without AppDialog', (
    tester,
  ) async {
    setDesktopWindowSize(tester);
    SelectedDevice? confirmed;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          installerCoreProvider.overrideWithValue(const MockInstallerCore()),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: SizedBox(
              width: 672,
              height: 384,
              child: DeviceIdentifyContent(
                onConfirm: (device) => confirmed = device,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(AppDialog), findsNothing);
    expect(find.text('visionfive-2'), findsOneWidget);

    await tester.tap(find.text('visionfive-2'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();

    expect(confirmed?.model, 'visionfive-2');
  });

  testWidgets('TargetSelectContent handles loading, error, retry, and refresh', (
    tester,
  ) async {
    setDesktopWindowSize(tester);
    final firstLoad = Completer<List<TargetDevice>>();
    final core = _ScriptedTargetsCore([
      () => firstLoad.future,
      () async => Future<List<TargetDevice>>.error('lsblk unavailable'),
      () async => const [
        TargetDevice(
          id: '/dev/bus/usb/001/004',
          name: 'T-Head Fastboot (1234:5678)',
          description: 'Fastboot · /dev/bus/usb/001/004',
          sizeBytes: null,
          busType: 'USB',
          kind: TargetKind.fastboot,
        ),
      ],
    ]);

    TargetDevice? confirmed;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          installerCoreProvider.overrideWithValue(core),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: SizedBox(
              width: 480,
              height: 320,
              child: TargetSelectContent(
                onCancel: () {},
                onConfirm: (target) => confirmed = target,
              ),
            ),
          ),
        ),
      ),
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
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();
    expect(confirmed?.id, '/dev/bus/usb/001/004');
    expect(core.calls, 3);
  });

  test('TargetDevice.subtitle omits Unknown size when sizeBytes is null', () {
    const fastboot = TargetDevice(
      id: '/dev/bus/usb/001/004',
      name: 'Fastboot Device',
      description: 'Fastboot · /dev/bus/usb/001/004',
      sizeBytes: null,
      busType: 'USB',
      kind: TargetKind.fastboot,
    );
    expect(fastboot.subtitle, 'Fastboot · /dev/bus/usb/001/004');

    const block = TargetDevice(
      id: '/dev/sdb',
      name: 'SanDisk Ultra',
      description: '/dev/sdb',
      sizeBytes: 32000000000,
      busType: 'USB',
    );
    expect(block.subtitle, '/dev/sdb · 32.0 GB');
  });
}
