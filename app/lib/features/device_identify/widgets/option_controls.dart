import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:deepin_ports_installer/widgets/help_bubble_icon.dart';
import 'package:deepin_ports_installer/widgets/path_picker_field.dart';
import 'package:material_ui/material_ui.dart';

class OptionCheckboxTile extends StatelessWidget {
  const OptionCheckboxTile({
    super.key,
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

class ExtraFileRow extends StatelessWidget {
  const ExtraFileRow({
    super.key,
    required this.extra,
    required this.selectedPath,
    required this.issue,
    required this.disabled,
    required this.onPick,
    required this.onClear,
  });

  final ExtraRequirementDto extra;
  final String? selectedPath;
  final FileCheckDto? issue;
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
        PathPickerField(
          placeholder: l10n.selectFilePlaceholder(extra.hint),
          selectedPath: selectedPath,
          disabled: disabled,
          errorMessage: issue?.errorMessage(l10n),
          onPick: onPick,
          onClear: onClear,
        ),
      ],
    );
  }
}
