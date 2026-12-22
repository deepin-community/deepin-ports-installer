import 'dart:math' as math;

import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/features/device_identify/widgets/image_source_summary.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class const ImageSourceMenu({
  super.key,
  required final Rect anchorRect,
  required final Size overlaySize,
  required final bool isOpen,
  required final Animation<double> menuCurve,
  required final AsyncValue<List<ImageDto>> asyncImages,
  required final ImageDto? effectiveImage,
  required final ImageSourceMode sourceMode,
  required final bool supportsCustomFiles,
  required final VoidCallback onClose,
  required final ValueChanged<ImageDto> onSelectOnlineImage,
  required final VoidCallback onPickLocalImage,
  required final VoidCallback onSelectCustomFiles,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
    const edgeMargin = 8.0;
    const verticalGap = 2.0;

    final availableBelow = math.max(
      0.0,
      overlaySize.height - anchorRect.bottom - verticalGap - edgeMargin,
    );
    final availableAbove = math.max(
      0.0,
      anchorRect.top - verticalGap - edgeMargin,
    );
    final openAbove = availableBelow < 140 && availableAbove > availableBelow;
    final maxMenuHeight = math.max(
      72.0,
      math.min(240.0, openAbove ? availableAbove : availableBelow),
    );

    final images = asyncImages.asData?.value ?? const <ImageDto>[];
    final hasOnlineItems = images.isNotEmpty;
    final onlineRowCount = hasOnlineItems ? images.length : 1;
    final extraActionCount = supportsCustomFiles ? 2 : 1;
    final localLabel = supportsCustomFiles
        ? l10n.selectLocalArchiveOption
        : l10n.selectLocalIsoOption;

    final menu = Material(
      color: palette.canvas,
      child: Container(
        constraints: BoxConstraints(maxHeight: maxMenuHeight),
        decoration: BoxDecoration(
          color: palette.canvas,
          border: Border.all(color: palette.borderStrong),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.12),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: ListView.separated(
          padding: EdgeInsets.zero,
          shrinkWrap: true,
          itemCount: onlineRowCount + extraActionCount,
          separatorBuilder: (_, _) =>
              Divider(height: 1, thickness: 1, color: palette.border),
          itemBuilder: (_, index) {
            if (index == onlineRowCount) {
              return _ActionOptionRow(
                icon: Icons.insert_drive_file_outlined,
                label: localLabel,
                isSelected: sourceMode == ImageSourceMode.localPackage,
                onTap: () {
                  onClose();
                  onPickLocalImage();
                },
              );
            }
            if (supportsCustomFiles && index == onlineRowCount + 1) {
              return _ActionOptionRow(
                icon: Icons.tune_rounded,
                label: l10n.customImageFilesOption,
                isSelected: sourceMode == ImageSourceMode.customFiles,
                onTap: () {
                  onSelectCustomFiles();
                  onClose();
                },
              );
            }

            if (!hasOnlineItems) {
              return _OverlayStatusRow(
                child: _buildOverlayStatusContent(context),
              );
            }

            final image = images[index];
            final isSelected =
                sourceMode == ImageSourceMode.online && image == effectiveImage;
            return _ImageOptionRow(
              image: image,
              isSelected: isSelected,
              onTap: () {
                onSelectOnlineImage(image);
                onClose();
              },
            );
          },
        ),
      ),
    );

    return IgnorePointer(
      ignoring: !isOpen,
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: onClose,
            ),
          ),
          Positioned(
            left: anchorRect.left,
            width: anchorRect.width,
            top: openAbove ? null : anchorRect.bottom + verticalGap,
            bottom: openAbove
                ? overlaySize.height - anchorRect.top + verticalGap
                : null,
            child: FadeTransition(opacity: menuCurve, child: menu),
          ),
        ],
      ),
    );
  }

  Widget _buildOverlayStatusContent(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;

    if (asyncImages.isLoading) {
      return Row(
        children: [
          const SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 1.8),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              l10n.loadingImageVersions,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: palette.textSoft),
            ),
          ),
        ],
      );
    }
    if (asyncImages.hasError) {
      return Row(
        children: [
          Icon(Icons.error_outline_rounded, size: 16, color: palette.danger),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              l10n.failedToLoadImages,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: palette.textSecondary),
            ),
          ),
        ],
      );
    }
    return Text(
      l10n.noOnlineImagesAvailable,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 12, color: palette.textSoft),
    );
  }
}

class const _OverlayStatusRow({required final Widget child})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      child: child,
    );
  }
}

class const _ActionOptionRow({
  required final IconData icon,
  required final String label,
  required final bool isSelected,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return Material(
      color: isSelected ? palette.primarySoft : palette.canvas,
      child: InkWell(
        onTap: onTap,
        hoverColor: isSelected ? palette.primarySoft : palette.surface,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          child: Row(
            children: [
              Icon(
                icon,
                size: 16,
                color: isSelected ? palette.primaryText : palette.textMuted,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: isSelected
                        ? palette.primaryText
                        : palette.textStrong,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class const _ImageOptionRow({
  required final ImageDto image,
  required final bool isSelected,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return Material(
      color: isSelected ? palette.primarySoft : palette.canvas,
      child: InkWell(
        onTap: onTap,
        hoverColor: isSelected ? palette.primarySoft : palette.surface,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              Expanded(child: ImageSummaryColumn(image: image)),
            ],
          ),
        ),
      ),
    );
  }
}
