import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/core/state/installer_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:result_dart/result_dart.dart';

import '../../helpers/mock_rust_api.dart';
import '../../helpers/widget_test_helpers.dart';

void main() {
  setUp(() => initMockRustApi());

  testWidgets(
    'device dialog shows sector size 4K option for partitioned dd methods',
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

  testWidgets('device dialog places 4K alignment option below required files', (
    tester,
  ) async {
    setDesktopWindowSize(tester);

    await pumpDeviceIdentifyContent(tester);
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
  });

  testWidgets(
    'device dialog shows verify files option only for online images and tracks toggle',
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

      await pumpDeviceIdentifyContent(
        tester,
        onConfirm: (device) => confirmed = device,
        filePicker:
            ({
              String? dialogTitle,
              required List<String> allowedExtensions,
            }) async {
              return const Success(FilePicked('/tmp/local.tar.xz'));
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

      expect(find.text('Verify file checksums'), findsOneWidget);
      expect(tester.widget<Checkbox>(verifyCheckboxFinder()).value, isTrue);

      await tester.tap(verifyCheckboxFinder());
      await tester.pumpAndSettle();
      expect(tester.widget<Checkbox>(verifyCheckboxFinder()).value, isFalse);

      await pickLocalImageFromMenu(tester);
      expect(find.text('Verify file checksums'), findsNothing);

      await openImageSourceMenu(tester);
      await tester.tap(
        find.text('deepin-25-crimson-preview-20250603-113217.tar.xz'),
      );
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
              verifyFiles: false,
            ),
          );

      await pumpDeviceIdentifyContent(
        tester,
        container: container,
        locale: const Locale('zh'),
        onConfirm: (device) => confirmed = device,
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
}
