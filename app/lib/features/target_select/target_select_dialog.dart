import 'package:deepin_ports_installer/core/models/target.dart';
import 'package:deepin_ports_installer/features/target_select/target_select_content.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/widgets/app_dialog.dart';
import 'package:material_ui/material_ui.dart';

const double _targetDialogWidth = 480;
const double _targetDialogHeight = 320;

/// Opens a target selection dialog for choosing a removable drive or USB
/// flashing target.
Future<TargetDeviceDto?> showTargetSelectDialog(BuildContext context) {
  return showAppDialog<TargetDeviceDto>(
    context: context,
    width: _targetDialogWidth,
    height: _targetDialogHeight,
    barrierLabel: context.l10n.closeTargetDialogLabel,
    contentBuilder: (dialogContext) => TargetSelectContent(
      onConfirm: (target) => Navigator.of(dialogContext).pop(target),
    ),
  );
}
