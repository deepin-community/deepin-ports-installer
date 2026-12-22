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
class const DeviceOptionsPane({
  super.key,
  required final bool hasDevice,
  required final List<FlashMethodDto> methods,
  required final FlashMethodDto? activeMethod,
  required final ImageSourceMode sourceMode,
  required final AsyncValue<List<ImageDto>>? asyncImages,
  required final ImageDto? selectedOnlineImage,
  required final String? localImagePath,
  required final FileCheckDto? localImageIssue,
  required final Map<ArtifactRoleDto, String> customImageFiles,
  required final Map<ArtifactRoleDto, FileCheckDto> customImageIssues,
  required final int sectorSize,
  required final bool verifyFiles,
  required final Map<ArtifactRoleDto, String> extraFiles,
  required final Map<ArtifactRoleDto, FileCheckDto> extraIssues,
  required final bool isPickingFile,
  required final bool canConfirm,
  required final ValueChanged<ImageDto> onSelectOnlineImage,
  required final VoidCallback onRetryImages,
  required final ValueChanged<String> onSelectMethod,
  required final ValueChanged<int> onSelectSectorSize,
  required final ValueChanged<bool> onToggleVerifyFiles,
  required final VoidCallback onPickLocalImage,
  required final VoidCallback onClearLocalImage,
  required final VoidCallback onSelectCustomFiles,
  required final ValueChanged<FileRequirementDto> onPickCustomImageFile,
  required final ValueChanged<FileRequirementDto> onClearCustomImageFile,
  required final ValueChanged<FileRequirementDto> onPickExtraFile,
  required final ValueChanged<FileRequirementDto> onClearExtraFile,
  required final VoidCallback onConfirm,
}) extends StatelessWidget {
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
      sourceMode: sourceMode,
      asyncImages: asyncImages,
      selectedOnlineImage: selectedOnlineImage,
      localImagePath: localImagePath,
      localImageIssue: localImageIssue,
      customImageFiles: customImageFiles,
      customImageIssues: customImageIssues,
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
      onSelectCustomFiles: onSelectCustomFiles,
      onPickCustomImageFile: onPickCustomImageFile,
      onClearCustomImageFile: onClearCustomImageFile,
      onPickExtraFile: onPickExtraFile,
      onClearExtraFile: onClearExtraFile,
      confirmButton: _buildConfirmButton(l10n),
    );
  }
}
