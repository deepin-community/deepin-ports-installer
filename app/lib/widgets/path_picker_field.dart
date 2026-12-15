import 'package:material_ui/material_ui.dart';

import '../core/models/device.dart';
import '../theme/app_theme.dart';

/// Compact single-line file or folder picker field showing the selected path,
/// optional full-path tooltip, and a trailing clear button.
class PathPickerField extends StatelessWidget {
  const PathPickerField({
    super.key,
    required this.placeholder,
    required this.selectedPath,
    required this.disabled,
    required this.onPick,
    required this.onClear,
    this.icon = Icons.insert_drive_file_outlined,
    this.showBasename = true,
    this.placeholderTooltip,
    this.clearTooltip,
  });

  final String placeholder;
  final String? selectedPath;
  final bool disabled;
  final VoidCallback onPick;
  final VoidCallback onClear;
  final IconData icon;
  final bool showBasename;
  final String? placeholderTooltip;
  final String? clearTooltip;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final hasValue = selectedPath != null && selectedPath!.isNotEmpty;
    final displayText = hasValue
        ? (showBasename ? fileBasename(selectedPath!) : selectedPath!)
        : placeholder;
    final tooltipText = hasValue ? selectedPath! : placeholderTooltip;

    final textWidget = Text(
      displayText,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 12,
        fontWeight: hasValue ? FontWeight.w500 : FontWeight.w400,
        color: hasValue ? palette.textStrong : palette.textFaint,
      ),
    );

    final clearButton = Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: disabled ? null : onClear,
        child: SizedBox(
          width: 26,
          height: double.infinity,
          child: Icon(Icons.close, size: 14, color: palette.textSoft),
        ),
      ),
    );

    return Container(
      height: 34,
      decoration: BoxDecoration(
        color: hasValue
            ? palette.primarySoft.withValues(alpha: 0.45)
            : palette.canvas,
        border: Border.all(
          color: hasValue ? palette.primaryBorder : palette.borderStrong,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: disabled ? null : onPick,
                hoverColor: hasValue ? palette.primarySoft : palette.surface,
                child: Container(
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      Icon(
                        icon,
                        size: 14,
                        color: hasValue
                            ? palette.primaryText
                            : palette.textFaint,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: tooltipText != null
                            ? Tooltip(message: tooltipText, child: textWidget)
                            : textWidget,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (hasValue)
            clearTooltip != null
                ? Tooltip(message: clearTooltip!, child: clearButton)
                : clearButton,
        ],
      ),
    );
  }
}
