import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/device.dart';
import '../../../core/state/installer_providers.dart';
import '../../../l10n/app_localizations.dart';
import '../../../l10n/catalog_l10n.dart';
import '../../../l10n/flash_l10n.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/async_state_switcher.dart';
import 'underline_tab_bar.dart';

enum _ArchTab {
  all,
  riscv,
  arm64;

  DeviceArchDto? get arch => switch (this) {
    _ArchTab.all => null,
    _ArchTab.riscv => DeviceArchDto.riscv,
    _ArchTab.arm64 => DeviceArchDto.arm64,
  };

  String label(AppLocalizations l10n) => switch (this) {
    _ArchTab.all => l10n.archTabAll,
    _ArchTab.riscv => l10n.archTabRiscv,
    _ArchTab.arm64 => l10n.archTabArm64,
  };
}

/// Left-hand split-pane browser for searching, filtering by architecture,
/// and selecting a device model grouped by SoC.
class DeviceBrowserPane extends ConsumerStatefulWidget {
  const DeviceBrowserPane({
    super.key,
    required this.selectedGroup,
    required this.selectedModel,
    required this.onSelectDevice,
  });

  final DeviceGroupDto? selectedGroup;
  final String? selectedModel;
  final void Function(DeviceGroupDto group, String model) onSelectDevice;

  @override
  ConsumerState<DeviceBrowserPane> createState() => _DeviceBrowserPaneState();
}

