import 'dart:math' as math;

import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/features/device_identify/widgets/device_options_body.dart';
import 'package:deepin_ports_installer/l10n/app_localizations.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Right-hand split-pane configuration view for selecting online/local image
/// source, flash method, required extra files, and confirming selection.
class DeviceOptionsPane extends StatelessWidget {
  const DeviceOptionsPane({
    super.key,
    required this.hasDevice,
    required this.methods,
    required this.activeMethod,
    required this.useLocalImage,
    required this.asyncImages,
    required this.selectedOnlineImage,
    required this.localImagePath,
    required this.localImageIssue,
    required this.sectorSize,
    required this.verifyFiles,
    required this.extraFiles,
    required this.extraIssues,
    required this.isPickingFile,
    required this.canConfirm,
    required this.onSelectOnlineImage,
    required this.onRetryImages,
    required this.onSelectMethod,
    required this.onSelectSectorSize,
    required this.onToggleVerifyFiles,
    required this.onPickLocalImage,
    required this.onClearLocalImage,
    required this.onPickExtraFile,
    required this.onClearExtraFile,
    required this.onConfirm,
  });

  final bool hasDevice;
  final List<FlashMethodDto> methods;
  final FlashMethodDto? activeMethod;
  final bool useLocalImage;
  final AsyncValue<List<ImageDto>>? asyncImages;
  final ImageDto? selectedOnlineImage;
  final String? localImagePath;
  final FileCheckDto? localImageIssue;
  final int sectorSize;
  final bool verifyFiles;
  final Map<String, String> extraFiles;
  final Map<String, FileCheckDto> extraIssues;
  final bool isPickingFile;
  final bool canConfirm;
  final ValueChanged<ImageDto> onSelectOnlineImage;
  final VoidCallback onRetryImages;
  final ValueChanged<String> onSelectMethod;
  final ValueChanged<int> onSelectSectorSize;
  final ValueChanged<bool> onToggleVerifyFiles;
  final VoidCallback onPickLocalImage;
  final VoidCallback onClearLocalImage;
  final ValueChanged<ExtraRequirementDto> onPickExtraFile;
  final ValueChanged<ExtraRequirementDto> onClearExtraFile;
  final VoidCallback onConfirm;

  Widget _buildConfirmButton(AppLocalizations l10n) {
    return FilledButton(
      onPressed: canConfirm ? onConfirm : null,
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        shape: const RoundedRectangleBorder(),
      ),
      child: Text(l10n.confirmLabel),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;

    if (!hasDevice) {
      return ClipRect(
        child: Stack(
          children: [
            Positioned(
              right: -16,
              top: -24,
              child: IgnorePointer(
                child: Transform.rotate(
                  angle: 12 * math.pi / 180,
                  child: Icon(
                    Icons.devices,
                    size: 140,
                    color: palette.textFaint.withValues(alpha: 0.2),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Center(
                      child: Text(
                        l10n.selectDeviceToContinue,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          color: palette.textFaint,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.bottomRight,
                    child: _buildConfirmButton(l10n),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return DeviceOptionsBody(
      methods: methods,
      activeMethod: activeMethod,
      useLocalImage: useLocalImage,
      asyncImages: asyncImages,
      selectedOnlineImage: selectedOnlineImage,
      localImagePath: localImagePath,
      localImageIssue: localImageIssue,
      sectorSize: sectorSize,
      verifyFiles: verifyFiles,
      extraFiles: extraFiles,
      extraIssues: extraIssues,
      isPickingFile: isPickingFile,
      onSelectOnlineImage: onSelectOnlineImage,
      onRetryImages: onRetryImages,
      onSelectMethod: onSelectMethod,
      onSelectSectorSize: onSelectSectorSize,
      onToggleVerifyFiles: onToggleVerifyFiles,
      onPickLocalImage: onPickLocalImage,
      onClearLocalImage: onClearLocalImage,
      onPickExtraFile: onPickExtraFile,
      onClearExtraFile: onClearExtraFile,
      confirmButton: _buildConfirmButton(l10n),
    );
  }
}
