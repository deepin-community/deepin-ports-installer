import 'dart:async';
import 'dart:ui';

import 'package:deepin_ports_installer/app.dart';
import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/core/state/installer_providers.dart';
import 'package:deepin_ports_installer/features/device_identify/device_identify_content.dart';
import 'package:deepin_ports_installer/widgets/app_dialog.dart';
import 'package:deepin_ports_installer/widgets/help_bubble_icon.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:result_dart/result_dart.dart';

import '../../helpers/mock_rust_api.dart';
import '../../helpers/widget_test_helpers.dart';

void main() {
  setUp(() => initMockRustApi());

  testWidgets('device dialog supports tabs, search, and confirming selection', (
    tester,
  ) async {
    setDesktopWindowSize(tester);

    await tester.pumpWidget(
      testProviderScope(child: DeepinPortsInstallerApp()),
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
        matching: find.byIcon(Icons.devices),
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
        matching: find.byIcon(Icons.devices),
      ),
      findsNothing,
    );
    expect(find.text('sifive-u74'), findsNothing);
    expect(find.text('Platform'), findsNothing);
    expect(find.text('SoC'), findsNothing);
    expect(find.text('Flash method'), findsNothing);
    expect(find.text('dd-whole'), findsNothing);
    expect(find.text('Online'), findsNothing);
    expect(find.text('Local'), findsNothing);
    expect(find.text('Image version'), findsNothing);
    expect(find.text('25 预览版'), findsOneWidget);
    expect(find.text('Latest'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();

    expect(find.text('VisionFive 2'), findsOneWidget);
  });

  testWidgets(
    'device dialog supports switching flash methods and picking required files',
    (tester) async {
      setDesktopWindowSize(tester);
      final pickedTitles = <String?>[];
      final pickedExtensions = <List<String>?>[];
      final scriptedPaths = <String?>[
        '/tmp/rk3588_spl_loader_v1.15.bin',
        '/tmp/idbloader.img',
        '/tmp/u-boot.itb',
      ];
      SelectedDevice? confirmed;

      await pumpDeviceIdentifyContent(
        tester,
        onConfirm: (device) => confirmed = device,
        filePicker:
            ({
              String? dialogTitle,
              required List<String> allowedExtensions,
            }) async {
              pickedTitles.add(dialogTitle);
              pickedExtensions.add(allowedExtensions);
              final path = scriptedPaths.removeAt(0);
              if (path == null) return const Success(FilePickCancelled());
              return Success(FilePicked(path));
            },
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
      expect(find.text('Online'), findsNothing);
      expect(find.text('Local'), findsNothing);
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
        ArtifactRoleDto.idbloader: '/tmp/idbloader.img',
        ArtifactRoleDto.uboot: '/tmp/u-boot.itb',
      });
      expect(pickedTitles, hasLength(3));
      expect(pickedExtensions, [
        ['bin'],
        ['img'],
        ['bin', 'itb'],
      ]);
    },
  );

  testWidgets(
    'device dialog supports local image picking and scrollable 5-file k1 list',
    (tester) async {
      setDesktopWindowSize(tester);
      SelectedDevice? confirmed;
      List<String>? localImageExtensions;

      await pumpDeviceIdentifyContent(
        tester,
        onConfirm: (device) => confirmed = device,
        filePicker:
            ({
              String? dialogTitle,
              required List<String> allowedExtensions,
            }) async {
              localImageExtensions = allowedExtensions;
              return const Success(FilePicked('/tmp/deepin-jh7110.tar.xz'));
            },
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

      await openImageSourceMenu(tester);
      expect(find.text('Local image'), findsNothing);
      expect(find.text('Select local archive...'), findsOneWidget);
      expect(find.text('Custom image files'), findsOneWidget);
      expect(find.text('Select a local image to continue'), findsNothing);

      await tester.tap(find.text('Select local archive...'));
      await tester.pumpAndSettle();
      expect(find.text('deepin-jh7110.tar.xz'), findsOneWidget);
      expect(localImageExtensions, MockRustLibApi.defaultArchiveExtensions);

      await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
      await tester.pumpAndSettle();
      expect(confirmed?.model, 'visionfive-2');
      expect(confirmed?.flashVia, 'dd-whole');
      expect(confirmed?.localImagePath, '/tmp/deepin-jh7110.tar.xz');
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
        extraFiles: const {ArtifactRoleDto.uboot: '/tmp/custom-uboot.bin'},
      );
      final container = ProviderContainer.test(
        retry: noProviderRetry,
        observers: const [AppProviderObserver()],
      );
      container.read(selectionProvider.notifier).selectDevice(restored);

      await pumpDeviceIdentifyContent(tester, container: container);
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
    'device dialog flags unsupported restored files and disables confirm',
    (tester) async {
      setDesktopWindowSize(tester);
      final th1520 = MockRustLibApi.defaultGroups.firstWhere(
        (g) => g.soc == 'th1520',
      );
      final container = ProviderContainer.test(
        retry: noProviderRetry,
        observers: const [AppProviderObserver()],
      );
      container
          .read(selectionProvider.notifier)
          .selectDevice(
            SelectedDevice(
              group: th1520,
              model: 'licheepi-4a',
              flashVia: 'fastboot-th1520',
              localImagePath: '/tmp/image.txt',
              extraFiles: const {ArtifactRoleDto.uboot: '/tmp/u-boot.txt'},
            ),
          );

      await pumpDeviceIdentifyContent(tester, container: container);
      await tester.pumpAndSettle();

      expect(find.byTooltip('Unsupported file format'), findsNWidgets(2));
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Confirm'))
            .onPressed,
        isNull,
      );
    },
  );

  testWidgets(
    'device dialog waits for async content validation and reports invalid content',
    (tester) async {
      setDesktopWindowSize(tester);
      final pending = Completer<FileCheckDto>();
      final checks = <String>[];
      initMockRustApi(
        onCheckPackageFile: (path, via) {
          checks.add(path);
          return pending.future;
        },
      );

      await pumpDeviceIdentifyContent(
        tester,
        filePicker:
            ({
              String? dialogTitle,
              required List<String> allowedExtensions,
            }) async {
              return const Success(FilePicked('/tmp/deepin-jh7110.tar.xz'));
            },
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('VisionFive 2'),
        ),
      );
      await tester.pumpAndSettle();
      await pickLocalImageFromMenu(tester);

      expect(checks, ['/tmp/deepin-jh7110.tar.xz']);
      final confirmFinder = find.widgetWithText(FilledButton, 'Confirm');
      expect(tester.widget<FilledButton>(confirmFinder).onPressed, isNull);

      pending.complete(FileCheckDto.invalidContent);
      await tester.pumpAndSettle();
      expect(
        find.byTooltip('File content does not match its format'),
        findsOneWidget,
      );
      expect(tester.widget<FilledButton>(confirmFinder).onPressed, isNull);
    },
  );

  testWidgets(
    'device dialog ignores stale async validation after picking a new file',
    (tester) async {
      setDesktopWindowSize(tester);
      final first = Completer<FileCheckDto>();
      final second = Completer<FileCheckDto>();
      var checks = 0;
      final scripted = ['/tmp/first.tar.xz', '/tmp/second.tar.xz'];
      initMockRustApi(
        onCheckPackageFile: (path, via) =>
            (++checks == 1 ? first : second).future,
      );
      SelectedDevice? confirmed;

      await pumpDeviceIdentifyContent(
        tester,
        onConfirm: (device) => confirmed = device,
        filePicker:
            ({
              String? dialogTitle,
              required List<String> allowedExtensions,
            }) async {
              return Success(FilePicked(scripted.removeAt(0)));
            },
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('VisionFive 2'),
        ),
      );
      await tester.pumpAndSettle();
      await pickLocalImageFromMenu(tester);
      expect(find.text('first.tar.xz'), findsOneWidget);
      final confirmFinder = find.widgetWithText(FilledButton, 'Confirm');
      expect(tester.widget<FilledButton>(confirmFinder).onPressed, isNull);

      await pickLocalImageFromMenu(tester);
      expect(find.text('second.tar.xz'), findsOneWidget);

      second.complete(MockRustLibApi.validFileCheck);
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(confirmFinder).onPressed, isNotNull);

      first.complete(FileCheckDto.invalidContent);
      await tester.pumpAndSettle();
      expect(
        find.byTooltip('File content does not match its format'),
        findsNothing,
      );
      expect(tester.widget<FilledButton>(confirmFinder).onPressed, isNotNull);

      await tester.tap(confirmFinder);
      await tester.pumpAndSettle();
      expect(confirmed?.localImagePath, '/tmp/second.tar.xz');
    },
  );

  testWidgets(
    'device dialog localizes flash method names, hints, and role labels in zh locale',
    (tester) async {
      setDesktopWindowSize(tester);

      await pumpDeviceIdentifyContent(tester, locale: const Locale('zh'));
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

  testWidgets('DeviceIdentifyContent renders standalone without AppDialog', (
    tester,
  ) async {
    setDesktopWindowSize(tester);
    SelectedDevice? confirmed;

    await pumpDeviceIdentifyContent(
      tester,
      onConfirm: (device) => confirmed = device,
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
    'ISO flash method restricts picker to iso and hides custom image files',
    (tester) async {
      setDesktopWindowSize(tester);
      List<String>? pickedExtensions;
      String? pickedTitle;

      await pumpDeviceIdentifyContent(
        tester,
        filePicker:
            ({
              String? dialogTitle,
              required List<String> allowedExtensions,
            }) async {
              pickedTitle = dialogTitle;
              pickedExtensions = allowedExtensions;
              return const Success(FilePicked('/tmp/deepin.iso'));
            },
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'qemu-rv');
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('QEMU RISC-V'),
        ),
      );
      await tester.pumpAndSettle();

      await openImageSourceMenu(tester);
      expect(find.text('Select local ISO...'), findsOneWidget);
      expect(find.text('Select local archive...'), findsNothing);
      expect(find.text('Custom image files'), findsNothing);

      await tester.tap(find.text('Select local ISO...'));
      await tester.pumpAndSettle();
      expect(pickedTitle, 'Select local ISO image');
      expect(pickedExtensions, ['iso']);
      expect(find.text('deepin.iso'), findsOneWidget);
    },
  );

  testWidgets(
    'custom image files mode supports split boot/root selection, preservation, restoration, and flash request',
    (tester) async {
      setDesktopWindowSize(tester);
      final api = initMockRustApi();
      final scripted = ['/tmp/my-boot.ext4', '/tmp/my-root.ext4'];
      final pickedExtensions = <List<String>>[];
      SelectedDevice? confirmed;

      await pumpDeviceIdentifyContent(
        tester,
        onConfirm: (device) => confirmed = device,
        filePicker:
            ({
              String? dialogTitle,
              required List<String> allowedExtensions,
            }) async {
              pickedExtensions.add(allowedExtensions);
              return Success(FilePicked(scripted.removeAt(0)));
            },
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('EIC7700 EVB'),
        ),
      );
      await tester.pumpAndSettle();

      await openImageSourceMenu(tester);
      await tester.tap(find.text('Custom image files'));
      await tester.pumpAndSettle();

      expect(find.text('Required files'), findsOneWidget);
      expect(find.text('Boot Partition'), findsOneWidget);
      expect(find.text('Root Partition'), findsOneWidget);
      expect(find.text('Verify file checksums'), findsNothing);

      final confirmFinder = find.widgetWithText(FilledButton, 'Confirm');
      expect(tester.widget<FilledButton>(confirmFinder).onPressed, isNull);

      await tester.ensureVisible(find.text('Select *.boot.ext4'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select *.boot.ext4'));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(confirmFinder).onPressed, isNull);

      await tester.ensureVisible(find.text('Select *.root.ext4'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select *.root.ext4'));
      await tester.pumpAndSettle();

      // Switch dd-boot-root -> fastboot: custom split files stay intact.
      await tester.ensureVisible(find.text('Fastboot'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fastboot'));
      await tester.pumpAndSettle();
      expect(find.text('my-boot.ext4'), findsOneWidget);
      expect(find.text('my-root.ext4'), findsOneWidget);

      await tester.ensureVisible(confirmFinder);
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(confirmFinder).onPressed, isNotNull);
      await tester.tap(confirmFinder);
      await tester.pumpAndSettle();

      expect(pickedExtensions, [
        ['ext4'],
        ['ext4'],
      ]);
      expect(confirmed?.flashVia, 'fastboot');
      expect(confirmed?.onlineImage, isNull);
      expect(confirmed?.localImagePath, isNull);
      expect(confirmed?.customImageFiles, {
        ArtifactRoleDto.boot: '/tmp/my-boot.ext4',
        ArtifactRoleDto.root: '/tmp/my-root.ext4',
      });

      // Verify RustInstallerCore builds source: null + files: [boot, root].
      final container = ProviderContainer.test(
        retry: noProviderRetry,
        observers: const [AppProviderObserver()],
      );
      container.read(selectionProvider.notifier).selectDevice(confirmed!);
      container
          .read(selectionProvider.notifier)
          .selectTarget(MockRustLibApi.defaultTargets[2]);
      await container.read(flashProvider.notifier).startFlash();
      expect(api.flashRequests, hasLength(1));
      expect(api.flashRequests.single.source, isNull);
      expect(
        api.flashRequests.single.files.map((f) => (f.role, f.path)).toList(),
        [
          (ArtifactRoleDto.boot, '/tmp/my-boot.ext4'),
          (ArtifactRoleDto.root, '/tmp/my-root.ext4'),
        ],
      );

      // Re-opening restores custom image mode and files.
      await pumpDeviceIdentifyContent(tester, container: container);
      await tester.pumpAndSettle();
      expect(find.text('Custom image files'), findsOneWidget);
      expect(find.text('my-boot.ext4'), findsOneWidget);
      expect(find.text('my-root.ext4'), findsOneWidget);
    },
  );

  testWidgets(
    'package check reports localized invalid content and re-validates on method switch',
    (tester) async {
      setDesktopWindowSize(tester);
      final checkedVias = <FlashViaDto>[];
      initMockRustApi(
        onCheckPackageFile: (path, via) async {
          checkedVias.add(via);
          if (via == FlashViaDto.ddBootRoot) {
            return FileCheckDto.invalidContent;
          }
          return MockRustLibApi.validFileCheck;
        },
      );

      await pumpDeviceIdentifyContent(
        tester,
        locale: const Locale('zh'),
        filePicker:
            ({
              String? dialogTitle,
              required List<String> allowedExtensions,
            }) async {
              return const Success(FilePicked('/tmp/eic.tar.xz'));
            },
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('EIC7700 EVB'),
        ),
      );
      await tester.pumpAndSettle();

      await pickLocalImageFromMenu(tester, label: '选择本地镜像包...');
      expect(find.text('文件内容与格式不符'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '确认'))
            .onPressed,
        isNull,
      );

      // Switching flash method triggers re-validation for the new method.
      await tester.ensureVisible(find.text('Fastboot 刷写'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fastboot 刷写'));
      await tester.pumpAndSettle();
      expect(checkedVias, [FlashViaDto.ddBootRoot, FlashViaDto.fastboot]);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '确认'))
            .onPressed,
        isNotNull,
      );
    },
  );
}
