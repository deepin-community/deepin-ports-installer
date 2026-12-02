import 'package:material_ui/material_ui.dart';

import '../../core/models/device.dart';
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
    barrierLabel: 'Close device selection dialog',
    contentBuilder: (dialogContext) => DeviceIdentifyContent(
      onConfirm: (device) => Navigator.of(dialogContext).pop(device),
    ),
  );
}

/// Dialog wrapper pairing [AppDialog] with [DeviceIdentifyContent].
class DeviceIdentifyDialog extends StatelessWidget {
  const DeviceIdentifyDialog({
    super.key,
    this.groups,
    this.initialSelection,
  });

  final List<DeviceGroup>? groups;
  final SelectedDevice? initialSelection;

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      width: _deviceDialogWidth,
      height: _deviceDialogHeight,
      child: DeviceIdentifyContent(
        groups: groups,
        initialSelection: initialSelection,
        onConfirm: (device) => Navigator.of(context).pop(device),
      ),
    );
  }
}
