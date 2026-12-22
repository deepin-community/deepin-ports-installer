import 'dart:async';

import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/core/repository/rust_installer_core.dart';
import 'package:deepin_ports_installer/core/state/installer_providers.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:result_dart/result_dart.dart';

import '../../helpers/mock_rust_api.dart';
import '../../helpers/widget_test_helpers.dart';

void main() {
  setUp(() => initMockRustApi());

  testWidgets(
    'device dialog supports selecting an online image version and confirming it',
    (tester) async {
      setDesktopWindowSize(tester);
      SelectedDevice? confirmed;

      await pumpDeviceIdentifyContent(
        tester,
        onConfirm: (device) => confirmed = device,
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
      expect(find.text('25 预览版'), findsOneWidget);
      expect(
        find.text('deepin-25-crimson-preview-20250603-113217.tar.xz'),
        findsOneWidget,
      );
      expect(find.text('Latest'), findsOneWidget);
      expect(
        tester.widget<Text>(find.text('Latest')).style?.color,
        AppPalette.light.primaryText,
      );
      expect(find.text('2025-06-03 11:32:17 · 3.4 GiB'), findsOneWidget);

      // Open the version dropdown and pick the older 23-beige-preview build.
      await tester.tap(find.text('25 预览版'));
      await tester.pumpAndSettle();

      expect(find.text('23 预览版'), findsOneWidget);
      expect(find.text('2025-04-17 13:37:52 · 3.6 GiB'), findsOneWidget);
      expect(find.text('2025-01-16 16:30:34 · 3.5 GiB'), findsOneWidget);

      await tester.tap(find.text('23 预览版'));
      await tester.pumpAndSettle();

      expect(find.text('Latest'), findsNothing);
      expect(find.text('23 预览版'), findsOneWidget);
      expect(
        find.text('deepin-23-beige-preview-20250116-163034.tar.xz'),
        findsOneWidget,
      );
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
      final groups = core.listDeviceGroups();
      final jh7110 = groups.firstWhere((g) => g.soc == 'jh7110');
      final images = (await core.listImages(
        arch: DeviceArchDto.riscv,
        soc: 'jh7110',
      )).getOrThrow();
      final olderImage = images.last;
      SelectedDevice? confirmed;
      final container = ProviderContainer.test(
        retry: noProviderRetry,
        observers: const [AppProviderObserver()],
      );
      container
          .read(selectionProvider.notifier)
          .selectDevice(
            SelectedDevice(
              group: jh7110,
              model: 'visionfive-2',
              flashVia: 'dd-whole',
              onlineImage: olderImage,
            ),
          );

      await pumpDeviceIdentifyContent(
        tester,
        container: container,
        onConfirm: (device) => confirmed = device,
      );
      await tester.pumpAndSettle();

      expect(find.text('23 预览版'), findsOneWidget);
      expect(find.text('Latest'), findsNothing);

      await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
      await tester.pumpAndSettle();

      expect(confirmed?.onlineImage, olderImage);
    },
  );

  testWidgets(
    'online image selection persists across source switch, resets across SoCs, and hides when needsImage is false',
    (tester) async {
      setDesktopWindowSize(tester);
      SelectedDevice? confirmed;

      await pumpDeviceIdentifyContent(
        tester,
        onConfirm: (device) => confirmed = device,
        filePicker:
            ({
              String? dialogTitle,
              required List<String> allowedExtensions,
            }) async {
              final isLocalImage = dialogTitle == 'Select local image archive';
              return Success(
                FilePicked(
                  isLocalImage
                      ? '/tmp/local.tar.xz'
                      : '/tmp/rk35XX_spl_loader.bin',
                ),
              );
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

      // Pick older jh7110 image.
      await tester.tap(find.text('25 预览版'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('23 预览版'));
      await tester.pumpAndSettle();

      // Switch to a local file and back to the preserved online version.
      await pickLocalImageFromMenu(tester);
      expect(find.text('23 预览版'), findsNothing);
      expect(find.text('local.tar.xz'), findsOneWidget);

      await openImageSourceMenu(tester);
      await tester.tap(find.text('23 预览版'));
      await tester.pumpAndSettle();
      expect(find.text('23 预览版'), findsOneWidget);
      expect(find.text('Latest'), findsNothing);

      // Switching to another model within the same SoC preserves selection.
      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('Milk-V Mars'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('23 预览版'), findsOneWidget);

      // Switching to a different SoC (eic7700) resets to that SoC's latest version.
      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('EIC7700 EVB'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('25 预览版'), findsOneWidget);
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
      expect(find.text('25 预览版'), findsOneWidget);
      expect(find.text('Latest'), findsOneWidget);

      await tester.ensureVisible(find.text('RockUSB SPL Loader'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('RockUSB SPL Loader'));
      await tester.pumpAndSettle();

      expect(find.text('25 预览版'), findsNothing);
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

      await pumpDeviceIdentifyContent(
        tester,
        filePicker:
            ({
              String? dialogTitle,
              required List<String> allowedExtensions,
            }) async {
              return const Success(FilePicked('/tmp/fallback.tar.xz'));
            },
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

      await pickLocalImageFromMenu(tester);
      expect(tester.widget<FilledButton>(confirmFinder).onPressed, isNotNull);

      // Switching device resets to online mode and triggers a fresh load.
      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('EIC7700 EVB'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('25 预览版'), findsOneWidget);
      expect(tester.widget<FilledButton>(confirmFinder).onPressed, isNotNull);
    },
  );

  testWidgets('online image picker localizes labels and badge in zh locale', (
    tester,
  ) async {
    setDesktopWindowSize(tester);

    await pumpDeviceIdentifyContent(tester, locale: const Locale('zh'));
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
    expect(find.text('25 预览版'), findsOneWidget);
  });

  testWidgets(
    'online image picker loading state stays visible for minimum duration on fast async responses',
    (tester) async {
      setDesktopWindowSize(tester);

      await pumpDeviceIdentifyContent(tester);
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('VisionFive 2'),
        ),
      );
      await tester.pump();
      expect(find.text('Loading image versions...'), findsOneWidget);
      expect(find.text('25 预览版'), findsNothing);

      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('Loading image versions...'), findsOneWidget);
      expect(find.text('25 预览版'), findsNothing);

      await tester.pumpAndSettle();
      expect(find.text('25 预览版'), findsOneWidget);
    },
  );

  testWidgets(
    'online image dropdown fades in/out and rotates arrow icon smoothly',
    (tester) async {
      setDesktopWindowSize(tester);

      await pumpDeviceIdentifyContent(tester);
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
      await tester.tap(find.text('25 预览版'));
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
      await tester.tap(find.text('23 预览版'));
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
    'online image labels use metadata and unknown variants show only the file name',
    (tester) async {
      setDesktopWindowSize(tester);
      initMockRustApi(
        onListImages: (arch, soc) async => [
          mockImage(
            variant: '25-crimson-immutable',
            sizeBytes: 3652822392,
            date: '20250603-113217',
            isLatest: true,
          ),
          mockImage(
            variant: '25-beige-preview',
            sizeBytes: 3882766480,
            date: '20250417-133752',
          ),
          mockImage(
            variant: 'custom-build',
            sizeBytes: 3765128824,
            date: '20250116-163034',
          ),
        ],
      );

      await pumpDeviceIdentifyContent(tester);
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.text('VisionFive 2'),
        ),
      );
      await tester.pumpAndSettle();

      final immutableLabel = find.text('25 预览版 (磐石)');
      expect(immutableLabel, findsOneWidget);
      expect(
        tester.widget<Text>(immutableLabel).style?.color,
        AppPalette.light.success,
      );
      expect(find.text('Latest'), findsOneWidget);

      await tester.tap(immutableLabel);
      await tester.pumpAndSettle();

      final warningLabel = find.text('25 预览版 (仅供测试，更不稳定)');
      expect(warningLabel, findsOneWidget);
      expect(
        tester.widget<Text>(warningLabel).style?.color,
        AppPalette.light.warning,
      );

      final fallbackName = find.text(
        'deepin-custom-build-20250116-163034.tar.xz',
      );
      expect(fallbackName, findsOneWidget);
      expect(
        tester.widget<Text>(fallbackName).style?.color,
        AppPalette.light.textStrong,
      );
    },
  );
}
