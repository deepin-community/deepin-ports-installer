import 'package:deepin_ports_installer/core/state/installer_providers.dart';
import 'package:deepin_ports_installer/features/home/home_page.dart';
import 'package:deepin_ports_installer/l10n/app_localizations.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

// Non-const: holds an optional `ffi.Finalizable` Window override.
// ignore: prefer_const_constructors_in_immutables
class DeepinPortsInstallerApp({
  super.key,
  final Window? window,
  final Locale? locale,
}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(configProvider.select((c) => c.themeMode));

    return MaterialApp(
      onGenerateTitle: (context) => context.l10n.appTitle,
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(brightness: Brightness.light),
      darkTheme: buildAppTheme(brightness: Brightness.dark),
      themeMode: themeMode,
      locale: locale,
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: HomePage(window: window),
    );
  }
}
