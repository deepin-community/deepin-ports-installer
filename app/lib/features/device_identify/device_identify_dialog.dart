import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/features/device_identify/device_identify_content.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/widgets/app_dialog.dart';
import 'package:material_ui/material_ui.dart';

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
