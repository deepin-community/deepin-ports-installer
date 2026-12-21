import 'package:deepin_ports_installer/features/settings/widgets/about_pane.dart';
import 'package:deepin_ports_installer/features/settings/widgets/cache_settings_pane.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

export 'widgets/about_pane.dart'
    show ExternalUrlOpener, openExternalUrl, sourceRepositoryUrl;

/// Sections displayed in the two-pane Settings & About dialog.
enum SettingsSection { settings, about }

/// Split-pane content for the Settings & About dialog.
class SettingsContent extends StatefulWidget {
  const SettingsContent({
    super.key,
    this.initialSection = SettingsSection.settings,
    this.onOpenUrl,
  });

  final SettingsSection initialSection;
  final ExternalUrlOpener? onOpenUrl;

  @override
  State<SettingsContent> createState() => _SettingsContentState();
}

class _SettingsContentState extends State<SettingsContent> {
  late SettingsSection _activeSection = widget.initialSection;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;

    return Row(
      children: [
        SizedBox(
          width: 148,
          child: ColoredBox(
            color: palette.surface,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SettingsNavTile(
                  icon: Icons.settings_outlined,
                  label: l10n.settingsTabLabel,
                  isSelected: _activeSection == SettingsSection.settings,
                  onTap: () =>
                      setState(() => _activeSection = SettingsSection.settings),
                ),
                _SettingsNavTile(
                  icon: Icons.info_outline_rounded,
                  label: l10n.aboutTabLabel,
                  isSelected: _activeSection == SettingsSection.about,
                  onTap: () =>
                      setState(() => _activeSection = SettingsSection.about),
                ),
              ],
            ),
          ),
        ),
        VerticalDivider(width: 1, thickness: 1, color: palette.border),
        Expanded(
          child: ColoredBox(
            color: palette.canvas,
            child: switch (_activeSection) {
              SettingsSection.settings => const CacheSettingsPane(),
              SettingsSection.about => AboutPane(
                onOpenUrl: widget.onOpenUrl ?? openExternalUrl,
              ),
            },
          ),
        ),
      ],
    );
  }
}

class _SettingsNavTile extends StatelessWidget {
  const _SettingsNavTile({
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final foregroundColor = isSelected
        ? palette.primaryText
        : palette.textSecondary;

    return Material(
      color: isSelected ? palette.primarySoft : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        hoverColor: isSelected ? palette.primarySoft : palette.surfaceHover,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            children: [
              Icon(
                icon,
                size: 15,
                color: isSelected ? palette.primaryText : palette.textSoft,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: isSelected ? FontWeight.w500 : FontWeight.w400,
                    color: foregroundColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
