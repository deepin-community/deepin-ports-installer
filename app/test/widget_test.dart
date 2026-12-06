import 'dart:async';
import 'dart:ui';

import 'package:deepin_ports_installer/app.dart';
import 'package:deepin_ports_installer/core/error/app_error.dart';
import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/core/models/flash_state.dart';
import 'package:deepin_ports_installer/core/models/target.dart';
import 'package:deepin_ports_installer/core/repository/installer_core.dart';
import 'package:deepin_ports_installer/core/state/installer_providers.dart';
import 'package:deepin_ports_installer/features/device_identify/device_identify_content.dart';
import 'package:deepin_ports_installer/features/home/widgets/flash_progress_bar.dart';
import 'package:deepin_ports_installer/features/target_select/target_select_content.dart';
import 'package:deepin_ports_installer/l10n/app_localizations.dart';
import 'package:deepin_ports_installer/l10n/catalog_l10n.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:deepin_ports_installer/widgets/app_dialog.dart';
import 'package:deepin_ports_installer/widgets/help_bubble_icon.dart';
import 'package:flutter_confetti/flutter_confetti.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:result_dart/result_dart.dart';
import 'package:window_manager/window_manager.dart';

import 'helpers/mock_installer_core.dart';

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

  final List<AsyncAppResult<List<TargetDeviceDto>> Function()> _results;
  final _delegate = const MockInstallerCore();
  int calls = 0;

  @override
  AsyncAppResult<List<DeviceGroupDto>> listDeviceGroups() =>
      _delegate.listDeviceGroups();

  @override
  AsyncAppResult<List<ImageDto>> listImages({
    required DeviceArchDto arch,
    required String soc,
  }) => _delegate.listImages(arch: arch, soc: soc);

  @override
  AsyncAppResult<List<TargetDeviceDto>> listTargets() {
    final index = calls < _results.length ? calls : _results.length - 1;
    calls++;
    return _results[index]();
  }

  @override
  Stream<AppResult<FlashStatus>> flash({
    required ImageSource source,
    required TargetDeviceDto target,
  }) async* {}
}

class _StreamingFlashCore implements InstallerCore {
  _StreamingFlashCore(this._controller);

  final StreamController<AppResult<FlashStatus>> _controller;
  final _delegate = const MockInstallerCore();

  @override
  AsyncAppResult<List<DeviceGroupDto>> listDeviceGroups() =>
      _delegate.listDeviceGroups();

  @override
  AsyncAppResult<List<ImageDto>> listImages({
    required DeviceArchDto arch,
    required String soc,
  }) => _delegate.listImages(arch: arch, soc: soc);

  @override
  AsyncAppResult<List<TargetDeviceDto>> listTargets() =>
      _delegate.listTargets();

  @override
  Stream<AppResult<FlashStatus>> flash({
    required ImageSource source,
    required TargetDeviceDto target,
  }) => _controller.stream;
}

class _ScriptedImagesCore implements InstallerCore {
  _ScriptedImagesCore(this._results);

  final List<AsyncAppResult<List<ImageDto>> Function()> _results;
  final _delegate = const MockInstallerCore();
  int calls = 0;

  @override
  AsyncAppResult<List<DeviceGroupDto>> listDeviceGroups() =>
      _delegate.listDeviceGroups();

  @override
  AsyncAppResult<List<ImageDto>> listImages({
    required DeviceArchDto arch,
    required String soc,
  }) {
    final index = calls < _results.length ? calls : _results.length - 1;
    calls++;
    return _results[index]();
  }

  @override
  AsyncAppResult<List<TargetDeviceDto>> listTargets() =>
      _delegate.listTargets();

