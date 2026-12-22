import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:deepin_ports_installer/widgets/help_bubble_icon.dart';
import 'package:deepin_ports_installer/widgets/path_picker_field.dart';
import 'package:material_ui/material_ui.dart';

class const OptionCheckboxTile({
  super.key,
  required final String label,
  required final String helpMessage,
  required final bool checked,
  required final ValueChanged<bool> onChanged,
}) extends StatelessWidget {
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

class const FileRequirementRow({
  super.key,
  required final FileRequirementDto requirement,
  required final String? selectedPath,
  required final FileCheckDto? issue,
  required final bool disabled,
  required final VoidCallback onPick,
  required final VoidCallback onClear,
}) extends StatelessWidget {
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
              requirement.role.label(l10n),
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: palette.textSecondary,
              ),
            ),
            const SizedBox(width: 4),
            HelpBubbleIcon(message: requirement.hint),
          ],
        ),
        const SizedBox(height: 4),
        PathPickerField(
          placeholder: l10n.selectFilePlaceholder(requirement.hint),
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
