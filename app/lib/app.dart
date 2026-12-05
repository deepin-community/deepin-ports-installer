import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import 'features/home/home_page.dart';
import 'l10n/app_localizations.dart';
import 'l10n/flash_l10n.dart';
import 'theme/app_theme.dart';

class DeepinPortsInstallerApp extends StatelessWidget {
  // Non-const: holds an optional `ffi.Finalizable` Window override.
  // ignore: prefer_const_constructors_in_immutables
  DeepinPortsInstallerApp({
    super.key,
    this.window,
    this.locale,
  });

  final Window? window;
  final Locale? locale;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      onGenerateTitle: (context) => context.l10n.appTitle,
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      locale: locale,
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: HomePage(window: window),
    );
  }
}
