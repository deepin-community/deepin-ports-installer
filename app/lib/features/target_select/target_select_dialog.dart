import 'package:material_ui/material_ui.dart';

import '../../core/models/target.dart';
import '../../widgets/app_dialog.dart';
import 'target_select_content.dart';

const double _targetDialogWidth = 480;
const double _targetDialogHeight = 320;

/// Opens a target selection dialog for choosing a removable drive or USB
/// flashing target.
Future<TargetDevice?> showTargetSelectDialog(
  BuildContext context, {
  TargetKind? requiredKind,
}) {
  return showAppDialog<TargetDevice>(
    context: context,
    width: _targetDialogWidth,
    height: _targetDialogHeight,
    barrierLabel: 'Close target selection dialog',
    contentBuilder: (dialogContext) => TargetSelectContent(
      requiredKind: requiredKind,
      onCancel: () => Navigator.of(dialogContext).pop(),
      onConfirm: (target) => Navigator.of(dialogContext).pop(target),
    ),
  );
}

/// Dialog wrapper pairing [AppDialog] with [TargetSelectContent].
class TargetSelectDialog extends StatelessWidget {
  const TargetSelectDialog({
    super.key,
    this.targets,
    this.initialSelection,
    this.requiredKind,
  });

  final List<TargetDevice>? targets;
  final TargetDevice? initialSelection;
  final TargetKind? requiredKind;

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      width: _targetDialogWidth,
      height: _targetDialogHeight,
      child: TargetSelectContent(
        targets: targets,
        initialSelection: initialSelection,
        requiredKind: requiredKind,
        onCancel: () => Navigator.of(context).pop(),
        onConfirm: (target) => Navigator.of(context).pop(target),
      ),
    );
  }
}
