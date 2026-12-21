import 'package:deepin_ports_installer/core/error/app_error.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

class ManifestLoadingView extends StatelessWidget {
  const ManifestLoadingView({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(height: 12),
          Text(
            l10n.loadingManifestMessage,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: palette.textSoft),
          ),
        ],
      ),
    );
  }
}

class ManifestErrorView extends StatelessWidget {
  const ManifestErrorView({
    super.key,
    required this.error,
    required this.onRetry,
    required this.onContinueOffline,
  });

  final AppError error;
  final VoidCallback onRetry;
  final VoidCallback onContinueOffline;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_rounded, size: 28, color: palette.textFaint),
              const SizedBox(height: 10),
              Text(
                l10n.failedToLoadManifest(error.message),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: palette.textSoft),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(onPressed: onRetry, child: Text(l10n.retryLabel)),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: onContinueOffline,
                    child: Text(l10n.continueOfflineLabel),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
