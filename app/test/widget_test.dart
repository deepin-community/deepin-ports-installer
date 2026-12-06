import 'dart:async';
import 'dart:ui';

import 'package:deepin_ports_installer/app.dart';
import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/core/models/flash_state.dart';
import 'package:deepin_ports_installer/core/models/target.dart';
import 'package:deepin_ports_installer/core/repository/rust_installer_core.dart';
import 'package:deepin_ports_installer/core/state/installer_providers.dart';
import 'package:deepin_ports_installer/features/device_identify/device_identify_content.dart';
import 'package:deepin_ports_installer/features/home/widgets/flash_progress_bar.dart';
import 'package:deepin_ports_installer/features/target_select/target_select_content.dart';
import 'package:deepin_ports_installer/l10n/app_localizations.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/rust/api.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:deepin_ports_installer/widgets/app_dialog.dart';
import 'package:deepin_ports_installer/widgets/help_bubble_icon.dart';
import 'package:flutter_confetti/flutter_confetti.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:result_dart/result_dart.dart';
import 'package:window_manager/window_manager.dart';

import 'helpers/mock_rust_api.dart';

class _FakeEventRequest extends EventRequest {
  _FakeEventRequest() : super.borrowed(0);

  bool cancelled = false;

  @override
  bool cancel() {
    cancelled = true;
    return true;
  }

  @override
  bool get isCancelled => cancelled;

  @override
  bool get isPending => !cancelled;
}

class _FakeWindow extends Window {
  _FakeWindow() : super.borrowed(0);

  final calls = <String>[];
  final Map<ListenerId, FutureOr<void> Function(WindowEvent)> _listeners = {};
  int _nextListenerId = 1;

  @override
  void minimize() => calls.add('minimize');

  @override
  bool close() {
    calls.add('close');
    return true;
  }

  @override
  void startDragging() => calls.add('startDragging');

  @override
  ListenerId addListener(FutureOr<void> Function(WindowEvent) callback) {
    final id = _nextListenerId++;
    _listeners[id] = callback;
    return id;
  }

  @override
  bool removeListener(ListenerId listenerId) {
    return _listeners.remove(listenerId) != null;
  }

