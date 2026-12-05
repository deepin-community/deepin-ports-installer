import 'package:material_ui/material_ui.dart';

import '../../core/models/device.dart';
import '../../l10n/flash_l10n.dart';
import '../../widgets/app_dialog.dart';
import 'device_identify_content.dart';

const double _deviceDialogWidth = 672;
const double _deviceDialogHeight = 384;

/// Opens the split-pane device identification dialog and returns the confirmed
/// [SelectedDevice], or `null` if dismissed.
Future<SelectedDevice?> showDeviceIdentifyDialog(BuildContext context) {
  return showAppDialog<SelectedDevice>(
    context: context,
    width: _deviceDialogWidth,
    height: _deviceDialogHeight,
    barrierLabel: context.l10n.closeDeviceDialogLabel,
    contentBuilder: (dialogContext) => DeviceIdentifyContent(
      onConfirm: (device) => Navigator.of(dialogContext).pop(device),
    ),
  );
}
