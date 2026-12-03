import 'package:deepin_ports_installer/app.dart';
import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/features/device_identify/device_identify_content.dart';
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
      ProviderScope(child: DeepinPortsInstallerApp()),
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
      ProviderScope(child: DeepinPortsInstallerApp()),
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
      ProviderScope(child: DeepinPortsInstallerApp()),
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
      ProviderScope(child: DeepinPortsInstallerApp(window: fakeWindow)),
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
}
