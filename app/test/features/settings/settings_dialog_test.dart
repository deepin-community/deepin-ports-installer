import 'package:deepin_ports_installer/app.dart';
import 'package:deepin_ports_installer/core/error/app_error.dart';
import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/core/models/flash_state.dart';
import 'package:deepin_ports_installer/core/state/installer_providers.dart';
import 'package:deepin_ports_installer/features/settings/settings_content.dart';
import 'package:deepin_ports_installer/features/settings/widgets/clear_cache_dialog.dart';
import 'package:deepin_ports_installer/l10n/app_localizations.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/rust/api/cache.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:deepin_ports_installer/widgets/app_dialog.dart';
import 'package:deepin_ports_installer/widgets/path_picker_field.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:result_dart/result_dart.dart';

import '../../helpers/mock_rust_api.dart';
import '../../helpers/widget_test_helpers.dart';

void main() {
  setUp(() => initMockRustApi());

  testWidgets(
    'top-right settings button opens dialog, switches between Settings and About, and closes on barrier tap',
    (tester) async {
      setDesktopWindowSize(tester);

      await tester.pumpWidget(
        testProviderScope(child: DeepinPortsInstallerApp()),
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

      // Settings shows cache controls without About content.
      expect(find.text(sourceRepositoryUrl), findsNothing);
      expect(
        find.text(
          'Flashing tool for installing deepin on RISC-V and ARM64 devices.',
        ),
        findsNothing,
      );
      expect(
        find.descendant(of: inDialog, matching: find.text('Theme')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: inDialog, matching: find.text('Light')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: inDialog, matching: find.text('Dark')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: inDialog, matching: find.text('System')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: inDialog, matching: find.text('Cache directory')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: inDialog,
          matching: find.text(MockRustLibApi.defaultConfig.cacheDir),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: inDialog, matching: find.text('No cached files.')),
        findsOneWidget,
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
          matching: find.text('deepin Ports Installer'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: inDialog, matching: find.text('Version 0.1.0')),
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
        find.descendant(of: inDialog, matching: find.text(sourceRepositoryUrl)),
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
      testProviderScope(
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
    expect(
      find.descendant(of: inDialog, matching: find.text('主题')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: inDialog, matching: find.text('浅色')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: inDialog, matching: find.text('深色')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: inDialog, matching: find.text('跟随系统')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: inDialog, matching: find.text('缓存目录')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: inDialog, matching: find.text('暂无缓存文件。')),
      findsOneWidget,
    );

    await tester.tap(find.descendant(of: inDialog, matching: find.text('关于')));
    await tester.pumpAndSettle();

    expect(
      find.descendant(of: inDialog, matching: find.text('deepin Ports 安装器')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: inDialog, matching: find.text('版本 0.1.0')),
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
      find.descendant(of: inDialog, matching: find.text(sourceRepositoryUrl)),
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

  group('Settings cache management', () {
    Future<void> openSettings(
      WidgetTester tester, {
      DirectoryPickerFn? directoryPicker,
      bool activeFlash = false,
    }) async {
      setDesktopWindowSize(tester);
      await tester.pumpWidget(
        testProviderScope(
          overrides: [
            if (directoryPicker != null)
              directoryPickerProvider.overrideWithValue(directoryPicker),
            if (activeFlash)
              flashProvider.overrideWith(_ActiveFlashNotifier.new),
          ],
          child: DeepinPortsInstallerApp(),
        ),
      );
      if (activeFlash) {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.byTooltip('Menu'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
      } else {
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Menu'));
        await tester.pumpAndSettle();
      }
    }

    testWidgets(
      'changes and resets cache directory and handles cancel and errors',
      (tester) async {
        const defaultDir = '/home/tester/.cache/deepin-ports-installer';
        const customDir = '/mnt/fast-ssd/ports-cache';
        var currentConfig = const ConfigDto(
          theme: ThemeModeDto.system,
          cacheDir: defaultDir,
          defaultCacheDir: defaultDir,
          configPath: '/home/tester/.config/deepin-ports-installer/config.toml',
          isCustomCacheDir: false,
        );
        var currentUsage = CacheUsageDto(
          sizeBytes: BigInt.from(2048),
          fileCount: BigInt.from(2),
        );
        var shouldFailSet = false;
        final api = initMockRustApi(
          onGetConfig: () => currentConfig,
          onGetCacheUsage: () async => currentUsage,
          onSetCacheDir: (path) async {
            if (shouldFailSet) throw Exception('permission denied');
            currentConfig = ConfigDto(
              theme: currentConfig.theme,
              cacheDir: path,
              defaultCacheDir: defaultDir,
              configPath: currentConfig.configPath,
              isCustomCacheDir: path != defaultDir,
            );
            currentUsage = CacheUsageDto(
              sizeBytes: BigInt.zero,
              fileCount: BigInt.zero,
            );
            return currentConfig;
          },
          onResetCacheDir: () async {
            currentConfig = ConfigDto(
              theme: currentConfig.theme,
              cacheDir: defaultDir,
              defaultCacheDir: defaultDir,
              configPath: currentConfig.configPath,
              isCustomCacheDir: false,
            );
            currentUsage = CacheUsageDto(
              sizeBytes: BigInt.from(2048),
              fileCount: BigInt.from(2),
            );
            return currentConfig;
          },
        );

        AppResult<FilePickOutcome> nextPickOutcome = const Success(
          FilePicked(customDir),
        );
        await openSettings(
          tester,
          directoryPicker: ({dialogTitle, initialDirectory}) async =>
              nextPickOutcome,
        );

        expect(find.text(defaultDir), findsOneWidget);
        expect(find.text('2 cached files using 2.0 KiB.'), findsOneWidget);
        expect(find.byIcon(Icons.close), findsNothing);

        // Cancelled directory picker leaves cache dir unchanged.
        nextPickOutcome = const Success(FilePickCancelled());
        await tester.tap(find.text(defaultDir));
        await tester.pumpAndSettle();
        expect(api.setCacheDirPaths, isEmpty);

        // Picker error and backend error surface inline feedback.
        nextPickOutcome = const Failure(FilePickError('Picker unavailable'));
        await tester.tap(find.text(defaultDir));
        await tester.pumpAndSettle();
        expect(find.text('Picker unavailable'), findsOneWidget);

        nextPickOutcome = const Success(FilePicked(customDir));
        shouldFailSet = true;
        await tester.tap(find.text(defaultDir));
        await tester.pumpAndSettle();
        expect(find.textContaining('permission denied'), findsOneWidget);
        expect(find.text(defaultDir), findsOneWidget);

        // Successful change updates directory, shows clear/reset icon, and clears usage.
        shouldFailSet = false;
        await tester.tap(find.text(defaultDir));
        await tester.pumpAndSettle();
        expect(api.setCacheDirPaths, [customDir, customDir]);
        expect(find.text(customDir), findsOneWidget);
        expect(find.text('Cache directory updated.'), findsOneWidget);
        expect(find.text('No cached files.'), findsOneWidget);
        expect(find.byTooltip('Reset to default'), findsOneWidget);

        await tester.tap(find.byIcon(Icons.close));
        await tester.pumpAndSettle();
        expect(api.resetCacheDirCalls, 1);
        expect(find.text(defaultDir), findsOneWidget);
        expect(find.byIcon(Icons.close), findsNothing);
        expect(find.text('Cache directory reset to default.'), findsOneWidget);
      },
    );

    testWidgets(
      'clears cache after confirmation and keeps cache when cancelled',
      (tester) async {
        var currentUsage = CacheUsageDto(
          sizeBytes: BigInt.from(3 * 1024 * 1024),
          fileCount: BigInt.one,
        );
        final api = initMockRustApi(
          onGetCacheUsage: () async => currentUsage,
          onClearCache: () async {
            currentUsage = CacheUsageDto(
              sizeBytes: BigInt.zero,
              fileCount: BigInt.zero,
            );
            return CacheClearResultDto(
              freedBytes: BigInt.from(3 * 1024 * 1024),
              removedFiles: BigInt.one,
            );
          },
        );

        await openSettings(tester);
        expect(find.text('1 cached file using 3.0 MiB.'), findsOneWidget);
        expect(find.byIcon(Icons.delete_outline_rounded), findsOneWidget);

        await tester.tap(find.byTooltip('Clear cache'));
        await tester.pumpAndSettle();
        expect(find.byType(ClearCacheDialogContent), findsOneWidget);

        await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
        await tester.pumpAndSettle();
        expect(api.clearCacheCalls, 0);
        expect(find.text('1 cached file using 3.0 MiB.'), findsOneWidget);

        await tester.tap(find.byTooltip('Clear cache'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(ClearCacheDialogContent),
            matching: find.widgetWithText(FilledButton, 'Clear cache'),
          ),
        );
        await tester.pumpAndSettle();

        expect(api.clearCacheCalls, 1);
        expect(find.text('No cached files.'), findsOneWidget);
        expect(find.text('Cleared 3.0 MiB of cached files.'), findsOneWidget);
        expect(
          tester
              .widget<IconButton>(
                find.widgetWithIcon(IconButton, Icons.delete_outline_rounded),
              )
              .onPressed,
          isNull,
        );
      },
    );

    testWidgets('disables cache controls while a flash operation is active', (
      tester,
    ) async {
      initMockRustApi(
        onGetConfig: () => const ConfigDto(
          theme: ThemeModeDto.system,
          cacheDir: '/tmp/custom-cache',
          defaultCacheDir: '/home/tester/.cache/deepin-ports-installer',
          configPath: '/home/tester/.config/deepin-ports-installer/config.toml',
          isCustomCacheDir: true,
        ),
        onGetCacheUsage: () async => CacheUsageDto(
          sizeBytes: BigInt.from(1024),
          fileCount: BigInt.one,
        ),
      );

      await openSettings(tester, activeFlash: true);

      expect(
        find.text(
          'Cache settings cannot be changed while flashing is in progress.',
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<PathPickerField>(find.byType(PathPickerField)).disabled,
        isTrue,
      );
      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.delete_outline_rounded),
            )
            .onPressed,
        isNull,
      );

      // Theme switching remains usable while flashing.
      await tester.tap(find.text('Dark'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.dark,
      );
    });

    testWidgets('shows error state and retries loading cache usage', (
      tester,
    ) async {
      var shouldFail = true;
      initMockRustApi(
        onGetCacheUsage: () async {
          if (shouldFail) throw Exception('io failed');
          return MockRustLibApi.defaultCacheUsage;
        },
      );

      await openSettings(tester);
      expect(
        find.textContaining('Failed to load cache settings:'),
        findsOneWidget,
      );

      // Theme switching remains usable even when cache usage fails to load.
      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.dark,
      );

      shouldFail = false;
      await tester.tap(find.widgetWithText(TextButton, 'Retry'));
      await tester.pumpAndSettle();

      expect(
        find.text(MockRustLibApi.defaultConfig.cacheDir),
        findsOneWidget,
      );
    });

    testWidgets(
      'displays image list count and handles manual refresh success and failure',
      (tester) async {
        var count = 120;
        var shouldFail = false;
        final api = initMockRustApi(
          onEnsureManifest: () async => ManifestStatusDto(
            fromCache: false,
            imageCount: BigInt.from(count),
          ),
          onRefreshManifest: () async {
            if (shouldFail) throw Exception('network timeout');
            count = 205;
            return ManifestStatusDto(
              fromCache: false,
              imageCount: BigInt.from(count),
            );
          },
        );

        await openSettings(tester);
        expect(find.text('Image list'), findsOneWidget);
        expect(find.text('120 online images available.'), findsOneWidget);

        await tester.tap(find.byTooltip('Refresh image list'));
        await tester.pumpAndSettle();
        expect(api.refreshManifestCalls, 1);
        expect(find.text('205 online images available.'), findsOneWidget);
        expect(find.text('Image list updated.'), findsOneWidget);

        shouldFail = true;
        await tester.tap(find.byTooltip('Refresh image list'));
        await tester.pumpAndSettle();
        expect(api.refreshManifestCalls, 2);
        expect(find.textContaining('network timeout'), findsOneWidget);
        expect(find.text('205 online images available.'), findsOneWidget);
      },
    );

    testWidgets(
      'switches between Light, Dark, and System theme modes and persists choice',
      (tester) async {
        final api = initMockRustApi();
        tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
        addTearDown(
          tester.platformDispatcher.clearPlatformBrightnessTestValue,
        );

        await openSettings(tester);
        final inDialog = find.byType(SettingsContent);

        MaterialApp app() =>
            tester.widget<MaterialApp>(find.byType(MaterialApp));
        ThemeData activeTheme() => Theme.of(tester.element(inDialog));

        // Defaults to System and tracks platform brightness (dark).
        expect(app().themeMode, ThemeMode.system);
        expect(activeTheme().brightness, Brightness.dark);
        expect(
          activeTheme().extension<AppPalette>()?.canvas,
          AppPalette.dark.canvas,
        );

        // Platform brightness changing to light updates the active theme.
        tester.platformDispatcher.platformBrightnessTestValue =
            Brightness.light;
        await tester.pumpAndSettle();
        expect(activeTheme().brightness, Brightness.light);
        expect(
          activeTheme().extension<AppPalette>()?.canvas,
          AppPalette.light.canvas,
        );

        // Selecting Dark overrides platform brightness and persists.
        await tester.tap(
          find.descendant(of: inDialog, matching: find.text('Dark')),
        );
        await tester.pumpAndSettle();
        expect(app().themeMode, ThemeMode.dark);
        expect(api.setThemeModeCalls, [ThemeModeDto.dark]);
        expect(activeTheme().brightness, Brightness.dark);
        expect(
          activeTheme().extension<AppPalette>()?.canvas,
          AppPalette.dark.canvas,
        );

        // Selecting Light forces light theme and persists.
        tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
        await tester.tap(
          find.descendant(of: inDialog, matching: find.text('Light')),
        );
        await tester.pumpAndSettle();
        expect(app().themeMode, ThemeMode.light);
        expect(api.setThemeModeCalls, [ThemeModeDto.dark, ThemeModeDto.light]);
        expect(activeTheme().brightness, Brightness.light);
        expect(
          activeTheme().extension<AppPalette>()?.canvas,
          AppPalette.light.canvas,
        );

        // Selecting System restores following the dark platform brightness.
        await tester.tap(
          find.descendant(of: inDialog, matching: find.text('System')),
        );
        await tester.pumpAndSettle();
        expect(app().themeMode, ThemeMode.system);
        expect(api.setThemeModeCalls, [
          ThemeModeDto.dark,
          ThemeModeDto.light,
          ThemeModeDto.system,
        ]);
        expect(activeTheme().brightness, Brightness.dark);
        expect(
          activeTheme().extension<AppPalette>()?.canvas,
          AppPalette.dark.canvas,
        );
      },
    );
  });
}

class _ActiveFlashNotifier() extends FlashNotifier {
  @override
  FlashStatus? build() => const FlashStatus(
    phase: FlashPhase.writing,
    progress: 0.5,
    stepIndex: 2,
    totalSteps: 3,
    message: '',
  );
}
