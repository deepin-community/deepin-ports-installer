import 'package:deepin_ports_installer/core/models/target.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:deepin_ports_installer/widgets/app_dialog.dart';
import 'package:material_ui/material_ui.dart';

const double _mountedDialogWidth = 460;

/// Confirmation dialog shown before flashing a target with mounted partitions.
Future<bool?> showMountedTargetDialog(
  BuildContext context, {
  required TargetDeviceDto target,
}) {
  return showAppDialog<bool>(
    context: context,
    width: _mountedDialogWidth,
    barrierLabel: context.l10n.closeMountedTargetDialogLabel,
    contentBuilder: (_) => _MountedTargetDialogContent(target: target),
  );
}

class _MountedTargetDialogContent extends StatelessWidget {
  const _MountedTargetDialogContent({required this.target});

  final TargetDeviceDto target;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.mountedTargetConfirmTitle,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: palette.textStrong,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            l10n.mountedTargetConfirmMessage(
              target.name,
              target.formattedMountpoints,
            ),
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
                child: Text(l10n.cancelLabel),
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
                child: Text(l10n.mountedTargetConfirmAction),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
