import 'package:material_ui/material_ui.dart';

import '../../core/models/target.dart';
import '../../l10n/flash_l10n.dart';
import '../../widgets/app_dialog.dart';
import 'target_select_content.dart';

const double _targetDialogWidth = 480;
const double _targetDialogHeight = 320;

/// Opens a target selection dialog for choosing a removable drive or USB
/// flashing target.
Future<TargetDeviceDto?> showTargetSelectDialog(
  BuildContext context, {
  TargetKindDto? requiredKind,
}) {
  return showAppDialog<TargetDeviceDto>(
    context: context,
    width: _targetDialogWidth,
    height: _targetDialogHeight,
    barrierLabel: context.l10n.closeTargetDialogLabel,
    contentBuilder: (dialogContext) => TargetSelectContent(
      requiredKind: requiredKind,
      onConfirm: (target) => Navigator.of(dialogContext).pop(target),
    ),
  );
}
