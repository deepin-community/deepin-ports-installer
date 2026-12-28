import 'dart:io';

import 'package:deepin_ports_installer/core/repository/rust_installer_core.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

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
      'windows' => (
        'rundll32',
        ['url.dll,FileProtocolHandler', url.toString()],
      ),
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

class const AboutPane({super.key, required final ExternalUrlOpener onOpenUrl})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
    final version = const RustInstallerCore().appVersion();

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
                          Wrap(
                            spacing: 6,
                            runSpacing: 2,
                            crossAxisAlignment: WrapCrossAlignment.center,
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
                              if (version.isNotEmpty)
                                Text(
                                  'v$version',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    height: 1.3,
                                    color: palette.textSoft,
                                  ),
                                ),
                            ],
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

class const _SourceUrlLink({
  required final String url,
  required final VoidCallback onTap,
}) extends StatefulWidget {
  @override
  State<_SourceUrlLink> createState() => _SourceUrlLinkState();
}

class _SourceUrlLinkState() extends State<_SourceUrlLink> {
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
