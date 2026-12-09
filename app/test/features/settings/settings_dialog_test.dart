import 'package:deepin_ports_installer/app.dart';
import 'package:deepin_ports_installer/features/settings/settings_content.dart';
import 'package:deepin_ports_installer/l10n/app_localizations.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:deepin_ports_installer/widgets/app_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/mock_rust_api.dart';
import '../../helpers/widget_test_helpers.dart';

void main() {
  setUp(() => initMockRustApi());

  testWidgets(
    'top-right settings button opens dialog, switches between Settings and About, and closes on barrier tap',
    (tester) async {
      setDesktopWindowSize(tester);

      await tester.pumpWidget(
        ProviderScope(
          child: DeepinPortsInstallerApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.menu_rounded), findsOneWidget);
      await tester.tap(find.byTooltip('Menu'));
      await tester.pumpAndSettle();

      expect(find.byType(AppDialog), findsOneWidget);
      expect(find.byType(SettingsContent), findsOneWidget);

      final inDialog = find.byType(SettingsContent);
      expect(
        find.descendant(of: inDialog, matching: find.text('Settings')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: inDialog, matching: find.text('About')),
        findsOneWidget,
      );

      // Settings starts empty without About content.
      expect(find.text(sourceRepositoryUrl), findsNothing);
      expect(
        find.text(
          'Flashing tool for installing deepin on RISC-V and ARM64 devices.',
        ),
        findsNothing,
      );

      // Switch to About.
      await tester.tap(
        find.descendant(of: inDialog, matching: find.text('About')),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: inDialog, matching: find.byType(SvgPicture)),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: inDialog,
          matching: find.text('Deepin Ports Installer'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: inDialog,
          matching: find.text(
            'Flashing tool for installing deepin on RISC-V and ARM64 devices.',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: inDialog, matching: find.text('Source code')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: inDialog,
          matching: find.text(sourceRepositoryUrl),
        ),
        findsOneWidget,
      );

      // Switch back to Settings.
      await tester.tap(
        find.descendant(of: inDialog, matching: find.text('Settings')),
      );
      await tester.pumpAndSettle();

      expect(find.text(sourceRepositoryUrl), findsNothing);

      // Close by tapping the barrier outside the dialog.
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.byType(AppDialog), findsNothing);
    },
  );

  testWidgets('settings and about dialog localizes strings in zh locale', (
    tester,
  ) async {
    setDesktopWindowSize(tester);

    await tester.pumpWidget(
      ProviderScope(
        child: DeepinPortsInstallerApp(locale: const Locale('zh')),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byTooltip('菜单'), findsOneWidget);
    await tester.tap(find.byTooltip('菜单'));
    await tester.pumpAndSettle();

    final inDialog = find.byType(SettingsContent);
    expect(
      find.descendant(of: inDialog, matching: find.text('设置')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: inDialog, matching: find.text('关于')),
      findsOneWidget,
    );

    await tester.tap(
      find.descendant(of: inDialog, matching: find.text('关于')),
    );
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: inDialog,
        matching: find.text('Deepin Ports 安装器'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: inDialog,
        matching: find.text('用于为 RISC-V 和 ARM64 设备刷写 deepin 系统的安装工具。'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: inDialog, matching: find.text('源码地址')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: inDialog,
        matching: find.text(sourceRepositoryUrl),
      ),
      findsOneWidget,
    );
  });

  testWidgets('tapping source repository URL invokes onOpenUrl', (
    tester,
  ) async {
    setDesktopWindowSize(tester);
    final openedUris = <Uri>[];

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SizedBox(
            width: 540,
            height: 340,
            child: SettingsContent(
              initialSection: SettingsSection.about,
              onOpenUrl: (uri) async {
                openedUris.add(uri);
                return true;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text(sourceRepositoryUrl));
    await tester.pumpAndSettle();

    expect(openedUris, [Uri.parse(sourceRepositoryUrl)]);
  });
}
