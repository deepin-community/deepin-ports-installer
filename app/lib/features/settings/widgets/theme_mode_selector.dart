import 'dart:async';

import 'package:deepin_ports_installer/core/state/installer_providers.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Three-option segmented control for selecting Light, Dark, or System theme.
class const ThemeModeSelector({super.key}) extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final l10n = context.l10n;
    final activeMode = ref.watch(configProvider.select((c) => c.themeMode));

    void selectMode(ThemeMode mode) {
      unawaited(ref.read(configProvider.notifier).setThemeMode(mode));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.themeSectionLabel,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: palette.textStrong,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          height: 34,
          decoration: BoxDecoration(
            border: Border.all(color: palette.borderStrong),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _ThemeModeSegment(
                  icon: Icons.light_mode_outlined,
                  label: l10n.themeModeLightLabel,
                  isSelected: activeMode == ThemeMode.light,
                  onTap: () => selectMode(ThemeMode.light),
                ),
              ),
              VerticalDivider(width: 1, thickness: 1, color: palette.border),
              Expanded(
                child: _ThemeModeSegment(
                  icon: Icons.dark_mode_outlined,
                  label: l10n.themeModeDarkLabel,
                  isSelected: activeMode == ThemeMode.dark,
                  onTap: () => selectMode(ThemeMode.dark),
                ),
              ),
              VerticalDivider(width: 1, thickness: 1, color: palette.border),
              Expanded(
                child: _ThemeModeSegment(
                  icon: Icons.brightness_auto_outlined,
                  label: l10n.themeModeSystemLabel,
                  isSelected: activeMode == ThemeMode.system,
                  onTap: () => selectMode(ThemeMode.system),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class const _ThemeModeSegment({
  required final IconData icon,
  required final String label,
  required final bool isSelected,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return Semantics(
      button: true,
      selected: isSelected,
      child: Material(
        color: isSelected ? palette.primarySoft : palette.canvas,
        child: InkWell(
          onTap: onTap,
          hoverColor: isSelected ? palette.primarySoft : palette.surfaceHover,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 14,
                  color: isSelected ? palette.primaryText : palette.textSoft,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: isSelected
                          ? FontWeight.w500
                          : FontWeight.w400,
                      color: isSelected
                          ? palette.primaryText
                          : palette.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
