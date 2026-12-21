import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/l10n/image_l10n.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

class ImageSummaryColumn extends StatelessWidget {
  const ImageSummaryColumn({super.key, required this.image});

  final ImageDto image;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
    final chips = <Widget>[
      if (image.typeLabel != null)
        ImageLabelChip(label: image.imageTypeLabel, tone: image.imageTypeTone),
      if (image.isLatest)
        ImageLabelChip(label: l10n.latestBadge, tone: ImageLabelTone.primary),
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

class ImageLabelChip extends StatelessWidget {
  const ImageLabelChip({super.key, required this.label, required this.tone});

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
