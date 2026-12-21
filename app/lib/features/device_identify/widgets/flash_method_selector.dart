import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/core/models/target.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:deepin_ports_installer/widgets/help_bubble_icon.dart';
import 'package:material_ui/material_ui.dart';

class FlashMethodButtonGroup extends StatelessWidget {
  const FlashMethodButtonGroup({
    super.key,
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
          FlashMethodOptionTile(
            method: option,
            isSelected: option.id == selectedId,
            border: _borderFor(palette, i),
            onTap: () => onSelectMethod(option.id),
          ),
      ],
    );
  }
}

class FlashMethodOptionTile extends StatelessWidget {
  const FlashMethodOptionTile({
    super.key,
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
