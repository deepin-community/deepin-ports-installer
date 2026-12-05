import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/error/app_error.dart';
import '../../../core/models/device.dart';
import '../../../core/models/target.dart';
import '../../../l10n/app_localizations.dart';
import '../../../l10n/flash_l10n.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/help_bubble_icon.dart';
import 'file_picker_field.dart';
import 'image_version_picker.dart';
import 'underline_tab_bar.dart';

const String _devicesWatermarkSvg =
    '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
    '<path d="M4,6H22V4H4C2.9,4 2,4.9 2,6V17H0V20H14V17H4V6M23,8H17C16.45,8 '
    '16,8.45 16,9V19C16,19.55 16.45,20 17,20H23C23.55,20 24,19.55 24,19V9C24,'
    '8.45 23.55,8 23,8M22,17H18V10H22V17Z"/>'
    '</svg>';

enum _ImageSourceTab {
  online,
  local;

  String label(AppLocalizations l10n) => switch (this) {
    _ImageSourceTab.online => l10n.imageSourceOnline,
    _ImageSourceTab.local => l10n.imageSourceLocal,
  };
}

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
    required this.sectorSize,
    required this.verifyFiles,
    required this.extraFiles,
    required this.isPickingFile,
    required this.canConfirm,
    required this.onToggleLocalImage,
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
  final AsyncValue<AppResult<List<ImageDto>>> asyncImages;
  final ImageDto? selectedOnlineImage;
  final String? localImagePath;
  final int sectorSize;
  final bool verifyFiles;
  final Map<String, String> extraFiles;
  final bool isPickingFile;
  final bool canConfirm;
  final ValueChanged<bool> onToggleLocalImage;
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

    return ClipRect(
      child: Stack(
        children: [
          if (!hasDevice)
            Positioned(
              right: -16,
              top: -24,
              child: IgnorePointer(
                child: Transform.rotate(
                  angle: 12 * math.pi / 180,
                  child: SvgPicture.string(
                    _devicesWatermarkSvg,
                    width: 140,
                    height: 140,
                    colorFilter: ColorFilter.mode(
                      palette.textFaint.withValues(alpha: 0.2),
                      BlendMode.srcIn,
                    ),
                  ),
                ),
              ),
            ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (hasDevice && activeMethod != null && activeMethod!.needsImage)
                UnderlineTabBar<_ImageSourceTab>(
                  tabs: [
                    for (final tab in _ImageSourceTab.values)
                      (value: tab, label: tab.label(l10n)),
                  ],
                  activeTab: useLocalImage
                      ? _ImageSourceTab.local
                      : _ImageSourceTab.online,
                  onSelect: (tab) =>
                      onToggleLocalImage(tab == _ImageSourceTab.local),
                ),
              Expanded(
                child: !hasDevice
                    ? Padding(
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
                      )
                    : _DeviceOptionsBody(
                        methods: methods,
                        activeMethod: activeMethod,
                        useLocalImage: useLocalImage,
                        asyncImages: asyncImages,
                        selectedOnlineImage: selectedOnlineImage,
                        localImagePath: localImagePath,
                        sectorSize: sectorSize,
                        verifyFiles: verifyFiles,
                        extraFiles: extraFiles,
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
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DeviceOptionsBody extends StatelessWidget {
  const _DeviceOptionsBody({
    required this.methods,
    required this.activeMethod,
    required this.useLocalImage,
    required this.asyncImages,
    required this.selectedOnlineImage,
    required this.localImagePath,
    required this.sectorSize,
    required this.verifyFiles,
    required this.extraFiles,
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
  final AsyncValue<AppResult<List<ImageDto>>> asyncImages;
  final ImageDto? selectedOnlineImage;
  final String? localImagePath;
  final int sectorSize;
  final bool verifyFiles;
  final Map<String, String> extraFiles;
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
    final showOnlineVersionPicker =
        method != null && method.needsImage && !useLocalImage;
    final showLocalImagePicker =
        method != null && method.needsImage && useLocalImage;
    final showVerifyFilesOption = showOnlineVersionPicker;
    final showSectorSizeSelector = method != null && method.supportsSectorSize;
    final hasImageSection = showLocalImagePicker || showOnlineVersionPicker;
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
                      if (showLocalImagePicker) ...[
                        FilePickerField(
                          placeholder: l10n.selectLocalImagePlaceholder,
                          selectedPath: localImagePath,
                          disabled: isPickingFile,
                          onPick: onPickLocalImage,
                          onClear: onClearLocalImage,
                        ),
                      ] else if (showOnlineVersionPicker) ...[
                        ImageVersionPicker(
                          asyncImages: asyncImages,
                          selectedImage: selectedOnlineImage,
                          onSelect: onSelectOnlineImage,
                          onRetry: onRetryImages,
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
                        _FlashMethodButtonGroup(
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
                          _ExtraFileRow(
                            extra: extra,
                            selectedPath: extraFiles[extra.slug],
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
                          _OptionCheckboxTile(
                            label: l10n.verifyFilesLabel,
                            helpMessage: l10n.verifyFilesHelp,
                            checked: verifyFiles,
                            onChanged: onToggleVerifyFiles,
                          ),
                        if (showVerifyFilesOption && showSectorSizeSelector)
                          const SizedBox(height: 8),
                        if (showSectorSizeSelector)
                          _OptionCheckboxTile(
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

class _OptionCheckboxTile extends StatelessWidget {
  const _OptionCheckboxTile({
    required this.label,
    required this.helpMessage,
    required this.checked,
    required this.onChanged,
  });

  final String label;
  final String helpMessage;
  final bool checked;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(!checked),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: palette.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    HelpBubbleIcon(message: helpMessage),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 18,
                height: 18,
                child: Checkbox(
                  value: checked,
                  onChanged: (value) => onChanged(value ?? false),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                  shape: const RoundedRectangleBorder(),
                  side: BorderSide(color: palette.borderStrong, width: 1.5),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FlashMethodButtonGroup extends StatelessWidget {
  const _FlashMethodButtonGroup({
    required this.methods,
    required this.selectedId,
    required this.onSelectMethod,
  });

  final List<FlashMethodDto> methods;
  final String selectedId;
  final ValueChanged<String> onSelectMethod;

  Border _borderFor(AppPalette palette, int index) {
    final isSelected = methods[index].id == selectedId;
    final nextSelected =
        index + 1 < methods.length && methods[index + 1].id == selectedId;

    final side = BorderSide(
      color: isSelected ? palette.primaryBorder : palette.border,
    );

    return Border(
      left: side,
      right: side,
      top: isSelected || index == 0 ? side : BorderSide.none,
      bottom: isSelected
          ? side
          : (nextSelected
                ? BorderSide.none
                : BorderSide(color: palette.border)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, option) in methods.indexed)
          _FlashMethodOptionTile(
            method: option,
            isSelected: option.id == selectedId,
            border: _borderFor(palette, i),
            onTap: () => onSelectMethod(option.id),
          ),
      ],
    );
  }
}

class _FlashMethodOptionTile extends StatelessWidget {
  const _FlashMethodOptionTile({
    required this.method,
    required this.isSelected,
    required this.border,
    required this.onTap,
  });

  final FlashMethodDto method;
  final bool isSelected;
  final Border border;
  final VoidCallback onTap;

  IconData _methodIcon() {
    return method.targetKind.isUsb ? Icons.usb_rounded : Icons.storage_outlined;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;

    return Material(
      color: isSelected ? palette.primarySoft : palette.surface,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(border: border),
          child: Row(
            children: [
              Icon(
                _methodIcon(),
                size: 18,
                color: isSelected ? palette.primaryText : palette.textMuted,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        method.via.label(l10n),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: isSelected
                              ? palette.primaryText
                              : palette.textStrong,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    HelpBubbleIcon(message: method.via.description(l10n)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExtraFileRow extends StatelessWidget {
  const _ExtraFileRow({
    required this.extra,
    required this.selectedPath,
    required this.disabled,
    required this.onPick,
    required this.onClear,
  });

  final ExtraRequirementDto extra;
  final String? selectedPath;
  final bool disabled;
  final VoidCallback onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              extra.role.label(l10n),
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: palette.textSecondary,
              ),
            ),
            const SizedBox(width: 4),
            HelpBubbleIcon(message: extra.hint),
          ],
        ),
        const SizedBox(height: 4),
        FilePickerField(
          placeholder: l10n.selectFilePlaceholder(extra.hint),
          selectedPath: selectedPath,
          disabled: disabled,
          onPick: onPick,
          onClear: onClear,
        ),
      ],
    );
  }
}