  Future<void> dispatchEvent(WindowEvent event) async {
    for (final listener in List<FutureOr<void> Function(WindowEvent)>.from(
      _listeners.values,
    )) {
      await listener(event);
    }
  }
}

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

  testWidgets('renders header and three-step home wizard', (tester) async {
    setDesktopWindowSize(tester);

    await tester.pumpWidget(
      ProviderScope(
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
    expect(
      find.descendant(
        of: find.byType(DeviceIdentifyContent),
        matching: find.byType(SvgPicture),
      ),
      findsOneWidget,
    );

    // Confirm button is disabled until a device is picked.
    final confirmButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Confirm'),
    );
    expect(confirmButton.onPressed, isNull);

    // Filter to ARM64 and search for radxa-rock-5.
    await tester.tap(find.text('ARM64'));
    await tester.pumpAndSettle();
    expect(find.text('VisionFive 2'), findsNothing);
    expect(find.text('Radxa ROCK 5'), findsOneWidget);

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
        matching: find.text('VisionFive 2'),
      ),
    );
    await tester.pumpAndSettle();

    // Old device metadata, watermark, and single-method selector must not be shown.
    expect(
      find.descendant(
        of: find.byType(DeviceIdentifyContent),
        matching: find.byType(SvgPicture),
      ),
      findsNothing,
    );
    expect(find.text('sifive-u74'), findsNothing);
    expect(find.text('Platform'), findsNothing);
    expect(find.text('SoC'), findsNothing);
    expect(find.text('Flash method'), findsNothing);
    expect(find.text('dd-whole'), findsNothing);
    expect(find.text('Online'), findsOneWidget);
    expect(find.text('Local'), findsOneWidget);
    expect(find.text('Image version'), findsNothing);
    expect(find.text('25-crimson-preview'), findsOneWidget);
    expect(find.text('Latest'), findsOneWidget);
    expect(
      tester.getBottomLeft(find.byType(TextField)).dy,
      tester
          .getBottomLeft(
            find.ancestor(
              of: find.text('Online'),
              matching: find.byType(InkWell),
            ),
          )
          .dy,
    );

    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();

    expect(find.text('VisionFive 2'), findsOneWidget);
  });

  testWidgets(
    'device dialog supports switching flash methods and picking required files',
    (tester) async {
      setDesktopWindowSize(tester);
      final pickedTitles = <String?>[];
      final scriptedPaths = <String?>[
        '/tmp/rk3588_spl_loader_v1.15.bin',
        '/tmp/idbloader.img',
        '/tmp/u-boot.itb',
      ];
      SelectedDevice? confirmed;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            filePickerProvider.overrideWithValue(({String? dialogTitle}) async {
              pickedTitles.add(dialogTitle);
              final path = scriptedPaths.removeAt(0);
              if (path == null) return const Success(FilePickCancelled());
              return Success(FilePicked(path));
            }),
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

      // Search for radxa-rock-5 so it is scrolled into view in the device list.
      await tester.enterText(find.byType(TextField), 'radxa-rock-5');
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('Radxa ROCK 5'),
        ),
      );
      await tester.pumpAndSettle();

      // Default method is rk-root (needsImage = true, no extra files), rendered as option tiles.
      expect(find.byType(DropdownButton<String>), findsNothing);
      expect(find.text('Flash method'), findsOneWidget);
      expect(find.text('RockUSB Root Image'), findsOneWidget);
      expect(find.text('RockUSB SPL Loader'), findsOneWidget);
      final firstMethodTile = find.ancestor(
        of: find.text('RockUSB Root Image'),
        matching: find.byType(InkWell),
      );
      final secondMethodTile = find.ancestor(
        of: find.text('Disk Write (Root)'),
        matching: find.byType(InkWell),
      );
      expect(
        tester.getBottomLeft(firstMethodTile).dy,
        tester.getTopLeft(secondMethodTile).dy,
      );
      expect(find.byIcon(Icons.radio_button_checked), findsNothing);
      expect(find.byIcon(Icons.radio_button_unchecked), findsNothing);
      expect(find.text('Online'), findsOneWidget);
      expect(find.text('Local'), findsOneWidget);
      expect(find.text('Required files'), findsNothing);
      expect(
        find.text('Write root partition image over RockUSB'),
        findsNothing,
      );
      final confirmButtonFinder = find.widgetWithText(FilledButton, 'Confirm');
      await tester.ensureVisible(confirmButtonFinder);
      await tester.pumpAndSettle();
      expect(
        tester.widget<FilledButton>(confirmButtonFinder).onPressed,
        isNotNull,
      );

      // Hovering the rk-root ? icon shows its speech-bubble description.
      final rkRootHelpFinder = find.byType(HelpBubbleIcon).first;
      await tester.ensureVisible(rkRootHelpFinder);
      await tester.pumpAndSettle();
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(rkRootHelpFinder));
      await tester.pumpAndSettle();
      expect(
        find.text('Write root partition image over RockUSB'),
        findsOneWidget,
      );

      await mouse.moveTo(Offset.zero);
      await tester.pumpAndSettle();
      expect(
        find.text('Write root partition image over RockUSB'),
        findsNothing,
      );

      // Switch to rk-loader (needsImage = false, requires SPL Loader) by tapping the tile.
      await tester.ensureVisible(find.text('RockUSB SPL Loader'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('RockUSB SPL Loader'));
      await tester.pumpAndSettle();

      expect(find.text('Online'), findsNothing);
      expect(find.text('Local'), findsNothing);
      expect(find.text('Required files'), findsOneWidget);
      expect(find.text('SPL Loader'), findsOneWidget);
      expect(find.text('rk35XX_spl_loader_*.bin'), findsNothing);
      expect(find.text('Select required files to continue'), findsNothing);
      expect(
        tester.widget<FilledButton>(confirmButtonFinder).onPressed,
        isNull,
      );

      // Hovering the SPL Loader ? icon shows its filename pattern bubble.
      final splHelpFinder = find.byType(HelpBubbleIcon).last;
      await tester.ensureVisible(splHelpFinder);
      await tester.pumpAndSettle();
      await mouse.moveTo(tester.getCenter(splHelpFinder));
      await tester.pumpAndSettle();
      expect(find.text('rk35XX_spl_loader_*.bin'), findsOneWidget);

      await mouse.moveTo(Offset.zero);
      await tester.pumpAndSettle();
      expect(find.text('rk35XX_spl_loader_*.bin'), findsNothing);

      expect(find.text('Browse'), findsNothing);

      // Pick SPL Loader file by tapping the file picker field directly.
      final splFieldFinder = find.text('Select rk35XX_spl_loader_*.bin');
      await tester.ensureVisible(splFieldFinder);
      await tester.pumpAndSettle();
      await tester.tap(splFieldFinder);
      await tester.pumpAndSettle();

      expect(find.text('rk3588_spl_loader_v1.15.bin'), findsOneWidget);
      await tester.ensureVisible(confirmButtonFinder);
      await tester.pumpAndSettle();
      expect(
        tester.widget<FilledButton>(confirmButtonFinder).onPressed,
        isNotNull,
      );

      // Clear the picked file disables Confirm again.
      final clearFinder = find.byIcon(Icons.close).last;
      await tester.ensureVisible(clearFinder);
      await tester.pumpAndSettle();
      await tester.tap(clearFinder);
      await tester.pumpAndSettle();
      expect(find.text('rk3588_spl_loader_v1.15.bin'), findsNothing);
      expect(
        tester.widget<FilledButton>(confirmButtonFinder).onPressed,
        isNull,
      );

      // Switch to rk-idbloader-uboot (requires idbloader + uboot) by tapping the tile.
      await tester.ensureVisible(find.text('RockUSB IDBLoader & U-Boot'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('RockUSB IDBLoader & U-Boot'));
      await tester.pumpAndSettle();

      expect(find.text('IDBLoader'), findsOneWidget);
      expect(find.text('U-Boot'), findsOneWidget);

      final idbFinder = find.text('Select idbloader.img');
      await tester.ensureVisible(idbFinder);
      await tester.pumpAndSettle();
      await tester.tap(idbFinder);
      await tester.pumpAndSettle();
      expect(
        tester.widget<FilledButton>(confirmButtonFinder).onPressed,
        isNull,
      );

      final ubootFinder = find.text('Select u-boot.itb');
      await tester.ensureVisible(ubootFinder);
      await tester.pumpAndSettle();
      await tester.tap(ubootFinder);
      await tester.pumpAndSettle();
      await tester.ensureVisible(confirmButtonFinder);
      await tester.pumpAndSettle();
      expect(
        tester.widget<FilledButton>(confirmButtonFinder).onPressed,
        isNotNull,
      );

      await tester.tap(confirmButtonFinder);
      await tester.pumpAndSettle();

      expect(confirmed?.model, 'radxa-rock-5');
      expect(confirmed?.flashVia, 'rk-idbloader-uboot');
      expect(confirmed?.localImagePath, isNull);
      expect(confirmed?.extraFiles, {
        'idbloader': '/tmp/idbloader.img',
        'uboot': '/tmp/u-boot.itb',
      });
      expect(pickedTitles, hasLength(3));
    },
  );

  testWidgets(
    'device dialog supports local image picking and scrollable 5-file k1 list',
    (tester) async {
      setDesktopWindowSize(tester);
      SelectedDevice? confirmed;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            filePickerProvider.overrideWithValue(({String? dialogTitle}) async {
              return const Success(FilePicked('/tmp/deepin-jh7110.img'));
            }),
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

      // Selecting k1 (muse-pi) renders all 5 extra file slots in scrollable pane without overflow.
      await tester.enterText(find.byType(TextField), 'muse-pi');
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('MUSE Pi'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Flash method'), findsNothing);
      expect(find.text('fastboot-spacemit'), findsNothing);
      expect(find.text('Bootinfo'), findsOneWidget);
      expect(find.text('FSBL'), findsOneWidget);
      expect(find.text('U-Boot Env'), findsOneWidget);
      expect(find.text('OpenSBI'), findsOneWidget);
      expect(find.text('U-Boot'), findsOneWidget);
      final confirmFinder = find.widgetWithText(FilledButton, 'Confirm');
      expect(
        find.descendant(
          of: find.byType(SingleChildScrollView),
          matching: confirmFinder,
        ),
        findsOneWidget,
      );
      await tester.ensureVisible(confirmFinder);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Switch to visionfive-2 and choose Local tab.
      await tester.enterText(find.byType(TextField), 'visionfive-2');
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('VisionFive 2'),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Local'));
      await tester.pumpAndSettle();
      expect(find.text('Local image'), findsNothing);
      expect(find.text('Select local image...'), findsOneWidget);
      expect(find.text('Select a local image to continue'), findsNothing);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Confirm'))
            .onPressed,
        isNull,
      );

      await tester.tap(find.text('Select local image...'));
      await tester.pumpAndSettle();
      expect(find.text('deepin-jh7110.img'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
      await tester.pumpAndSettle();
      expect(confirmed?.model, 'visionfive-2');
      expect(confirmed?.flashVia, 'dd-whole');
      expect(confirmed?.localImagePath, '/tmp/deepin-jh7110.img');
    },
  );

  testWidgets(
    'device dialog restores flashVia, localImagePath, and extraFiles from selectionProvider',
    (tester) async {
      setDesktopWindowSize(tester);
      final th1520 = MockRustLibApi.defaultGroups.firstWhere(
        (g) => g.soc == 'th1520',
      );
      final restored = SelectedDevice(
        group: th1520,
        model: 'licheepi-4a',
        flashVia: 'fastboot-th1520',
        localImagePath: '/tmp/th1520.tar.xz',
        extraFiles: const {'uboot': '/tmp/custom-uboot.bin'},
      );
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(selectionProvider.notifier).selectDevice(restored);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: buildAppTheme(),
            home: Scaffold(
              body: SizedBox(
                width: 672,
                height: 384,
                child: DeviceIdentifyContent(
                  onConfirm: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Fastboot'), findsOneWidget);
      expect(find.text('Disk Write (Boot + Swap + Root)'), findsOneWidget);
      expect(find.byIcon(Icons.radio_button_checked), findsNothing);
      expect(find.byIcon(Icons.radio_button_unchecked), findsNothing);
      expect(find.text('th1520.tar.xz'), findsOneWidget);
      expect(find.text('custom-uboot.bin'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('th1520.tar.xz')).dy,
        lessThan(tester.getTopLeft(find.text('Flash method')).dy),
      );
    },
  );

  testWidgets(
    'device dialog localizes flash method names, hints, and role labels in zh locale',
    (tester) async {
      setDesktopWindowSize(tester);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: buildAppTheme(),
            locale: const Locale('zh'),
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

      await tester.enterText(find.byType(TextField), 'radxa-rock-5');
      await tester.pumpAndSettle();
      expect(find.text('瑞芯微'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('瑞莎 ROCK 5'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('RockUSB 根分区镜像'), findsOneWidget);
      expect(find.text('RockUSB SPL 引导加载'), findsOneWidget);
      expect(find.text('RockUSB IDBLoader 与 U-Boot'), findsOneWidget);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      final rkRootHelpFinder = find.byType(HelpBubbleIcon).first;
      await tester.ensureVisible(rkRootHelpFinder);
      await tester.pumpAndSettle();
      await mouse.moveTo(tester.getCenter(rkRootHelpFinder));
      await tester.pumpAndSettle();
      expect(find.text('通过 RockUSB 写入根分区镜像'), findsOneWidget);
      await mouse.moveTo(Offset.zero);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('RockUSB SPL 引导加载'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('RockUSB SPL 引导加载'));
      await tester.pumpAndSettle();

      expect(find.text('SPL 引导程序'), findsOneWidget);
      expect(find.text('选择 rk35XX_spl_loader_*.bin'), findsOneWidget);
    },
  );

  testWidgets('target selection and flash flow show status feedback', (
    tester,
  ) async {
    setDesktopWindowSize(tester);
    final api = initMockRustApi();

    await tester.pumpWidget(
      ProviderScope(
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
    expect(find.text('Flashed VisionFive 2 to Mock USB Drive.'), findsOneWidget);
    expect(api.flashRequests, hasLength(1));
    expect(api.flashRequests.single.source, 'visionfive-2');
    expect(api.flashRequests.single.target, '/dev/sdb');
    expect(api.flashRequests.single.via, FlashViaDto.ddWhole);
    expect(api.flashRequests.single.skipVerify, isFalse);
  });

  testWidgets(
    'Step 2 filters targets by Step 1 flash method and clears incompatible targets',
    (tester) async {
      setDesktopWindowSize(tester);

      await tester.pumpWidget(
        ProviderScope(
          child: DeepinPortsInstallerApp(),
        ),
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
      final fastbootContainer = ProviderContainer();
      addTearDown(fastbootContainer.dispose);
      fastbootContainer
          .read(selectionProvider.notifier)
          .selectDevice(
            SelectedDevice(
              group: th1520,
              model: 'licheepi-4a',
              flashVia: 'fastboot-th1520',
            ),
          );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: fastbootContainer,
          child: MaterialApp(
            theme: buildAppTheme(),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SizedBox(
                width: 480,
                height: 320,
                child: TargetSelectContent(
                  onConfirm: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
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
      final rockusbContainer = ProviderContainer();
      addTearDown(rockusbContainer.dispose);
      rockusbContainer
          .read(selectionProvider.notifier)
          .selectDevice(
            SelectedDevice(
              group: rockchip,
              model: 'radxa-rock-5',
              flashVia: 'rk-loader',
            ),
          );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: rockusbContainer,
          child: MaterialApp(
            theme: buildAppTheme(),
            locale: const Locale('zh'),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SizedBox(
                width: 480,
                height: 320,
                child: TargetSelectContent(
                  onConfirm: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('未检测到 RockUSB 设备。'), findsOneWidget);
      expect(
        find.text('请将开发板进入 MaskROM 或 Loader 模式并通过 USB 连接后点击刷新。'),
        findsOneWidget,
      );

      // Block mode with empty target list -> shows removable storage prompt.
      initMockRustApi(onListTargets: () async => const []);
      final blockContainer = ProviderContainer();
      addTearDown(blockContainer.dispose);
      blockContainer
          .read(selectionProvider.notifier)
          .selectDevice(
            SelectedDevice(
              group: jh7110,
              model: 'visionfive-2',
              flashVia: 'dd-whole',
            ),
          );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: blockContainer,
          child: MaterialApp(
            theme: buildAppTheme(),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SizedBox(
                width: 480,
                height: 320,
                child: TargetSelectContent(
                  onConfirm: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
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

  testWidgets('title bar supports drag, minimize, and close controls', (
    tester,
  ) async {
    setDesktopWindowSize(tester);
    final fakeWindow = _FakeWindow();

    await tester.pumpWidget(
      ProviderScope(
        child: DeepinPortsInstallerApp(window: fakeWindow),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Minimize'));
    await tester.tap(find.byTooltip('Close'));
    await tester.drag(find.text('Deepin Ports Installer'), const Offset(40, 0));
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
    expect(find.text('VisionFive 2'), findsOneWidget);

    await tester.tap(find.text('VisionFive 2'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();

    expect(confirmed?.model, 'visionfive-2');
  });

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
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: buildAppTheme(),
            home: Scaffold(
              body: SizedBox(
                width: 480,
                height: 320,
                child: TargetSelectContent(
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
    'bottom flash progress bar shows live step and progress bubble on hover',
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
        ProviderScope(
          child: DeepinPortsInstallerApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Select device & target.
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
      await tester.tap(find.text('Mock USB Drive'));
      await tester.pumpAndSettle();

      // Start flashing.
      await tester.tap(find.text('Flash!'));
      await tester.pump();

      controller.add(
        FlashEventDto(
          phase: FlashPhaseDto.downloading,
          doneBytes: BigInt.from(35),
          totalBytes: BigInt.from(100),
          stepIndex: 2,
          totalSteps: 5,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Flashing...'), findsOneWidget);
      final flashBtnFinder = find.ancestor(
        of: find.text('Flashing...'),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      );
      expect(
        tester.widget<ButtonStyleButton>(flashBtnFinder).onPressed,
        isNotNull,
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'VisionFive 2'),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Mock USB Drive'),
            )
            .onPressed,
        isNull,
      );

      // Hover bottom progress bar to reveal bubble.
      final barFinder = find.byType(FlashProgressBar);
      expect(barFinder, findsOneWidget);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(barFinder));
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Downloading'), findsOneWidget);
      expect(find.text('2/5'), findsOneWidget);
      expect(find.text('35%'), findsOneWidget);
      expect(find.byIcon(Icons.download_rounded), findsOneWidget);

      // Update stream while hovered -> bubble reflects live step & progress.
      controller.add(
        FlashEventDto(
          phase: FlashPhaseDto.writing,
          doneBytes: BigInt.from(82),
          totalBytes: BigInt.from(100),
          stepIndex: 5,
          totalSteps: 5,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Writing'), findsOneWidget);
      expect(find.text('5/5'), findsOneWidget);
      expect(find.text('82%'), findsOneWidget);
      expect(
        find.descendant(
          of: find
              .ancestor(
                of: find.text('Writing'),
                matching: find.byType(Container),
              )
              .first,
          matching: find.byIcon(Icons.bolt_rounded),
        ),
        findsOneWidget,
      );

      // Moving mouse away hides bubble.
      await mouse.moveTo(Offset.zero);
      await tester.pump();
      expect(find.text('5/5'), findsNothing);
      expect(find.text('82%'), findsNothing);

      // Complete flash -> controls re-enabled; SnackBar covers progress bar
      // and suppresses the hover bubble until dismissed.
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
      await tester.pumpAndSettle();

      expect(find.text('Flash!'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.text('Flashed VisionFive 2 to Mock USB Drive.'),
        ),
        findsOneWidget,
      );

      await mouse.moveTo(tester.getCenter(barFinder));
      await tester.pumpAndSettle();
      expect(find.text('Completed'), findsNothing);

      // Once the SnackBar is dismissed, hovering the bar shows the bubble again.
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold)))
          .hideCurrentSnackBar();
      await tester.pumpAndSettle();

      await mouse.moveTo(Offset.zero);
      await tester.pumpAndSettle();
      await mouse.moveTo(tester.getCenter(barFinder));
      await tester.pumpAndSettle();

      expect(find.text('Completed'), findsOneWidget);
      expect(find.text('5/5'), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    },
  );

  testWidgets(
    'FlashProgressBar localizes step label and counter in zh locale',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          locale: const Locale('zh'),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: Column(
              children: [
                Spacer(),
                FlashProgressBar(
                  status: FlashStatus(
                    phase: FlashPhase.verifying,
                    progress: 0.60,
                    stepIndex: 3,
                    totalSteps: 4,
                    message: '正在校验 SHA256 校验和...',
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.byType(FlashProgressBar)));
      await tester.pumpAndSettle();

      expect(find.text('正在校验'), findsOneWidget);
      expect(find.text('3/4'), findsOneWidget);
      expect(find.text('60%'), findsOneWidget);
      expect(find.byIcon(Icons.verified_user_rounded), findsOneWidget);
      expect(find.text('正在校验 SHA256 校验和...'), findsNothing);
    },
  );

  testWidgets(
    'FlashProgressBar renders indeterminate syncing phase in en and zh',
    (tester) async {
      Future<void> pumpSyncBar(Locale locale) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            locale: locale,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(
              body: Column(
                children: [
                  Spacer(),
                  FlashProgressBar(
                    status: FlashStatus(
                      phase: FlashPhase.syncing,
                      progress: null,
                      stepIndex: 6,
                      totalSteps: 6,
                      message: 'Syncing /dev/sdb...',
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();
      }

      await pumpSyncBar(const Locale('en'));
      final indicator = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(indicator.value, isNull);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.byType(FlashProgressBar)));
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Syncing'), findsOneWidget);
      expect(find.text('6/6'), findsOneWidget);
      expect(find.text('In progress'), findsOneWidget);
      expect(find.byIcon(Icons.sync_rounded), findsOneWidget);

      await pumpSyncBar(const Locale('zh'));
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('正在同步'), findsOneWidget);
      expect(find.text('6/6'), findsOneWidget);
      expect(find.text('进行中'), findsOneWidget);
      expect(find.byIcon(Icons.sync_rounded), findsOneWidget);
    },
  );

  testWidgets(
    'device dialog supports selecting an online image version and confirming it',
    (tester) async {
      setDesktopWindowSize(tester);
      SelectedDevice? confirmed;

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: buildAppTheme(),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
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

      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('VisionFive 2'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Image version'), findsNothing);
      expect(find.text('25-crimson-preview'), findsOneWidget);
      expect(find.text('Latest'), findsOneWidget);
      expect(find.text('2025-06-03 11:32:17 · 3.4 GiB'), findsOneWidget);

      // Open the version dropdown and pick the older 23-beige-preview build.
      await tester.tap(find.text('25-crimson-preview'));
      await tester.pumpAndSettle();

      expect(find.text('23-beige-preview'), findsOneWidget);
      expect(find.text('2025-04-17 13:37:52 · 3.6 GiB'), findsOneWidget);
      expect(find.text('2025-01-16 16:30:34 · 3.5 GiB'), findsOneWidget);

      await tester.tap(find.text('23-beige-preview'));
      await tester.pumpAndSettle();

      expect(find.text('Latest'), findsNothing);
      expect(find.text('23-beige-preview'), findsOneWidget);
      expect(find.text('2025-01-16 16:30:34 · 3.5 GiB'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
      await tester.pumpAndSettle();

      expect(confirmed?.model, 'visionfive-2');
      expect(confirmed?.localImagePath, isNull);
      expect(confirmed?.onlineImage?.variant, '23-beige-preview');
      expect(confirmed?.onlineImage?.date, '20250116-163034');
    },
  );

  testWidgets(
    'device dialog restores selected onlineImage from selectionProvider',
    (tester) async {
      setDesktopWindowSize(tester);
      const core = RustInstallerCore();
      final groups = (await core.listDeviceGroups()).getOrThrow();
      final jh7110 = groups.firstWhere((g) => g.soc == 'jh7110');
      final images = (await core.listImages(
        arch: DeviceArchDto.riscv,
        soc: 'jh7110',
      )).getOrThrow();
      final olderImage = images.last;
      SelectedDevice? confirmed;
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(selectionProvider.notifier).selectDevice(
            SelectedDevice(
              group: jh7110,
              model: 'visionfive-2',
              flashVia: 'dd-whole',
              onlineImage: olderImage,
            ),
          );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: buildAppTheme(),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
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

      expect(find.text(olderImage.variant), findsOneWidget);
      expect(find.text('Latest'), findsNothing);

      await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
      await tester.pumpAndSettle();

      expect(confirmed?.onlineImage, olderImage);
    },
  );

  testWidgets(
    'online image selection persists across Online/Local toggle, resets across SoCs, and hides when needsImage is false',
    (tester) async {
      setDesktopWindowSize(tester);
      SelectedDevice? confirmed;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            filePickerProvider.overrideWithValue(({String? dialogTitle}) async {
              return const Success(FilePicked('/tmp/local.img'));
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
                child: DeviceIdentifyContent(
                  onConfirm: (device) => confirmed = device,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('VisionFive 2'),
        ),
      );
      await tester.pumpAndSettle();

      // Pick older jh7110 image.
      await tester.tap(find.text('25-crimson-preview'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('23-beige-preview'));
      await tester.pumpAndSettle();

      // Toggle Local -> Online preserves the selected version.
      await tester.tap(find.text('Local'));
      await tester.pumpAndSettle();
      expect(find.text('23-beige-preview'), findsNothing);
      expect(find.text('Select local image...'), findsOneWidget);

      await tester.tap(find.text('Online'));
      await tester.pumpAndSettle();
      expect(find.text('23-beige-preview'), findsOneWidget);
      expect(find.text('Latest'), findsNothing);

      // Switching to another model within the same SoC preserves selection.
      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('Milk-V Mars'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('23-beige-preview'), findsOneWidget);

      // Switching to a different SoC (eic7700) resets to that SoC's latest version.
      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('EIC7700 EVB'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('25-crimson-preview'), findsOneWidget);
      expect(find.text('Latest'), findsOneWidget);

      // Switching to radxa-rock-5 and picking rk-loader (needsImage = false)
      // hides the version picker and confirms onlineImage == null.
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
      expect(find.text('25-crimson-preview'), findsOneWidget);
      expect(find.text('Latest'), findsOneWidget);

      await tester.ensureVisible(find.text('RockUSB SPL Loader'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('RockUSB SPL Loader'));
      await tester.pumpAndSettle();

      expect(find.text('25-crimson-preview'), findsNothing);
      await tester.tap(find.text('Select rk35XX_spl_loader_*.bin'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Confirm'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
      await tester.pumpAndSettle();

      expect(confirmed?.flashVia, 'rk-loader');
      expect(confirmed?.onlineImage, isNull);
    },
  );

  testWidgets(
    'online image picker handles loading, error/retry, empty list, and local fallback',
    (tester) async {
      setDesktopWindowSize(tester);
      final firstLoad = Completer<List<ImageDto>>();
      var calls = 0;
      initMockRustApi(
        onListImages: (arch, soc) async {
          calls++;
          if (calls == 1) return firstLoad.future;
          if (calls == 2) throw AnyhowException('index unavailable');
          if (calls == 3) return const <ImageDto>[];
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
        ProviderScope(
          overrides: [
            filePickerProvider.overrideWithValue(({String? dialogTitle}) async {
              return const Success(FilePicked('/tmp/fallback.img'));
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

      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('VisionFive 2'),
        ),
      );
      await tester.pump();

      final confirmFinder = find.widgetWithText(FilledButton, 'Confirm');
      expect(find.text('Loading image versions...'), findsOneWidget);
      expect(tester.widget<FilledButton>(confirmFinder).onPressed, isNull);

      // Complete first load with error.
      firstLoad.completeError(AnyhowException('network timeout'));
      await tester.pumpAndSettle();
      expect(find.text('Failed to load image versions.'), findsOneWidget);
      expect(tester.widget<FilledButton>(confirmFinder).onPressed, isNull);

      // Retry hits second error -> still disabled.
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Failed to load image versions.'), findsOneWidget);
      expect(tester.widget<FilledButton>(confirmFinder).onPressed, isNull);

      // Retry hits empty list -> shows empty state and keeps Confirm disabled,
      // while switching to Local still allows selecting a local file and confirming.
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(
        find.text('No online images available for this device.'),
        findsOneWidget,
      );
      expect(tester.widget<FilledButton>(confirmFinder).onPressed, isNull);

      await tester.tap(find.text('Local'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select local image...'));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(confirmFinder).onPressed, isNotNull);

      // Switch back to Online, switch device to trigger a fresh load on Retry/next SoC.
      await tester.tap(find.text('Online'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('EIC7700 EVB'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('25-crimson-preview'), findsOneWidget);
      expect(tester.widget<FilledButton>(confirmFinder).onPressed, isNotNull);
    },
  );

  testWidgets('online image picker localizes labels and badge in zh locale', (
    tester,
  ) async {
    setDesktopWindowSize(tester);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildAppTheme(),
          locale: const Locale('zh'),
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

    expect(find.text('赛昉 JH7110'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.text('昉·星光 2'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('镜像版本'), findsNothing);
    expect(find.text('最新'), findsOneWidget);
    expect(find.text('25-crimson-preview'), findsOneWidget);
  });

  testWidgets(
    'loading states stay visible for minimum duration on fast async responses and during refresh',
    (tester) async {
      setDesktopWindowSize(tester);

      // 1. TargetSelectContent holds loading indicator across fast resolution and Refresh.
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: buildAppTheme(),
            home: Scaffold(
              body: SizedBox(
                width: 480,
                height: 320,
                child: TargetSelectContent(onConfirm: (_) {}),
              ),
            ),
          ),
        ),
      );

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

      // 2. DeviceIdentifyContent right pane holds Loading image versions... across fast resolution.
      await tester.pumpWidget(
        ProviderScope(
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

      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('VisionFive 2'),
        ),
      );
      await tester.pump();
      expect(find.text('Loading image versions...'), findsOneWidget);
      expect(find.text('25-crimson-preview'), findsNothing);

      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('Loading image versions...'), findsOneWidget);
      expect(find.text('25-crimson-preview'), findsNothing);

      await tester.pumpAndSettle();
      expect(find.text('25-crimson-preview'), findsOneWidget);
    },
  );

  testWidgets(
    'slow async response exceeding minimum duration displays without extra delay',
    (tester) async {
      setDesktopWindowSize(tester);
      final slowTargets = Completer<List<TargetDeviceDto>>();
      initMockRustApi(onListTargets: () => slowTargets.future);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: buildAppTheme(),
            home: Scaffold(
              body: SizedBox(
                width: 480,
                height: 320,
                child: TargetSelectContent(onConfirm: (_) {}),
              ),
            ),
          ),
        ),
      );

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
        ProviderScope(
          child: DeepinPortsInstallerApp(),
        ),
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

  testWidgets(
    'online image dropdown fades in/out and rotates arrow icon smoothly',
    (tester) async {
      setDesktopWindowSize(tester);

      await tester.pumpWidget(
        ProviderScope(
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

      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('VisionFive 2'),
        ),
      );
      await tester.pumpAndSettle();

      final arrowRotationFinder = find.ancestor(
        of: find.byIcon(Icons.keyboard_arrow_down_rounded),
        matching: find.byType(RotationTransition),
      );
      expect(arrowRotationFinder, findsOneWidget);
      expect(
        tester.widget<RotationTransition>(arrowRotationFinder).turns.value,
        0.0,
      );

      // Open menu -> starts at 0.0 and fades/rotates mid-animation before reaching full open.
      await tester.tap(find.text('25-crimson-preview'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 75));

      final menuFadeFinder = find
          .ancestor(
            of: find.byType(ListView),
            matching: find.byType(FadeTransition),
          )
          .first;
      expect(menuFadeFinder, findsOneWidget);
      final midOpenOpacity = tester
          .widget<FadeTransition>(menuFadeFinder)
          .opacity
          .value;
      final midOpenTurns = tester
          .widget<RotationTransition>(arrowRotationFinder)
          .turns
          .value;
      expect(midOpenOpacity, greaterThan(0.0));
      expect(midOpenOpacity, lessThan(1.0));
      expect(midOpenTurns, greaterThan(0.0));
      expect(midOpenTurns, lessThan(0.5));

      await tester.pumpAndSettle();
      expect(tester.widget<FadeTransition>(menuFadeFinder).opacity.value, 1.0);
      expect(
        tester.widget<RotationTransition>(arrowRotationFinder).turns.value,
        0.5,
      );

      // Select an option -> menu fades out and arrow rotates back before hiding.
      await tester.tap(find.text('23-beige-preview'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));

      final midCloseMenuFadeFinder = find
          .ancestor(
            of: find.byType(ListView),
            matching: find.byType(FadeTransition),
          )
          .first;
      expect(midCloseMenuFadeFinder, findsOneWidget);
      final midCloseOpacity = tester
          .widget<FadeTransition>(midCloseMenuFadeFinder)
          .opacity
          .value;
      final midCloseTurns = tester
          .widget<RotationTransition>(arrowRotationFinder)
          .turns
          .value;
      expect(midCloseOpacity, greaterThan(0.0));
      expect(midCloseOpacity, lessThan(1.0));
      expect(midCloseTurns, greaterThan(0.0));
      expect(midCloseTurns, lessThan(0.5));

      await tester.pumpAndSettle();
      expect(find.byType(ListView), findsNothing);
      expect(
        tester.widget<RotationTransition>(arrowRotationFinder).turns.value,
        0.0,
      );
    },
  );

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
        ProviderScope(
          child: DeepinPortsInstallerApp(locale: const Locale('zh')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Deepin Ports 安装器'), findsOneWidget);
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

      expect(find.text('在线'), findsOneWidget);
      expect(find.text('本地'), findsOneWidget);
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
        ProviderScope(
          child: DeepinPortsInstallerApp(),
        ),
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

      await tester.tap(find.text('Select target'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mock USB Drive'));
      await tester.pumpAndSettle();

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
      expect(find.text('Flashed VisionFive 2 to Mock USB Drive.'), findsOneWidget);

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
      ProviderScope(
        child: DeepinPortsInstallerApp(),
      ),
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

    await tester.tap(find.text('Select target'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mock USB Drive'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Flash!'));
    await tester.pump();

    controller.addError(AnyhowException('Write failed on /dev/sdb'));
    await controller.close();
    await tester.pump();
    await tester.pump();

    expect(find.byType(Confetti), findsNothing);
    expect(find.text('Write failed on /dev/sdb'), findsOneWidget);
  });

  testWidgets(
    'device dialog shows sector size 4K option for partitioned dd methods',
    (tester) async {
      setDesktopWindowSize(tester);
      SelectedDevice? confirmed;

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: buildAppTheme(),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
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

      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('VisionFive 2'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('4K sector alignment'), findsNothing);

      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('EIC7700 EVB'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('4K sector alignment'), findsOneWidget);
      final align4kCheckbox = find.descendant(
        of: find
            .ancestor(
              of: find.text('4K sector alignment'),
              matching: find.byType(GestureDetector),
            )
            .first,
        matching: find.byType(Checkbox),
      );
      expect(tester.widget<Checkbox>(align4kCheckbox).value, isFalse);

      await tester.ensureVisible(find.text('4K sector alignment'));
      await tester.pumpAndSettle();
      await tester.tap(align4kCheckbox);
      await tester.pumpAndSettle();
      expect(tester.widget<Checkbox>(align4kCheckbox).value, isTrue);

      final confirmFinder = find.widgetWithText(FilledButton, 'Confirm');
      await tester.ensureVisible(confirmFinder);
      await tester.pumpAndSettle();
      await tester.tap(confirmFinder);
      await tester.pumpAndSettle();

      expect(confirmed?.flashVia, 'dd-boot-root');
      expect(confirmed?.sectorSize, 4096);
    },
  );

  testWidgets(
    'device dialog places 4K alignment option below required files',
    (tester) async {
      setDesktopWindowSize(tester);

      await tester.pumpWidget(
        ProviderScope(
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

      await tester.scrollUntilVisible(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('Radxa Cubie A7A'),
        ),
        120,
        scrollable: find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('Radxa Cubie A7A'),
        ),
      );
      await tester.pumpAndSettle();

      final requiredFilesFinder = find.text('Required files');
      final align4kFinder = find.text('4K sector alignment');
      final confirmFinder = find.widgetWithText(FilledButton, 'Confirm');

      expect(requiredFilesFinder, findsOneWidget);
      expect(align4kFinder, findsOneWidget);
      expect(
        tester.getTopLeft(align4kFinder).dy,
        greaterThan(tester.getBottomLeft(requiredFilesFinder).dy),
      );
      expect(
        tester.getTopLeft(confirmFinder).dy,
        greaterThan(tester.getBottomLeft(align4kFinder).dy),
      );
    },
  );

  testWidgets(
    'device dialog shows verify files option only in Online mode and tracks toggle',
    (tester) async {
      setDesktopWindowSize(tester);
      SelectedDevice? confirmed;

      Finder verifyCheckboxFinder() => find.descendant(
        of: find
            .ancestor(
              of: find.text('Verify file checksums'),
              matching: find.byType(GestureDetector),
            )
            .first,
        matching: find.byType(Checkbox),
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: buildAppTheme(),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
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

      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('VisionFive 2'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Verify file checksums'), findsOneWidget);
      expect(tester.widget<Checkbox>(verifyCheckboxFinder()).value, isTrue);

      await tester.tap(verifyCheckboxFinder());
      await tester.pumpAndSettle();
      expect(tester.widget<Checkbox>(verifyCheckboxFinder()).value, isFalse);

      await tester.tap(find.text('Local'));
      await tester.pumpAndSettle();
      expect(find.text('Verify file checksums'), findsNothing);

      await tester.tap(find.text('Online'));
      await tester.pumpAndSettle();
      expect(find.text('Verify file checksums'), findsOneWidget);
      expect(tester.widget<Checkbox>(verifyCheckboxFinder()).value, isFalse);

      // Switching to a different SoC resets verifyFiles to true and hides when needsImage is false.
      await tester.scrollUntilVisible(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('Radxa ROCK 5'),
        ),
        120,
        scrollable: find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('Radxa ROCK 5'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Verify file checksums'), findsOneWidget);
      expect(tester.widget<Checkbox>(verifyCheckboxFinder()).value, isTrue);

      await tester.tap(find.text('RockUSB SPL Loader'));
      await tester.pumpAndSettle();
      expect(find.text('Verify file checksums'), findsNothing);

      await tester.tap(find.text('Disk Write (Root)'));
      await tester.pumpAndSettle();
      expect(find.text('Verify file checksums'), findsOneWidget);
      expect(tester.widget<Checkbox>(verifyCheckboxFinder()).value, isTrue);

      await tester.ensureVisible(find.text('Verify file checksums'));
      await tester.pumpAndSettle();
      await tester.tap(verifyCheckboxFinder());
      await tester.pumpAndSettle();
      final confirmFinder = find.widgetWithText(FilledButton, 'Confirm');
      await tester.ensureVisible(confirmFinder);
      await tester.pumpAndSettle();
      await tester.tap(confirmFinder);
      await tester.pumpAndSettle();

      expect(confirmed?.flashVia, 'dd-root');
      expect(confirmed?.verifyFiles, isFalse);
    },
  );

  testWidgets(
    'device dialog restores verifyFiles from selectionProvider and localizes in zh',
    (tester) async {
      setDesktopWindowSize(tester);
      const groups = MockRustLibApi.defaultGroups;
      final jh7110 = groups.firstWhere((g) => g.soc == 'jh7110');
      SelectedDevice? confirmed;
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(selectionProvider.notifier).selectDevice(
            SelectedDevice(
              group: jh7110,
              model: 'visionfive-2',
              flashVia: 'dd-whole',
              verifyFiles: false,
            ),
          );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: buildAppTheme(),
            locale: const Locale('zh'),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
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

      expect(find.text('启用文件校验'), findsOneWidget);
      final zhVerifyCheckbox = find.descendant(
        of: find
            .ancestor(
              of: find.text('启用文件校验'),
              matching: find.byType(GestureDetector),
            )
            .first,
        matching: find.byType(Checkbox),
      );
      expect(tester.widget<Checkbox>(zhVerifyCheckbox).value, isFalse);

      await tester.tap(find.widgetWithText(FilledButton, '确认'));
      await tester.pumpAndSettle();
      expect(confirmed?.verifyFiles, isFalse);
    },
  );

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

      final statuses = (await core
              .flash(device: device, target: target)
              .toList())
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
          ProviderScope(
            child: DeepinPortsInstallerApp(locale: locale),
          ),
        );
        await tester.pumpAndSettle();

        final isZh = locale.languageCode == 'zh';
        await tester.tap(find.text(isZh ? '选择设备' : 'Select device'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(CustomScrollView),
            matching: find.text(isZh ? '昉·星光 2' : 'VisionFive 2'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(FilledButton, isZh ? '确认' : 'Confirm'),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text(isZh ? '选择目标' : 'Select target'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Mock USB Drive'));
        await tester.pumpAndSettle();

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
    'window close while idle proceeds immediately without confirmation dialog',
    (tester) async {
      setDesktopWindowSize(tester);
      final fakeWindow = _FakeWindow();

      await tester.pumpWidget(
        ProviderScope(
          child: DeepinPortsInstallerApp(window: fakeWindow),
        ),
      );
      await tester.pumpAndSettle();

      final request = _FakeEventRequest();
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
      final fakeWindow = _FakeWindow();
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
        ProviderScope(
          child: DeepinPortsInstallerApp(window: fakeWindow),
        ),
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

      await tester.tap(find.text('Select target'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mock USB Drive'));
      await tester.pumpAndSettle();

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
      final keepRequest = _FakeEventRequest();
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
      final exitRequest = _FakeEventRequest();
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
      expect(
        container.read(flashProvider)?.phase,
        FlashPhase.cancelled,
      );
    },
  );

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
        ProviderScope(
          child: DeepinPortsInstallerApp(),
        ),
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

      await tester.tap(find.text('Select target'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mock USB Drive'));
      await tester.pumpAndSettle();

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
}
