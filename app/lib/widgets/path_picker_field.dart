import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

enum _PickerFieldState { empty, selected, invalid, disabled }

class _PickerFieldStyle {
  const _PickerFieldStyle({
    required this.background,
    required this.border,
    required this.text,
    required this.icon,
    required this.hover,
    required this.clearIcon,
    required this.leadingIcon,
  });

  factory _PickerFieldStyle.of(
    _PickerFieldState state,
    AppPalette palette,
    IconData icon,
  ) {
    return switch (state) {
      _PickerFieldState.disabled => _PickerFieldStyle(
        background: palette.surface,
        border: palette.border,
        text: palette.textFaint,
        icon: palette.textFaint,
        hover: palette.surface,
        clearIcon: palette.textFaint,
        leadingIcon: icon,
      ),
      _PickerFieldState.invalid => _PickerFieldStyle(
        background: palette.danger.withValues(alpha: 0.06),
        border: palette.danger,
        text: palette.danger,
        icon: palette.danger,
        hover: palette.danger.withValues(alpha: 0.08),
        clearIcon: palette.textSoft,
        leadingIcon: Icons.error_outline_rounded,
      ),
      _PickerFieldState.selected => _PickerFieldStyle(
        background: palette.primarySoft.withValues(alpha: 0.45),
        border: palette.primaryBorder,
        text: palette.textStrong,
        icon: palette.primaryText,
        hover: palette.primarySoft,
        clearIcon: palette.textSoft,
        leadingIcon: icon,
      ),
      _PickerFieldState.empty => _PickerFieldStyle(
        background: palette.canvas,
        border: palette.borderStrong,
        text: palette.textFaint,
        icon: palette.textFaint,
        hover: palette.surface,
        clearIcon: palette.textSoft,
        leadingIcon: icon,
      ),
    };
  }

  final Color background;
  final Color border;
  final Color text;
  final Color icon;
  final Color hover;
  final Color clearIcon;
  final IconData leadingIcon;
}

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
    this.errorMessage,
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
  final String? errorMessage;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final hasValue = selectedPath != null && selectedPath!.isNotEmpty;
    final state = disabled
        ? _PickerFieldState.disabled
        : errorMessage != null
        ? _PickerFieldState.invalid
        : hasValue
        ? _PickerFieldState.selected
        : _PickerFieldState.empty;
    final style = _PickerFieldStyle.of(state, palette, icon);
    final displayText = hasValue
        ? (showBasename ? fileBasename(selectedPath!) : selectedPath!)
        : placeholder;
    final tooltipText =
        errorMessage ?? (hasValue ? selectedPath! : placeholderTooltip);

    final textWidget = Text(
      displayText,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 12,
        fontWeight: hasValue ? FontWeight.w500 : FontWeight.w400,
        color: style.text,
      ),
    );

    final clearButton = Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: disabled ? null : onClear,
        child: SizedBox(
          width: 26,
          height: double.infinity,
          child: Icon(Icons.close, size: 14, color: style.clearIcon),
        ),
      ),
    );

    return Container(
      height: 34,
      decoration: BoxDecoration(
        color: style.background,
        border: Border.all(color: style.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: disabled ? null : onPick,
                hoverColor: style.hover,
                child: Container(
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      Icon(style.leadingIcon, size: 14, color: style.icon),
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
