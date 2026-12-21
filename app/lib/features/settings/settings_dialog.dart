import 'package:deepin_ports_installer/features/settings/settings_content.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/widgets/app_dialog.dart';
import 'package:material_ui/material_ui.dart';

const double _settingsDialogWidth = 540;
const double _settingsDialogHeight = 340;

/// Opens the two-pane Settings & About dialog.
Future<void> showSettingsDialog(
  BuildContext context, {
  SettingsSection initialSection = SettingsSection.settings,
  ExternalUrlOpener? onOpenUrl,
}) {
  return showAppDialog<void>(
    context: context,
    width: _settingsDialogWidth,
    height: _settingsDialogHeight,
    barrierLabel: context.l10n.closeSettingsDialogLabel,
    contentBuilder: (_) =>
        SettingsContent(initialSection: initialSection, onOpenUrl: onOpenUrl),
  );
}
