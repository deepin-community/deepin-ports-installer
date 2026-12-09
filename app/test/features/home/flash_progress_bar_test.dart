import 'dart:async';
import 'dart:ui';

import 'package:deepin_ports_installer/app.dart';
import 'package:deepin_ports_installer/core/models/flash_state.dart';
import 'package:deepin_ports_installer/features/home/widgets/flash_progress_bar.dart';
import 'package:deepin_ports_installer/l10n/app_localizations.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/rust/api/flash.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/mock_rust_api.dart';
import '../../helpers/widget_test_helpers.dart';

void main() {
  setUp(() => initMockRustApi());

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

      await tester.pumpWidget(ProviderScope(child: DeepinPortsInstallerApp()));
      await tester.pumpAndSettle();

      await selectDefaultDeviceAndTarget(tester);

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
    'FlashProgressBar supports clickable error mode without hint text and hides bubble on tap',
    (tester) async {
      var tapCount = 0;

      Future<void> pumpFailedBar({
        required Locale locale,
        VoidCallback? onTap,
      }) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            locale: locale,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Column(
                children: [
                  const Spacer(),
                  FlashProgressBar(
                    status: const FlashStatus(
                      phase: FlashPhase.failed,
                      progress: 0.45,
                      stepIndex: 2,
                      totalSteps: 4,
                      message: 'Write failed on /dev/sdb',
                    ),
                    onTap: onTap,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      // Without onTap: uses basic cursor.
      await pumpFailedBar(locale: const Locale('en'));
      final mouseRegionFinder = find.descendant(
        of: find.byType(FlashProgressBar),
        matching: find.byType(MouseRegion),
      );
      expect(
        tester.widget<MouseRegion>(mouseRegionFinder.first).cursor,
        SystemMouseCursors.basic,
      );

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.byType(FlashProgressBar)));
      await tester.pumpAndSettle();

      expect(find.text('Failed'), findsOneWidget);
      expect(find.text('Click to view error details'), findsNothing);

      await mouse.moveTo(Offset.zero);
      await tester.pumpAndSettle();

      // With onTap (en): uses click cursor, shows no hint line, hides bubble on tap, invokes onTap.
      await pumpFailedBar(locale: const Locale('en'), onTap: () => tapCount++);
      expect(
        tester.widget<MouseRegion>(mouseRegionFinder.first).cursor,
        SystemMouseCursors.click,
      );

      await mouse.moveTo(tester.getCenter(find.byType(FlashProgressBar)));
      await tester.pumpAndSettle();
      expect(find.text('Failed'), findsOneWidget);
      expect(find.text('Click to view error details'), findsNothing);

      await tester.tap(find.byType(FlashProgressBar));
      await tester.pumpAndSettle();
      expect(tapCount, 1);
      expect(find.text('Failed'), findsNothing);
    },
  );
}
