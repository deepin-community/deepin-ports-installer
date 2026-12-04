import 'package:material_ui/material_ui.dart';

import '../../../core/models/device.dart';
import '../../../theme/app_theme.dart';

/// Compact single-line file picker field showing basename, full-path tooltip,
/// and a clear button when a file path is selected.
class FilePickerField extends StatelessWidget {
  const FilePickerField({
    super.key,
    required this.placeholder,
    required this.selectedPath,
    required this.disabled,
    required this.onPick,
    required this.onClear,
  });

  final String placeholder;
  final String? selectedPath;
  final bool disabled;
  final VoidCallback onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final hasFile = selectedPath != null && selectedPath!.isNotEmpty;
    final displayText = hasFile ? fileBasename(selectedPath!) : placeholder;

    final fileTextWidget = Text(
      displayText,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 12,
        fontWeight: hasFile ? FontWeight.w500 : FontWeight.w400,
        color: hasFile ? palette.textStrong : palette.textFaint,
      ),
    );

    return Container(
      height: 34,
      decoration: BoxDecoration(
        color: hasFile
            ? palette.primarySoft.withValues(alpha: 0.45)
            : palette.canvas,
        border: Border.all(
          color: hasFile ? palette.primaryBorder : palette.borderStrong,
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
                hoverColor: hasFile ? palette.primarySoft : palette.surface,
                child: Container(
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      Icon(
                        Icons.insert_drive_file_outlined,
                        size: 14,
                        color: hasFile ? palette.primaryText : palette.textFaint,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: hasFile
                            ? Tooltip(
                                message: selectedPath!,
                                child: fileTextWidget,
                              )
                            : fileTextWidget,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (hasFile)
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: disabled ? null : onClear,
                child: SizedBox(
                  width: 26,
                  height: double.infinity,
                  child: Icon(
                    Icons.close,
                    size: 14,
                    color: palette.textSoft,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
