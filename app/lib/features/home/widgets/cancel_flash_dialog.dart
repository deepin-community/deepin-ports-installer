import 'package:deepin_ports_installer/core/models/flash_state.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:deepin_ports_installer/widgets/app_dialog.dart';
import 'package:material_ui/material_ui.dart';

const double _cancelDialogWidth = 460;

/// Opens an app-styled confirmation dialog for cancelling an active flash
/// operation, optionally exiting the application after cancellation.
Future<bool?> showCancelFlashDialog(
  BuildContext context, {
  required FlashPhase phase,
  required bool exitApp,
}) {
  return showAppDialog<bool>(
    context: context,
    width: _cancelDialogWidth,
    barrierLabel: context.l10n.closeCancelDialogLabel,
    contentBuilder: (dialogContext) =>
        CancelFlashDialogContent(phase: phase, exitApp: exitApp),
  );
}

/// Content for the flash cancellation confirmation dialog.
class CancelFlashDialogContent extends StatelessWidget {
  const CancelFlashDialogContent({
    super.key,
    required this.phase,
    required this.exitApp,
  });

  final FlashPhase phase;
  final bool exitApp;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
    final isWriting =
        phase == FlashPhase.writing || phase == FlashPhase.syncing;

    final title = exitApp ? l10n.exitConfirmTitle : l10n.cancelConfirmTitle;
    final message = exitApp
        ? (isWriting ? l10n.exitConfirmWritingMessage : l10n.exitConfirmMessage)
        : (isWriting
              ? l10n.cancelConfirmWritingMessage
              : l10n.cancelConfirmMessage);
    final confirmLabel = exitApp
        ? l10n.exitConfirmStopAndExit
        : l10n.cancelConfirmStopFlashing;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: palette.textStrong,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            message,
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: palette.textMuted,
            ),
          ),
          const SizedBox(height: 20),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                style: TextButton.styleFrom(
                  foregroundColor: palette.textMuted,
                  shape: const RoundedRectangleBorder(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  textStyle: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                child: Text(l10n.exitConfirmKeepFlashing),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                style: FilledButton.styleFrom(
                  backgroundColor: palette.danger,
                  foregroundColor: palette.textInverse,
                  shape: const RoundedRectangleBorder(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  textStyle: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                child: Text(confirmLabel),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