class _DeviceBrowserPaneState extends ConsumerState<DeviceBrowserPane> {
  final TextEditingController _searchController = TextEditingController();
  _ArchTab _activeTab = _ArchTab.all;
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<DeviceGroupDto> _filterGroups(
    List<DeviceGroupDto> allGroups,
    AppLocalizations l10n,
  ) {
    final trimmed = _query.trim().toLowerCase();
    final result = <DeviceGroupDto>[];

    final requiredArch = _activeTab.arch;
    for (final group in allGroups) {
      if (requiredArch != null && group.arch != requiredArch) {
        continue;
      }

      if (trimmed.isEmpty) {
        result.add(group);
        continue;
      }

      final socMatches =
          group.soc.toLowerCase().contains(trimmed) ||
          l10n.devicePlatformLabel(group.soc).toLowerCase().contains(trimmed);
      final matchingDevices = socMatches
          ? group.devices
          : group.devices
                .where(
                  (d) =>
                      d.toLowerCase().contains(trimmed) ||
                      l10n.deviceModelLabel(d).toLowerCase().contains(trimmed),
                )
                .toList();

      if (matchingDevices.isEmpty) continue;
      result.add(
        DeviceGroupDto(
          arch: group.arch,
          soc: group.soc,
          devices: matchingDevices,
          flashMethods: group.flashMethods,
        ),
      );
    }

    return result;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
    final asyncGroups = ref.watch(deviceGroupsProvider);

    return Column(
      children: [
        _SearchField(
          controller: _searchController,
          query: _query,
          onChanged: (value) => setState(() => _query = value),
          onClear: () {
            _searchController.clear();
            setState(() => _query = '');
          },
        ),
        UnderlineTabBar<_ArchTab>(
          tabs: [
            for (final tab in _ArchTab.values)
              (value: tab, label: tab.label(l10n)),
          ],
          activeTab: _activeTab,
          onSelect: (tab) => setState(() => _activeTab = tab),
        ),
        Expanded(
          child: AsyncValueSwitcher<List<DeviceGroupDto>>(
            value: asyncGroups,
            minLoadingDuration: const Duration(milliseconds: 280),
            loading: (_) => const Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
            error: (_, error) => Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      l10n.failedToLoadDevices(error.message),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: palette.textSoft),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () => ref.invalidate(deviceGroupsProvider),
                      child: Text(l10n.retryLabel),
                    ),
                  ],
                ),
              ),
            ),
            data: (_, groups) {
              final visibleGroups = _filterGroups(groups, l10n);
              return visibleGroups.isEmpty
                  ? Center(
                      child: Text(
                        l10n.noMatchingDevices,
                        style: TextStyle(
                          fontSize: 12,
                          color: palette.textFaint,
                        ),
                      ),
                    )
                  : CustomScrollView(
                      slivers: [
                        for (final group in visibleGroups)
                          SliverMainAxisGroup(
                            slivers: [
                              SliverPersistentHeader(
                                pinned: true,
                                delegate: _SocHeaderDelegate(
                                  title: l10n.devicePlatformLabel(group.soc),
                                  backgroundColor: palette.surface,
                                  textColor: palette.textSecondary,
                                  borderColor: palette.border,
                                ),
                              ),
                              SliverList(
                                delegate: SliverChildBuilderDelegate((
                                  context,
                                  index,
                                ) {
                                  final model = group.devices[index];
                                  final isSelected =
                                      widget.selectedGroup?.arch ==
                                          group.arch &&
                                      widget.selectedGroup?.soc == group.soc &&
                                      widget.selectedModel == model;
                                  return _DeviceListTile(
                                    label: l10n.deviceModelLabel(model),
                                    isSelected: isSelected,
                                    onTap: () =>
                                        widget.onSelectDevice(group, model),
                                  );
                                }, childCount: group.devices.length),
                              ),
                            ],
                          ),
                      ],
                    );
            },
          ),
        ),
      ],
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.query,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final String query;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return SizedBox(
      height: kPaneHeaderHeight,
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        textAlignVertical: TextAlignVertical.center,
        style: TextStyle(fontSize: 13.5, color: palette.textSecondary),
        decoration: InputDecoration(
          isDense: true,
          constraints: const BoxConstraints.tightFor(height: kPaneHeaderHeight),
          hintText: context.l10n.searchDevicesHint,
          hintStyle: TextStyle(fontSize: 13.5, color: palette.textFaint),
          prefixIcon: Icon(Icons.search, size: 16, color: palette.textFaint),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 36,
            minHeight: kPaneHeaderHeight,
          ),
          suffixIconConstraints: const BoxConstraints(
            minWidth: 32,
            minHeight: kPaneHeaderHeight,
          ),
          suffixIcon: query.isEmpty
              ? null
              : IconButton(
                  onPressed: onClear,
                  icon: Icon(Icons.close, size: 15, color: palette.textSoft),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                ),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          border: UnderlineInputBorder(
            borderRadius: BorderRadius.zero,
            borderSide: BorderSide(color: palette.border),
          ),
          enabledBorder: UnderlineInputBorder(
            borderRadius: BorderRadius.zero,
            borderSide: BorderSide(color: palette.border),
          ),
          focusedBorder: UnderlineInputBorder(
            borderRadius: BorderRadius.zero,
            borderSide: BorderSide(color: palette.primaryBorder),
          ),
        ),
      ),
    );
  }
}

class _SocHeaderDelegate extends SliverPersistentHeaderDelegate {
  const _SocHeaderDelegate({
    required this.title,
    required this.backgroundColor,
    required this.textColor,
    required this.borderColor,
  });

  final String title;
  final Color backgroundColor;
  final Color textColor;
  final Color borderColor;

  @override
  double get minExtent => 36;

  @override
  double get maxExtent => 36;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return Container(
      height: 36,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: backgroundColor,
        border: Border(bottom: BorderSide(color: borderColor)),
        boxShadow: overlapsContent
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 2,
                  offset: const Offset(0, 1),
                ),
              ]
            : null,
      ),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: textColor,
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _SocHeaderDelegate oldDelegate) {
    return oldDelegate.title != title ||
        oldDelegate.backgroundColor != backgroundColor ||
        oldDelegate.textColor != textColor ||
        oldDelegate.borderColor != borderColor;
  }
}

class _DeviceListTile extends StatelessWidget {
  const _DeviceListTile({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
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
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: palette.border)),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: isSelected ? FontWeight.w500 : FontWeight.w400,
              color: isSelected ? palette.primaryText : palette.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
