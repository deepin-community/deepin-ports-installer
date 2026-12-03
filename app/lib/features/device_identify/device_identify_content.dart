import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/device.dart';
import '../../core/state/installer_providers.dart';
import '../../theme/app_theme.dart';

const String _devicesWatermarkSvg =
    '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
    '<path d="M4,6H22V4H4C2.9,4 2,4.9 2,6V17H0V20H14V17H4V6M23,8H17C16.45,8 '
    '16,8.45 16,9V19C16,19.55 16.45,20 17,20H23C23.55,20 24,19.55 24,19V9C24,'
    '8.45 23.55,8 23,8M22,17H18V10H22V17Z"/>'
    '</svg>';

enum _ArchTab {
  all('All'),
  riscv('RISC-V'),
  arm64('ARM64');

  const _ArchTab(this.label);
  final String label;
}

/// Split-pane device identification view, decoupled from the dialog shell so it
/// can be embedded either inside [AppDialog] or as a standalone surface.
class DeviceIdentifyContent extends ConsumerStatefulWidget {
  const DeviceIdentifyContent({
    super.key,
    required this.onConfirm,
    this.groups,
    this.initialSelection,
  });

  final ValueChanged<SelectedDevice> onConfirm;
  final List<DeviceGroup>? groups;
  final SelectedDevice? initialSelection;

  @override
  ConsumerState<DeviceIdentifyContent> createState() =>
      _DeviceIdentifyContentState();
}

class _DeviceIdentifyContentState extends ConsumerState<DeviceIdentifyContent> {
  final TextEditingController _searchController = TextEditingController();
  _ArchTab _activeTab = _ArchTab.all;
  String _query = '';
  SelectedDevice? _selected;

