import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/device.dart';
import '../../../l10n/flash_l10n.dart';
import '../../../l10n/image_l10n.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/async_state_switcher.dart';

/// Unified image source selector showing the current online/local selection
/// and a single dropdown overlay with online builds plus a local-file action.
class ImageSourcePicker extends StatefulWidget {
  const ImageSourcePicker({
    super.key,
    required this.asyncImages,
    required this.selectedImage,
    required this.useLocalImage,
    required this.localImagePath,
    required this.localImageIssue,
    required this.disabled,
    required this.onSelectOnlineImage,
    required this.onRetry,
    required this.onPickLocalImage,
    required this.onClearLocalImage,
  });

  final AsyncValue<List<ImageDto>> asyncImages;
  final ImageDto? selectedImage;
  final bool useLocalImage;
  final String? localImagePath;
  final FileCheckDto? localImageIssue;
  final bool disabled;
  final ValueChanged<ImageDto> onSelectOnlineImage;
  final VoidCallback onRetry;
  final VoidCallback onPickLocalImage;
  final VoidCallback onClearLocalImage;

  @override
  State<ImageSourcePicker> createState() => _ImageSourcePickerState();
}

class _ImageSourcePickerState extends State<ImageSourcePicker>
    with SingleTickerProviderStateMixin {
  final OverlayPortalController _controller = OverlayPortalController();
  late final AnimationController _menuController;
  late final CurvedAnimation _menuCurve;
  late final Animation<double> _arrowTurns;
  bool _isOpen = false;
  Rect? _anchorRect;
  Size _overlaySize = Size.zero;

  @override
  void initState() {
    super.initState();
    _menuController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 150),
      reverseDuration: const Duration(milliseconds: 120),
    );
    _menuCurve = CurvedAnimation(
      parent: _menuController,
      curve: Curves.easeOut,
      reverseCurve: Curves.easeIn,
    );
    _arrowTurns = Tween<double>(begin: 0.0, end: 0.5).animate(_menuCurve);
    _menuController.addStatusListener(_handleMenuStatusChanged);
  }

  void _handleMenuStatusChanged(AnimationStatus status) {
    if (status == AnimationStatus.dismissed &&
        !_isOpen &&
        mounted &&
        _controller.isShowing) {
      _controller.hide();
    }
  }

  @override
  void dispose() {
    _menuController.removeStatusListener(_handleMenuStatusChanged);
    _menuCurve.dispose();
    _menuController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ImageSourcePicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isOpen && !_controller.isShowing) return;

    final oldList = oldWidget.asyncImages.asData?.value;
    final newList = widget.asyncImages.asData?.value;
    if (listEquals(oldList, newList)) return;

    _isOpen = false;
    _menuController.reset();
    if (!_controller.isShowing) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isOpen || !_controller.isShowing) return;
      _controller.hide();
    });
  }

  void _toggleMenu() {
    if (widget.disabled) return;
    if (_isOpen) {
      _closeMenu();
      return;
    }

    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final overlayBox =
        Overlay.maybeOf(context)?.context.findRenderObject() as RenderBox?;
    final origin = box.localToGlobal(Offset.zero, ancestor: overlayBox);

    setState(() {
      _isOpen = true;
      _anchorRect = origin & box.size;
      _overlaySize = overlayBox?.size ?? MediaQuery.sizeOf(context);
    });
    if (!_controller.isShowing) {
      _controller.show();
    }
    _menuController.forward();
  }

  void _closeMenu() {
    if (!mounted) return;
    if (_isOpen) {
      setState(() => _isOpen = false);
    }
    if (_menuController.status != AnimationStatus.dismissed) {
      _menuController.reverse();
    } else if (_controller.isShowing) {
      _controller.hide();
    }
  }

  ImageDto _effectiveImage(List<ImageDto> images) {
    final selected = widget.selectedImage;
    if (selected != null && images.contains(selected)) {
      return selected;
    }
    return images.first;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final hasLocalIssue =
        widget.useLocalImage && widget.localImageIssue != null;

    return _buildField(
      context,
      leadingIcon: widget.useLocalImage
          ? Icons.insert_drive_file_outlined
          : Icons.cloud_download_outlined,
      leadingColor: hasLocalIssue ? palette.danger : palette.primaryText,
      invalid: hasLocalIssue,
      child: AsyncValueSwitcher<List<ImageDto>>(
        value: widget.asyncImages,
        minLoadingDuration: const Duration(milliseconds: 280),
        alignment: Alignment.centerLeft,
        loading: (_) => widget.useLocalImage
            ? _buildLocalContent(context)
            : _buildLoadingContent(context),
        error: (_, _) => widget.useLocalImage
            ? _buildLocalContent(context)
            : _buildErrorContent(context),
        data: (_, images) => widget.useLocalImage
            ? _buildLocalContent(context)
            : images.isEmpty
            ? _buildEmptyContent(context)
            : _ImageSummaryColumn(image: _effectiveImage(images)),
      ),
    );
  }

  Widget _buildField(
    BuildContext context, {
    required Widget child,
    required IconData leadingIcon,
    Color? leadingColor,
    bool invalid = false,
  }) {
    final palette = context.palette;
    final borderColor = invalid
        ? palette.danger
        : (_isOpen ? palette.primaryBorder : palette.borderStrong);
    final hasLocalPath =
        widget.localImagePath != null && widget.localImagePath!.isNotEmpty;

    return OverlayPortal(
      controller: _controller,
      overlayChildBuilder: (_) => _buildMenuOverlay(context),
      child: Material(
        color: palette.canvas,
        child: InkWell(
          onTap: widget.disabled ? null : _toggleMenu,
          hoverColor: palette.surface,
          child: Container(
            constraints: const BoxConstraints(minHeight: 54),
            padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
            decoration: BoxDecoration(border: Border.all(color: borderColor)),
            child: Row(
              children: [
                Icon(
                  leadingIcon,
                  size: 16,
                  color: leadingColor ?? palette.primaryText,
                ),
                const SizedBox(width: 8),
                Expanded(child: child),
                if (widget.useLocalImage &&
                    hasLocalPath &&
                    !widget.disabled) ...[
                  const SizedBox(width: 4),
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: widget.onClearLocalImage,
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          Icons.close,
                          size: 14,
                          color: palette.textSoft,
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 6),
                RotationTransition(
                  turns: _arrowTurns,
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    color: palette.textSoft,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLoadingContent(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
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

  Widget _buildErrorContent(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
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
        const SizedBox(width: 6),
        TextButton(
          onPressed: widget.onRetry,
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape: const RoundedRectangleBorder(),
            foregroundColor: palette.primaryText,
          ),
          child: Text(l10n.retryLabel, style: const TextStyle(fontSize: 12)),
        ),
      ],
    );
  }

  Widget _buildEmptyContent(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
    return Text(
      l10n.noOnlineImagesAvailable,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 12, color: palette.textSoft),
    );
  }

  Widget _buildLocalContent(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
    final path = widget.localImagePath;
    final hasValue = path != null && path.isNotEmpty;
    final issue = widget.localImageIssue;
    final errorMessage = issue?.errorMessage(l10n);
    final displayText = hasValue
        ? fileBasename(path)
        : l10n.selectLocalImagePlaceholder;
    final tooltip = errorMessage ?? (hasValue ? path : null);
    final detail = errorMessage ?? (hasValue ? path : null);
    final textWidget = Text(
      displayText,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: hasValue ? FontWeight.w500 : FontWeight.w400,
        color: errorMessage != null
            ? palette.danger
            : (hasValue ? palette.textStrong : palette.textFaint),
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        tooltip != null
            ? Tooltip(message: tooltip, child: textWidget)
            : textWidget,
        if (detail != null) ...[
          const SizedBox(height: 2),
          Text(
            detail,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              color: errorMessage != null ? palette.danger : palette.textSoft,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildMenuOverlay(BuildContext context) {
    final anchorRect = _anchorRect;
    if (anchorRect == null) return const SizedBox.shrink();

    final palette = context.palette;
    final l10n = context.l10n;
    const edgeMargin = 8.0;
    const verticalGap = 2.0;

    final availableBelow = math.max(
      0.0,
      _overlaySize.height - anchorRect.bottom - verticalGap - edgeMargin,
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

    final images = widget.asyncImages.asData?.value ?? const <ImageDto>[];
    final hasOnlineItems = images.isNotEmpty;
    final effective = hasOnlineItems ? _effectiveImage(images) : null;
    final onlineRowCount = hasOnlineItems ? images.length : 1;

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
          itemCount: onlineRowCount + 1,
          separatorBuilder: (_, _) =>
              Divider(height: 1, thickness: 1, color: palette.border),
          itemBuilder: (_, index) {
            if (index == onlineRowCount) {
              return _LocalImageOptionRow(
                label: l10n.selectLocalImagePlaceholder,
                isSelected: widget.useLocalImage,
                onTap: () {
                  _closeMenu();
                  widget.onPickLocalImage();
                },
              );
            }

            if (!hasOnlineItems) {
              return _OverlayStatusRow(
                child: _buildOverlayStatusContent(context),
              );
            }

            final image = images[index];
            final isSelected = !widget.useLocalImage && image == effective;
            return _ImageOptionRow(
              image: image,
              isSelected: isSelected,
              onTap: () {
                widget.onSelectOnlineImage(image);
                _closeMenu();
              },
            );
          },
        ),
      ),
    );

    return IgnorePointer(
      ignoring: !_isOpen,
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: _closeMenu,
            ),
          ),
          Positioned(
            left: anchorRect.left,
            width: anchorRect.width,
            top: openAbove ? null : anchorRect.bottom + verticalGap,
            bottom: openAbove
                ? _overlaySize.height - anchorRect.top + verticalGap
                : null,
            child: FadeTransition(opacity: _menuCurve, child: menu),
          ),
        ],
      ),
    );
  }

  Widget _buildOverlayStatusContent(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;

    if (widget.asyncImages.isLoading) {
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
    if (widget.asyncImages.hasError) {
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

class _OverlayStatusRow extends StatelessWidget {
  const _OverlayStatusRow({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      child: child,
    );
  }
}

class _LocalImageOptionRow extends StatelessWidget {
  const _LocalImageOptionRow({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;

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
                Icons.insert_drive_file_outlined,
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
              if (isSelected)
                Icon(Icons.check_rounded, size: 16, color: palette.primaryText),
            ],
          ),
        ),
      ),
    );
  }
}

class _ImageSummaryColumn extends StatelessWidget {
  const _ImageSummaryColumn({required this.image});

  final ImageDto image;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
    final chips = <Widget>[
      if (image.typeLabel != null)
        _ImageLabelChip(label: image.imageTypeLabel, tone: image.imageTypeTone),
      if (image.isLatest)
        _ImageLabelChip(label: l10n.latestBadge, tone: ImageLabelTone.primary),
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Tooltip(
                message: image.fileName,
                waitDuration: const Duration(milliseconds: 400),
                child: Text(
                  image.fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: palette.textStrong,
                  ),
                ),
              ),
            ),
            if (chips.isNotEmpty) ...[
              const SizedBox(width: 6),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (index, chip) in chips.indexed) ...[
                    if (index > 0) const SizedBox(width: 4),
                    chip,
                  ],
                ],
              ),
            ],
          ],
        ),
        const SizedBox(height: 2),
        Text(
          '${image.formattedDate} · ${image.formattedSize}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11.5, color: palette.textSoft),
        ),
      ],
    );
  }
}

