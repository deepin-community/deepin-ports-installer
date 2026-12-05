import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/error/app_error.dart';
import '../../../core/models/device.dart';
import '../../../l10n/flash_l10n.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/async_state_switcher.dart';

/// Compact online image version selector showing loading, error/retry, empty,
/// and a sharp-bordered dropdown overlay listing available builds newest first.
class ImageVersionPicker extends StatefulWidget {
  const ImageVersionPicker({
    super.key,
    required this.asyncImages,
    required this.selectedImage,
    required this.onSelect,
    required this.onRetry,
  });

  final AsyncValue<AppResult<List<OnlineImage>>> asyncImages;
  final OnlineImage? selectedImage;
  final ValueChanged<OnlineImage> onSelect;
  final VoidCallback onRetry;

  @override
  State<ImageVersionPicker> createState() => _ImageVersionPickerState();
}

class _ImageVersionPickerState extends State<ImageVersionPicker>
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
  void didUpdateWidget(covariant ImageVersionPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldList = oldWidget.asyncImages.asData?.value.getOrNull();
    final newList = widget.asyncImages.asData?.value.getOrNull();
    final listChanged = !listEquals(oldList, newList);
    if ((_isOpen || _controller.isShowing) &&
        (listChanged || newList == null || newList.length <= 1)) {
      _isOpen = false;
      _menuController.reset();
      if (_controller.isShowing) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_isOpen && _controller.isShowing) {
            _controller.hide();
          }
        });
      }
    }
  }

  void _toggleMenu(List<OnlineImage> images) {
    if (images.length <= 1) return;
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

  OnlineImage _effectiveImage(List<OnlineImage> images) {
    final selected = widget.selectedImage;
    if (selected != null && images.contains(selected)) {
      return selected;
    }
    return images.first;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;

    return AsyncValueSwitcher<List<OnlineImage>>(
      value: widget.asyncImages,
      alignment: Alignment.centerLeft,
      loading: (_) => _StatusBox(
        child: Row(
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
        ),
      ),
      error: (_, _) => _StatusBox(
        child: Row(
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
              child: Text(
                l10n.retryLabel,
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
      ),
      data: (_, images) {
        if (images.isEmpty) {
          return _StatusBox(
            child: Text(
              l10n.noOnlineImagesAvailable,
              style: TextStyle(fontSize: 12, color: palette.textSoft),
            ),
          );
        }

        final effective = _effectiveImage(images);
        final isLatest = effective == images.first;
        final canExpand = images.length > 1;

        return OverlayPortal(
          controller: _controller,
          overlayChildBuilder: (_) => _buildMenuOverlay(context, images, effective),
          child: Material(
            color: palette.canvas,
            child: InkWell(
              onTap: canExpand ? () => _toggleMenu(images) : null,
              hoverColor: palette.surface,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  border: Border.all(
                    color: _isOpen ? palette.primaryBorder : palette.borderStrong,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.cloud_download_outlined,
                      size: 16,
                      color: palette.primaryText,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _ImageSummaryColumn(
                        image: effective,
                        isLatest: isLatest,
                        variantColor: palette.textStrong,
                      ),
                    ),
                    if (canExpand) ...[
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
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildMenuOverlay(
    BuildContext context,
    List<OnlineImage> images,
    OnlineImage effective,
  ) {
    final anchorRect = _anchorRect;
    if (anchorRect == null) return const SizedBox.shrink();

    final palette = context.palette;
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
      math.min(220.0, openAbove ? availableAbove : availableBelow),
    );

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
          itemCount: images.length,
          separatorBuilder: (_, _) => Divider(
            height: 1,
            thickness: 1,
            color: palette.border,
          ),
          itemBuilder: (_, index) {
            final image = images[index];
            final isSelected = image == effective;
            return _ImageOptionRow(
              image: image,
              isLatest: index == 0,
              isSelected: isSelected,
              onTap: () {
                widget.onSelect(image);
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
            child: FadeTransition(
              opacity: _menuCurve,
              child: menu,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusBox extends StatelessWidget {
  const _StatusBox({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return Container(
      constraints: const BoxConstraints(minHeight: 54),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: palette.canvas,
        border: Border.all(color: palette.borderStrong),
      ),
      child: child,
    );
  }
}

class _ImageSummaryColumn extends StatelessWidget {
  const _ImageSummaryColumn({
    required this.image,
    required this.isLatest,
    required this.variantColor,
  });

  final OnlineImage image;
  final bool isLatest;
  final Color variantColor;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                image.variant,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: variantColor,
                ),
              ),
            ),
            if (isLatest) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: palette.primarySoft,
                  border: Border.all(color: palette.primaryBorder),
                ),
                child: Text(
                  l10n.latestBadge,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                    height: 1.2,
                    color: palette.primaryText,
                  ),
                ),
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

class _ImageOptionRow extends StatelessWidget {
  const _ImageOptionRow({
    required this.image,
    required this.isLatest,
    required this.isSelected,
    required this.onTap,
  });

  final OnlineImage image;
  final bool isLatest;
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
              Expanded(
                child: _ImageSummaryColumn(
                  image: image,
                  isLatest: isLatest,
                  variantColor:
                      isSelected ? palette.primaryText : palette.textStrong,
                ),
              ),
              if (isSelected) ...[
                const SizedBox(width: 6),
                Icon(
                  Icons.check_rounded,
                  size: 16,
                  color: palette.primaryText,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
