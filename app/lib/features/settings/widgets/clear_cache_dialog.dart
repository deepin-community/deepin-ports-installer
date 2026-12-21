import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:deepin_ports_installer/widgets/app_dialog.dart';
import 'package:material_ui/material_ui.dart';

Future<bool?> showClearCacheDialog(
  BuildContext context, {
  required String formattedSize,
}) {
  return showAppDialog<bool>(
    context: context,
    width: 440,
    barrierLabel: context.l10n.closeClearCacheDialogLabel,
    contentBuilder: (_) =>
        ClearCacheDialogContent(formattedSize: formattedSize),
  );
}

class ClearCacheDialogContent extends StatelessWidget {
  const ClearCacheDialogContent({super.key, required this.formattedSize});

  final String formattedSize;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
    const buttonPadding = EdgeInsets.symmetric(horizontal: 14, vertical: 10);
    const buttonTextStyle = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w500,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.clearCacheConfirmTitle,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: palette.textStrong,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            l10n.clearCacheConfirmMessage(formattedSize),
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
                  padding: buttonPadding,
                  textStyle: buttonTextStyle,
                ),
                child: Text(l10n.cancelLabel),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                style: FilledButton.styleFrom(
                  backgroundColor: palette.danger,
                  foregroundColor: palette.textInverse,
                  shape: const RoundedRectangleBorder(),
                  padding: buttonPadding,
                  textStyle: buttonTextStyle,
                ),
                child: Text(l10n.clearCacheLabel),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
