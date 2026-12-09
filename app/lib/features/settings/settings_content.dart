import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/flash_l10n.dart';
import '../../theme/app_theme.dart';

/// Canonical source repository URL shown on the About page.
const String sourceRepositoryUrl =
    'https://github.com/deepin-community/deepin-ports-installer';

/// Callback used to open an external URL in the user's browser.
typedef ExternalUrlOpener = Future<bool> Function(Uri url);

/// Launches [url] using the host OS's default URL handler.
Future<bool> openExternalUrl(Uri url) async {
  if (kIsWeb) return false;
  try {
    final (executable, args) = switch (Platform.operatingSystem) {
      'linux' => ('xdg-open', [url.toString()]),
      'windows' => ('rundll32', ['url.dll,FileProtocolHandler', url.toString()]),
      'macos' => ('open', [url.toString()]),
      _ => (null, const <String>[]),
    };
    if (executable == null) return false;
    await Process.start(executable, args, mode: ProcessStartMode.detached);
    return true;
  } on Object {
    return false;
  }
}

/// Sections displayed in the two-pane Settings & About dialog.
enum SettingsSection {
  settings,
  about,
}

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
                  onTap: () => setState(
                    () => _activeSection = SettingsSection.settings,
                  ),
                ),
                _SettingsNavTile(
                  icon: Icons.info_outline_rounded,
                  label: l10n.aboutTabLabel,
                  isSelected: _activeSection == SettingsSection.about,
                  onTap: () => setState(
                    () => _activeSection = SettingsSection.about,
                  ),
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
              SettingsSection.settings => const SizedBox.expand(),
              SettingsSection.about => _AboutPane(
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

class _AboutPane extends StatelessWidget {
  const _AboutPane({required this.onOpenUrl});

  final ExternalUrlOpener onOpenUrl;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;

    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: SvgPicture.asset(
                        'assets/logo.svg',
                        width: 44,
                        height: 44,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.appTitle,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              height: 1.3,
                              color: palette.textStrong,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            l10n.aboutDescription,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.5,
                              color: palette.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Divider(height: 1, thickness: 1, color: palette.border),
                const SizedBox(height: 12),
                Text(
                  l10n.aboutSourceCodeLabel,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: palette.textSoft,
                  ),
                ),
                const SizedBox(height: 4),
                _SourceUrlLink(
                  url: sourceRepositoryUrl,
                  onTap: () => onOpenUrl(Uri.parse(sourceRepositoryUrl)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SourceUrlLink extends StatefulWidget {
  const _SourceUrlLink({
    required this.url,
    required this.onTap,
  });

  final String url;
  final VoidCallback onTap;

  @override
  State<_SourceUrlLink> createState() => _SourceUrlLinkState();
}

class _SourceUrlLinkState extends State<_SourceUrlLink> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  widget.url,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.5,
                    color: palette.primaryText,
                    decoration: _hovered
                        ? TextDecoration.underline
                        : TextDecoration.none,
                    decorationColor: palette.primaryText,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.open_in_new_rounded,
                size: 14,
                color: palette.primaryText,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