  @override
  Stream<AppResult<FlashStatus>> flash({
    required ImageSource source,
    required TargetDeviceDto target,
  }) => _delegate.flash(source: source, target: target);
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
            installerCoreProvider.overrideWithValue(const MockInstallerCore()),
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
            installerCoreProvider.overrideWithValue(const MockInstallerCore()),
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
    'device dialog restores flashVia, localImagePath, and extraFiles from initialSelection',
    (tester) async {
      setDesktopWindowSize(tester);
      final groups = (await const MockInstallerCore().listDeviceGroups())
          .getOrThrow();
      final th1520 = groups.firstWhere((g) => g.soc == 'th1520');
      final restored = SelectedDevice(
        group: th1520,
        model: 'licheepi-4a',
        flashVia: 'fastboot-th1520',
        localImagePath: '/tmp/th1520.tar.xz',
        extraFiles: const {'uboot': '/tmp/custom-uboot.bin'},
      );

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
                  initialSelection: restored,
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
          overrides: [
            installerCoreProvider.overrideWithValue(const MockInstallerCore()),
          ],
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

    // Trigger Flash! in preview mode.
    await tester.tap(find.text('Flash!'));
    await tester.pumpAndSettle();

    expect(find.byType(FlashProgressBar), findsOneWidget);
    expect(find.textContaining('Preview flash completed'), findsOneWidget);
  });

  testWidgets(
    'Step 2 filters targets by Step 1 flash method and clears incompatible targets',
    (tester) async {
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

      // Fastboot mode with only block drives connected -> shows Fastboot prompt.
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: buildAppTheme(),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SizedBox(
                width: 480,
                height: 320,
                child: TargetSelectContent(
                  targets: blockOnlyTargets,
                  requiredKind: TargetKindDto.fastboot,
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
      await tester.pumpWidget(
        ProviderScope(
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
                  targets: blockOnlyTargets,
                  requiredKind: TargetKindDto.rockusb,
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
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: buildAppTheme(),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SizedBox(
                width: 480,
                height: 320,
                child: TargetSelectContent(
                  targets: const [],
                  requiredKind: TargetKindDto.block,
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
        overrides: [
          installerCoreProvider.overrideWithValue(const MockInstallerCore()),
        ],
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
      final firstLoad = Completer<AppResult<List<TargetDeviceDto>>>();
      final core = _ScriptedTargetsCore([
        () => firstLoad.future,
        () async => const Failure(TargetScanError('lsblk unavailable')),
        () async => Success([
          mockTarget(
            id: '/dev/bus/usb/001/004',
            name: 'T-Head Fastboot (1234:5678)',
            description: 'Fastboot · /dev/bus/usb/001/004',
            sizeBytes: null,
            busType: 'USB',
            kind: TargetKindDto.fastboot,
          ),
        ]),
      ]);

      TargetDeviceDto? confirmed;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [installerCoreProvider.overrideWithValue(core)],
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
      firstLoad.complete(const Success([]));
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
      expect(core.calls, 3);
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
        isRemovable: true,
        isSystem: false,
        isReadOnly: false,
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
    'bottom flash progress bar shows live step and progress bubble on hover',
    (tester) async {
      setDesktopWindowSize(tester);
      final controller = StreamController<AppResult<FlashStatus>>();
      addTearDown(() {
        if (!controller.isClosed) {
          unawaited(controller.close());
        }
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            installerCoreProvider.overrideWithValue(
              _StreamingFlashCore(controller),
            ),
          ],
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
        const Success(
          FlashStatus(
            phase: FlashPhase.downloading,
            progress: 0.35,
            stepIndex: 2,
            totalSteps: 5,
            message: 'Downloading visionfive-2 image...',
          ),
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
        isNull,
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
      expect(find.text('Downloading visionfive-2 image...'), findsNothing);

      // Update stream while hovered -> bubble reflects live step & progress.
      controller.add(
        const Success(
          FlashStatus(
            phase: FlashPhase.writing,
            progress: 0.82,
            stepIndex: 5,
            totalSteps: 5,
            message: 'Writing visionfive-2 to /dev/sdb...',
          ),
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
      expect(find.text('Writing visionfive-2 to /dev/sdb...'), findsNothing);

      // Moving mouse away hides bubble.
      await mouse.moveTo(Offset.zero);
      await tester.pump();
      expect(find.text('5/5'), findsNothing);
      expect(find.text('82%'), findsNothing);

      // Complete flash -> controls re-enabled; SnackBar covers progress bar
      // and suppresses the hover bubble until dismissed.
      controller.add(
        const Success(
          FlashStatus(
            phase: FlashPhase.completed,
            progress: 1.0,
            stepIndex: 5,
            totalSteps: 5,
            message: 'Flash finished successfully.',
          ),
        ),
      );
      await controller.close();
      await tester.pumpAndSettle();

      expect(find.text('Flash!'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.text('Flash finished successfully.'),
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
      expect(find.text('Flash finished successfully.'), findsNothing);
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
          overrides: [
            installerCoreProvider.overrideWithValue(const MockInstallerCore()),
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
    'device dialog restores selected onlineImage from initialSelection',
    (tester) async {
      setDesktopWindowSize(tester);
      const core = MockInstallerCore();
      final groups = (await core.listDeviceGroups()).getOrThrow();
      final jh7110 = groups.firstWhere((g) => g.soc == 'jh7110');
      final images = (await core.listImages(
        arch: DeviceArchDto.riscv,
        soc: 'jh7110',
      )).getOrThrow();
      final olderImage = images.last;
      SelectedDevice? confirmed;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [installerCoreProvider.overrideWithValue(core)],
          child: MaterialApp(
            theme: buildAppTheme(),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SizedBox(
                width: 672,
                height: 384,
                child: DeviceIdentifyContent(
                  initialSelection: SelectedDevice(
                    group: jh7110,
                    model: 'visionfive-2',
                    flashVia: 'dd-whole',
                    onlineImage: olderImage,
                  ),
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
            installerCoreProvider.overrideWithValue(const MockInstallerCore()),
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
      final firstLoad = Completer<AppResult<List<ImageDto>>>();
      final core = _ScriptedImagesCore([
        () => firstLoad.future,
        () async => const Failure(CatalogError('index unavailable')),
        () async => const Success(<ImageDto>[]),
        () async => Success([
          mockImage(
            arch: DeviceArchDto.riscv,
            device: 'jh7110',
            variant: '25-crimson-preview',
            sizeBytes: 3652822392,
            date: '20250603-113217',
            link: 'https://example.com/jh7110.tar.xz',
          ),
        ]),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            installerCoreProvider.overrideWithValue(core),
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
      firstLoad.complete(const Failure(CatalogError('network timeout')));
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
        overrides: [
          installerCoreProvider.overrideWithValue(const MockInstallerCore()),
        ],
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
          overrides: [
            installerCoreProvider.overrideWithValue(const MockInstallerCore()),
          ],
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
          overrides: [
            installerCoreProvider.overrideWithValue(const MockInstallerCore()),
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
      final slowTargets = Completer<AppResult<List<TargetDeviceDto>>>();
      final core = _ScriptedTargetsCore([() => slowTargets.future]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [installerCoreProvider.overrideWithValue(core)],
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

      slowTargets.complete(
        Success([
          mockTarget(
            id: '/dev/sdb',
            name: 'Slow USB Drive',
            description: '/dev/sdb',
            sizeBytes: 32000000000,
            busType: 'USB',
          ),
        ]),
      );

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
          overrides: [
            installerCoreProvider.overrideWithValue(const MockInstallerCore()),
          ],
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
          overrides: [
            installerCoreProvider.overrideWithValue(const MockInstallerCore()),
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

  test(
    'every catalog platform and model has EN and ZH localizations',
    () async {
      final groups = (await const MockInstallerCore().listDeviceGroups())
          .getOrThrow();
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

  testWidgets(
    'device browser supports searching by localized platform and model',
    (tester) async {
      setDesktopWindowSize(tester);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            installerCoreProvider.overrideWithValue(const MockInstallerCore()),
          ],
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

      // Search by localized Chinese model name.
      await tester.enterText(find.byType(TextField), '星光');
      await tester.pumpAndSettle();
      expect(find.text('赛昉 JH7110'), findsOneWidget);
      expect(find.text('昉·星光 2'), findsOneWidget);
      expect(find.text('Milk-V Mars'), findsNothing);

      // Search by localized Chinese platform name.
      await tester.enterText(find.byType(TextField), '瑞芯微');
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('瑞芯微'),
        ),
        findsOneWidget,
      );
      expect(find.text('瑞莎 ROCK 5'), findsOneWidget);
      expect(find.text('其他瑞芯微设备'), findsOneWidget);
    },
  );

  testWidgets(
    'HomePage, dialogs, and panes localize all UI strings in zh locale',
    (tester) async {
      setDesktopWindowSize(tester);
      final core = _ScriptedTargetsCore([
        () async => const Failure(TargetScanError('lsblk 不可用')),
        () async => Success([
          mockTarget(
            id: '/dev/sdb',
            name: 'USB Drive',
            description: '/dev/sdb',
            sizeBytes: 32000000000,
            busType: 'USB',
          ),
        ]),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [installerCoreProvider.overrideWithValue(core)],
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
      final controller = StreamController<AppResult<FlashStatus>>();
      addTearDown(() {
        if (!controller.isClosed) {
          unawaited(controller.close());
        }
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            installerCoreProvider.overrideWithValue(
              _StreamingFlashCore(controller),
            ),
          ],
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
        const Success(
          FlashStatus(
            phase: FlashPhase.completed,
            progress: 1.0,
            stepIndex: 5,
            totalSteps: 5,
            message: 'Flash finished successfully.',
          ),
        ),
      );
      await controller.close();
      await tester.pump();
      await tester.pump();

      expect(find.byType(Confetti), findsNWidgets(2));
      expect(find.text('Flash finished successfully.'), findsOneWidget);

      await tester.pumpAndSettle();
      expect(find.byType(Confetti), findsNothing);
    },
  );

  testWidgets('does not launch confetti when flash fails', (tester) async {
    setDesktopWindowSize(tester);
    final controller = StreamController<AppResult<FlashStatus>>();
    addTearDown(() {
      if (!controller.isClosed) {
        unawaited(controller.close());
      }
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          installerCoreProvider.overrideWithValue(
            _StreamingFlashCore(controller),
          ),
        ],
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

    controller.add(const Failure(FlashError('Write failed on /dev/sdb')));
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
          overrides: [
            installerCoreProvider.overrideWithValue(const MockInstallerCore()),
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
          overrides: [
            installerCoreProvider.overrideWithValue(const MockInstallerCore()),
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
          overrides: [
            installerCoreProvider.overrideWithValue(const MockInstallerCore()),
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
    'device dialog restores verifyFiles from initialSelection and localizes in zh',
    (tester) async {
      setDesktopWindowSize(tester);
      final groups = (await const MockInstallerCore().listDeviceGroups())
          .getOrThrow();
      final jh7110 = groups.firstWhere((g) => g.soc == 'jh7110');
      SelectedDevice? confirmed;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            installerCoreProvider.overrideWithValue(const MockInstallerCore()),
          ],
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
                  initialSelection: SelectedDevice(
                    group: jh7110,
                    model: 'visionfive-2',
                    flashVia: 'dd-whole',
                    verifyFiles: false,
                  ),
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

  test('preview flash skips verifying phase when verifyFiles is false', () async {
    const core = MockInstallerCore(flashTickInterval: Duration.zero);
    final groups = (await core.listDeviceGroups()).getOrThrow();
    final jh7110 = groups.firstWhere((g) => g.soc == 'jh7110');
    final target = (await core.listTargets()).getOrThrow().firstWhere(
      (t) => t.kind == TargetKindDto.block,
    );
    final device = SelectedDevice(
      group: jh7110,
      model: 'visionfive-2',
      flashVia: 'dd-whole',
      verifyFiles: false,
    );

    final statuses = (await core
            .flash(source: CatalogDeviceSource(device), target: target)
            .toList())
        .map((e) => e.getOrThrow())
        .toList();

    expect(statuses.any((s) => s.phase == FlashPhase.verifying), isFalse);
    expect(statuses.last.totalSteps, 5);
    expect(statuses.last.stepIndex, 5);
    expect(statuses.last.phase, FlashPhase.completed);
    expect(statuses.last.message, contains('verification skipped'));
  });

  for (final (locale, expectedMessage) in [
    (const Locale('en'), 'Flashed VisionFive 2 to Mock USB Drive.'),
    (const Locale('zh'), '已将 昉·星光 2 刷写至 Mock USB Drive。'),
  ]) {
    testWidgets(
      'HomePage formats localized completion SnackBar when completed message is empty (${locale.languageCode})',
      (tester) async {
        setDesktopWindowSize(tester);
        final controller = StreamController<AppResult<FlashStatus>>();
        addTearDown(() {
          if (!controller.isClosed) {
            unawaited(controller.close());
          }
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              installerCoreProvider.overrideWithValue(
                _StreamingFlashCore(controller),
              ),
            ],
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
          const Success(
            FlashStatus(
              phase: FlashPhase.completed,
              progress: 1.0,
              stepIndex: 4,
              totalSteps: 4,
              message: '',
            ),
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
}
