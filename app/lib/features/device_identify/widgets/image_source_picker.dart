import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/features/device_identify/widgets/image_source_menu.dart';
import 'package:deepin_ports_installer/features/device_identify/widgets/image_source_summary.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:deepin_ports_installer/widgets/async_state_switcher.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Unified image source selector showing the current online/local/custom
/// selection and a single dropdown overlay with online builds plus local
/// package and optional custom split-file actions.
class const ImageSourcePicker({
  super.key,
  required final AsyncValue<List<ImageDto>> asyncImages,
  required final ImageDto? selectedImage,
  required final ImageSourceMode sourceMode,
  required final bool supportsCustomFiles,
  required final List<FileRequirementDto> imageFiles,
  required final String? localImagePath,
  required final FileCheckDto? localImageIssue,
  required final bool disabled,
  required final ValueChanged<ImageDto> onSelectOnlineImage,
  required final VoidCallback onRetry,
  required final VoidCallback onPickLocalImage,
  required final VoidCallback onClearLocalImage,
  required final VoidCallback onSelectCustomFiles,
}) extends StatefulWidget {
  @override
  State<ImageSourcePicker> createState() => _ImageSourcePickerState();
}

class _ImageSourcePickerState()
    extends State<ImageSourcePicker>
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
    final isLocalPackage = widget.sourceMode == ImageSourceMode.localPackage;
    final isCustomFiles = widget.sourceMode == ImageSourceMode.customFiles;
    final hasLocalIssue = isLocalPackage && widget.localImageIssue != null;

    final Widget leading = Icon(
      isCustomFiles
          ? Icons.tune_rounded
          : (isLocalPackage
                ? Icons.insert_drive_file_outlined
                : Icons.cloud_download_outlined),
      size: 16,
      color: hasLocalIssue ? palette.danger : palette.primaryText,
    );

    return _buildField(
      context,
      leading: leading,
      invalid: hasLocalIssue,
      child: AsyncValueSwitcher<List<ImageDto>>(
        value: widget.asyncImages,
        minLoadingDuration: const Duration(milliseconds: 280),
        alignment: Alignment.centerLeft,
        loading: (_) => isCustomFiles
            ? _buildCustomContent(context)
            : (isLocalPackage
                  ? _buildLocalContent(context)
                  : _buildLoadingContent(context)),
        error: (_, _) => isCustomFiles
            ? _buildCustomContent(context)
            : (isLocalPackage
                  ? _buildLocalContent(context)
                  : _buildErrorContent(context)),
        data: (_, images) => isCustomFiles
            ? _buildCustomContent(context)
            : (isLocalPackage
                  ? _buildLocalContent(context)
                  : (images.isEmpty
                        ? _buildEmptyContent(context)
                        : ImageSummaryColumn(image: _effectiveImage(images)))),
      ),
    );
  }

  Widget _buildField(
    BuildContext context, {
    required Widget child,
    required Widget leading,
    bool invalid = false,
  }) {
    final palette = context.palette;
    final borderColor = invalid
        ? palette.danger
        : (_isOpen ? palette.primaryBorder : palette.borderStrong);
    final isLocalPackage = widget.sourceMode == ImageSourceMode.localPackage;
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
                leading,
                const SizedBox(width: 8),
                Expanded(child: child),
                if (isLocalPackage && hasLocalPath && !widget.disabled) ...[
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
    final placeholder = widget.supportsCustomFiles
        ? l10n.selectLocalArchiveOption
        : l10n.selectLocalIsoOption;
    final displayText = hasValue ? fileBasename(path) : placeholder;
    final detail = errorMessage ?? (hasValue ? path : null);
    final tooltip = errorMessage ?? (hasValue ? path : null);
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

  Widget _buildCustomContent(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
    final summary = widget.imageFiles
        .map((file) => file.role.label(l10n))
        .join(' + ');

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.customImageFilesOption,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            color: palette.textStrong,
          ),
        ),
        if (summary.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            summary,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, color: palette.textSoft),
          ),
        ],
      ],
    );
  }

  Widget _buildMenuOverlay(BuildContext context) {
    final anchorRect = _anchorRect;
    if (anchorRect == null) return const SizedBox.shrink();
    final images = widget.asyncImages.asData?.value ?? const <ImageDto>[];
    return ImageSourceMenu(
      anchorRect: anchorRect,
      overlaySize: _overlaySize,
      isOpen: _isOpen,
      menuCurve: _menuCurve,
      asyncImages: widget.asyncImages,
      effectiveImage: images.isEmpty ? null : _effectiveImage(images),
      sourceMode: widget.sourceMode,
      supportsCustomFiles: widget.supportsCustomFiles,
      onClose: _closeMenu,
      onSelectOnlineImage: (image) {
        widget.onSelectOnlineImage(image);
        _closeMenu();
      },
      onPickLocalImage: () {
        _closeMenu();
        widget.onPickLocalImage();
      },
      onSelectCustomFiles: () {
        _closeMenu();
        widget.onSelectCustomFiles();
      },
    );
  }
}
