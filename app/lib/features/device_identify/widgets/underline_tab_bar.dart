import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Standard header height shared across search input and underline tab bars.
const double kPaneHeaderHeight = 38;

/// Horizontal underline tab bar used across the device identification panes.
class const UnderlineTabBar<T>({
  super.key,
  required final List<({T value, String label})> tabs,
  required final T activeTab,
  required final ValueChanged<T> onSelect,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return Row(
      children: [
        for (final tab in tabs)
          Expanded(
            child: InkWell(
              onTap: () => onSelect(tab.value),
              child: Container(
                height: kPaneHeaderHeight,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      width: tab.value == activeTab ? 2 : 1,
                      color: tab.value == activeTab
                          ? palette.primary
                          : palette.border,
                    ),
                  ),
                ),
                child: Text(
                  tab.label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: tab.value == activeTab
                        ? FontWeight.w500
                        : FontWeight.w400,
                    color: tab.value == activeTab
                        ? palette.primaryText
                        : palette.textSoft,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
