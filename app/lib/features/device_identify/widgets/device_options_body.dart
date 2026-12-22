import 'dart:math' as math;

import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/features/device_identify/widgets/flash_method_selector.dart';
import 'package:deepin_ports_installer/features/device_identify/widgets/image_source_picker.dart';
import 'package:deepin_ports_installer/features/device_identify/widgets/option_controls.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class const DeviceOptionsBody({
  super.key,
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
  required final Widget confirmButton,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
    final method = activeMethod;
    final showMethodSelector = methods.length > 1;
    final showImagePicker = method != null && method.needsImage;
    final showVerifyFilesOption =
        showImagePicker && sourceMode == ImageSourceMode.online;
    final showSectorSizeSelector = method != null && method.supportsSectorSize;
    final customFileRows =
        showImagePicker &&
            method.supportsCustomFiles &&
            sourceMode == ImageSourceMode.customFiles
        ? method.imageFiles
        : const <FileRequirementDto>[];
    final hasRequiredFilesSection =
        customFileRows.isNotEmpty || (method != null && method.extras.isNotEmpty);
    final hasImageSection = showImagePicker;
    final hasOptionsSection = showVerifyFilesOption || showSectorSizeSelector;

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: math.max(0.0, constraints.maxHeight - 32),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (method != null) ...[
                      if (showImagePicker) ...[
                        ImageSourcePicker(
                          asyncImages:
                              asyncImages ??
                              const AsyncLoading<List<ImageDto>>(),
                          selectedImage: selectedOnlineImage,
                          sourceMode: sourceMode,
                          supportsCustomFiles: method.supportsCustomFiles,
                          imageFiles: method.imageFiles,
                          localImagePath: localImagePath,
                          localImageIssue: localImageIssue,
                          disabled: isPickingFile,
                          onSelectOnlineImage: onSelectOnlineImage,
                          onRetry: onRetryImages,
                          onPickLocalImage: onPickLocalImage,
                          onClearLocalImage: onClearLocalImage,
                          onSelectCustomFiles: onSelectCustomFiles,
                        ),
                      ],
                      if (showMethodSelector) ...[
                        if (hasImageSection) const SizedBox(height: 14),
                        Text(
                          l10n.flashMethodSectionTitle,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: palette.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        FlashMethodButtonGroup(
                          methods: methods,
                          selectedId: method.id,
                          onSelectMethod: onSelectMethod,
                        ),
                      ],
                      if (hasRequiredFilesSection) ...[
                        if (hasImageSection || showMethodSelector)
                          const SizedBox(height: 14),
                        Text(
                          l10n.requiredFilesSectionTitle,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: palette.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        for (final (i, file) in customFileRows.indexed) ...[
                          if (i > 0) const SizedBox(height: 8),
                          FileRequirementRow(
                            requirement: file,
                            selectedPath: customImageFiles[file.role],
                            issue: customImageIssues[file.role],
                            disabled: isPickingFile,
                            onPick: () => onPickCustomImageFile(file),
                            onClear: () => onClearCustomImageFile(file),
                          ),
                        ],
                        for (final (i, extra) in method.extras.indexed) ...[
                          if (i > 0 || customFileRows.isNotEmpty)
                            const SizedBox(height: 8),
                          FileRequirementRow(
                            requirement: extra,
                            selectedPath: extraFiles[extra.role],
                            issue: extraIssues[extra.role],
                            disabled: isPickingFile,
                            onPick: () => onPickExtraFile(extra),
                            onClear: () => onClearExtraFile(extra),
                          ),
                        ],
                      ],
                      if (hasOptionsSection) ...[
                        if (hasImageSection ||
                            showMethodSelector ||
                            hasRequiredFilesSection)
                          const SizedBox(height: 14),
                        if (showVerifyFilesOption)
                          OptionCheckboxTile(
                            label: l10n.verifyFilesLabel,
                            helpMessage: l10n.verifyFilesHelp,
                            checked: verifyFiles,
                            onChanged: onToggleVerifyFiles,
                          ),
                        if (showVerifyFilesOption && showSectorSizeSelector)
                          const SizedBox(height: 8),
                        if (showSectorSizeSelector)
                          OptionCheckboxTile(
                            label: l10n.align4kLabel,
                            helpMessage: l10n.align4kHelp,
                            checked: sectorSize == sectorSize4k,
                            onChanged: (enabled) => onSelectSectorSize(
                              enabled ? sectorSize4k : defaultSectorSize,
                            ),
                          ),
                      ],
                    ],
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Align(
                    alignment: Alignment.bottomRight,
                    child: confirmButton,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