  @override
  void initState() {
    super.initState();
    _selected =
        widget.initialSelection ?? ref.read(installerStateProvider).selectedDevice;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<DeviceGroup> _filterGroups(List<DeviceGroup> allGroups) {
    final trimmed = _query.trim().toLowerCase();
    final result = <DeviceGroup>[];

    for (final group in allGroups) {
      if (_activeTab == _ArchTab.riscv && group.arch != DeviceArch.riscv) {
        continue;
      }
      if (_activeTab == _ArchTab.arm64 && group.arch != DeviceArch.arm64) {
        continue;
      }

      if (trimmed.isEmpty) {
        result.add(group);
        continue;
      }

      final socMatches = group.soc.toLowerCase().contains(trimmed);
      final matchingDevices = socMatches
          ? group.devices
          : group.devices
              .where((d) => d.toLowerCase().contains(trimmed))
              .toList();

      if (matchingDevices.isNotEmpty) {
        result.add(
          DeviceGroup(
            arch: group.arch,
            platform: group.platform,
            soc: group.soc,
            devices: matchingDevices,
            links: group.links,
            flashVia: group.flashVia,
          ),
        );
      }
    }

    return result;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final asyncGroups = widget.groups != null
        ? AsyncData(widget.groups!)
        : ref.watch(deviceGroupsProvider);
    final visibleGroups = asyncGroups.maybeWhen(
      data: _filterGroups,
      orElse: () => const <DeviceGroup>[],
    );

    return Row(
      children: [
        Expanded(
          child: Column(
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
              _ArchTabBar(
                activeTab: _activeTab,
                onSelect: (tab) => setState(() => _activeTab = tab),
              ),
              Expanded(
                child: asyncGroups.when(
                  loading: () => const Center(
                    child: SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                  error: (error, _) => Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Failed to load devices: $error',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              color: palette.textSoft,
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextButton(
                            onPressed: () =>
                                ref.invalidate(deviceGroupsProvider),
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  data: (_) => visibleGroups.isEmpty
                      ? Center(
                          child: Text(
                            'No matching devices.',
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
                                      title: group.soc,
                                      backgroundColor: palette.surface,
                                      textColor: palette.textSecondary,
                                      borderColor: palette.border,
                                    ),
                                  ),
                                  SliverList(
                                    delegate: SliverChildBuilderDelegate(
                                      (context, index) {
                                        final model = group.devices[index];
                                        final candidate = SelectedDevice(
                                          group: group,
                                          model: model,
                                        );
                                        final isSelected =
                                            _selected == candidate;
                                        return _DeviceListTile(
                                          label: model,
                                          isSelected: isSelected,
                                          onTap: () => setState(
                                            () => _selected = candidate,
                                          ),
                                        );
                                      },
                                      childCount: group.devices.length,
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
        VerticalDivider(width: 1, thickness: 1, color: palette.border),
        Expanded(
          child: ClipRect(
            child: Stack(
              children: [
                Positioned(
                  right: -16,
                  top: -24,
                  child: IgnorePointer(
                    child: Transform.rotate(
                      angle: 12 * math.pi / 180,
                      child: SvgPicture.string(
                        _devicesWatermarkSvg,
                        width: 140,
                        height: 140,
                        colorFilter: ColorFilter.mode(
                          palette.textFaint.withValues(alpha: 0.2),
                          BlendMode.srcIn,
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: _selected == null
                            ? Center(
                                child: Text(
                                  'Select a device to continue',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: palette.textFaint,
                                  ),
                                ),
                              )
                            : _SelectedDeviceDetail(device: _selected!),
                      ),
                      Align(
                        alignment: Alignment.bottomRight,
                        child: FilledButton(
                          onPressed: _selected == null
                              ? null
                              : () => widget.onConfirm(_selected!),
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 10,
                            ),
                            shape: const RoundedRectangleBorder(),
                          ),
                          child: const Text('Confirm'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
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

    return TextField(
      controller: controller,
      onChanged: onChanged,
      textAlignVertical: TextAlignVertical.center,
      style: TextStyle(fontSize: 13.5, color: palette.textSecondary),
      decoration: InputDecoration(
        isDense: true,
        hintText: 'Search devices, e.g. visionfive-2, radxa-rock-5',
        hintStyle: TextStyle(fontSize: 13.5, color: palette.textFaint),
        prefixIcon: Icon(Icons.search, size: 16, color: palette.textFaint),
        prefixIconConstraints: const BoxConstraints(
          minWidth: 36,
          minHeight: 36,
        ),
        suffixIconConstraints: const BoxConstraints(
          minWidth: 32,
          minHeight: 36,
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
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 8,
        ),
        border: UnderlineInputBorder(
          borderSide: BorderSide(color: palette.border),
        ),
        enabledBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: palette.border),
        ),
        focusedBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: palette.primaryBorder),
        ),
      ),
    );
  }
}

class _ArchTabBar extends StatelessWidget {
  const _ArchTabBar({
    required this.activeTab,
    required this.onSelect,
  });

  final _ArchTab activeTab;
  final ValueChanged<_ArchTab> onSelect;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return Row(
      children: [
        for (final tab in _ArchTab.values)
          Expanded(
            child: InkWell(
              onTap: () => onSelect(tab),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      width: tab == activeTab ? 2 : 1,
                      color:
                          tab == activeTab ? palette.primary : palette.border,
                    ),
                  ),
                ),
                child: Text(
                  tab.label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight:
                        tab == activeTab ? FontWeight.w500 : FontWeight.w400,
                    color: tab == activeTab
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

class _SelectedDeviceDetail extends StatelessWidget {
  const _SelectedDeviceDetail({required this.device});

  final SelectedDevice device;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final group = device.group;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: palette.primarySoft,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: palette.primaryBorder.withValues(alpha: 0.45),
            ),
          ),
          child: Text(
            group.arch.label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: palette.primaryText,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          device.model,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: palette.textStrong,
          ),
        ),
        const SizedBox(height: 14),
        _MetadataRow(label: 'Platform', value: group.platform),
        const SizedBox(height: 6),
        _MetadataRow(label: 'SoC', value: group.soc),
        if (group.flashVia.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Flash methods',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: palette.textSoft,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final method in group.flashVia)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: palette.surface,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: palette.border),
                  ),
                  child: Text(
                    method,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: palette.textSecondary,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _MetadataRow extends StatelessWidget {
  const _MetadataRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return Row(
      children: [
        SizedBox(
          width: 72,
          child: Text(
            label,
            style: TextStyle(fontSize: 12.5, color: palette.textSoft),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: palette.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}