class _ImageLabelChip extends StatelessWidget {
  const _ImageLabelChip({required this.label, required this.tone});

  final String label;
  final ImageLabelTone tone;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    (Color, Color, Color) tinted(Color color) =>
        (color, color.withValues(alpha: 0.10), color.withValues(alpha: 0.35));
    final (foreground, background, border) = switch (tone) {
      ImageLabelTone.primary => (
        palette.primaryText,
        palette.primarySoft,
        palette.primaryBorder,
      ),
      ImageLabelTone.success => tinted(palette.success),
      ImageLabelTone.warning => tinted(palette.warning),
      ImageLabelTone.neutral => (
        palette.textSecondary,
        palette.surface,
        palette.border,
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: background,
        border: Border.all(color: border),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w500,
          height: 1.2,
          color: foreground,
        ),
      ),
    );
  }
}

class _ImageOptionRow extends StatelessWidget {
  const _ImageOptionRow({
    required this.image,
    required this.isSelected,
    required this.onTap,
  });

  final ImageDto image;
  final bool isSelected;
  final VoidCallback onTap;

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
              Expanded(child: _ImageSummaryColumn(image: image)),
              if (isSelected) ...[
                const SizedBox(width: 6),
                Icon(Icons.check_rounded, size: 16, color: palette.primaryText),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
