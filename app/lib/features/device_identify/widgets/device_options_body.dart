import 'dart:math' as math;

import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/features/device_identify/widgets/flash_method_selector.dart';
import 'package:deepin_ports_installer/features/device_identify/widgets/image_source_picker.dart';
import 'package:deepin_ports_installer/features/device_identify/widgets/option_controls.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class DeviceOptionsBody extends StatelessWidget {
  const DeviceOptionsBody({
    super.key,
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
    required this.onSelectOnlineImage,
    required this.onRetryImages,
    required this.onSelectMethod,
    required this.onSelectSectorSize,
    required this.onToggleVerifyFiles,
    required this.onPickLocalImage,
    required this.onClearLocalImage,
    required this.onPickExtraFile,
    required this.onClearExtraFile,
    required this.confirmButton,
  });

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
  final ValueChanged<ImageDto> onSelectOnlineImage;
  final VoidCallback onRetryImages;
  final ValueChanged<String> onSelectMethod;
  final ValueChanged<int> onSelectSectorSize;
  final ValueChanged<bool> onToggleVerifyFiles;
  final VoidCallback onPickLocalImage;
  final VoidCallback onClearLocalImage;
  final ValueChanged<ExtraRequirementDto> onPickExtraFile;
  final ValueChanged<ExtraRequirementDto> onClearExtraFile;
  final Widget confirmButton;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
    final method = activeMethod;
    final showMethodSelector = methods.length > 1;
    final showImagePicker = method != null && method.needsImage;
    final showVerifyFilesOption = showImagePicker && !useLocalImage;
    final showSectorSizeSelector = method != null && method.supportsSectorSize;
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
                          useLocalImage: useLocalImage,
                          localImagePath: localImagePath,
                          localImageIssue: localImageIssue,
                          disabled: isPickingFile,
                          onSelectOnlineImage: onSelectOnlineImage,
                          onRetry: onRetryImages,
                          onPickLocalImage: onPickLocalImage,
                          onClearLocalImage: onClearLocalImage,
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
                      if (method.extras.isNotEmpty) ...[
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
                        for (final (i, extra) in method.extras.indexed) ...[
                          if (i > 0) const SizedBox(height: 8),
                          ExtraFileRow(
                            extra: extra,
                            selectedPath: extraFiles[extra.slug],
                            issue: extraIssues[extra.slug],
                            disabled: isPickingFile,
                            onPick: () => onPickExtraFile(extra),
                            onClear: () => onClearExtraFile(extra),
                          ),
                        ],
                      ],
                      if (hasOptionsSection) ...[
                        if (hasImageSection ||
                            showMethodSelector ||
                            method.extras.isNotEmpty)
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
