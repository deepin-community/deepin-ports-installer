import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/device.dart';
import '../../core/state/installer_providers.dart';
import '../../l10n/flash_l10n.dart';
import '../../theme/app_theme.dart';
import '../../widgets/help_bubble_icon.dart';

const double _paneHeaderHeight = 38;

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

enum _ImageSourceTab {
  online('Online'),
  local('Local');

  const _ImageSourceTab(this.label);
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
  DeviceGroup? _selectedGroup;
  String? _selectedModel;
  String? _selectedFlashVia;
  bool _useLocalImage = false;
  String? _localImagePath;
  final Map<String, Map<String, String>> _extraFilesByVia = {};
  bool _isPickingFile = false;

  @override
  void initState() {
    super.initState();
    final initial =
        widget.initialSelection ?? ref.read(installerStateProvider).selectedDevice;
    if (initial != null) {
      _selectedGroup = initial.group;
      _selectedModel = initial.model;
      final defaultVia = initial.group.flashMethods.isNotEmpty
          ? initial.group.flashMethods.first.id
          : null;
      final via = initial.flashVia ?? defaultVia;
      _selectedFlashVia = via;
      if (initial.localImagePath != null && initial.localImagePath!.isNotEmpty) {
        _useLocalImage = true;
        _localImagePath = initial.localImagePath;
      }
      if (via != null && initial.extraFiles.isNotEmpty) {
        _extraFilesByVia[via] = Map<String, String>.from(initial.extraFiles);
      }
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  FlashMethod? get _activeMethod {
    final group = _selectedGroup;
    if (group == null || group.flashMethods.isEmpty) return null;
    for (final method in group.flashMethods) {
      if (method.id == _selectedFlashVia) {
        return method;
      }
    }
    return group.flashMethods.first;
  }

  Map<String, String> get _currentExtraFiles {
    final method = _activeMethod;
    if (method == null) return const {};
    return _extraFilesByVia[method.id] ?? const {};
  }

  bool get _hasMissingLocalImage {
    final method = _activeMethod;
    if (method == null || !method.needsImage || !_useLocalImage) return false;
    return _localImagePath == null || _localImagePath!.isEmpty;
  }

  bool get _hasMissingExtraFiles {
    final method = _activeMethod;
    if (method == null) return false;
    final extras = _currentExtraFiles;
    for (final role in method.extraRoles) {
      final path = extras[role.slug];
      if (path == null || path.isEmpty) {
        return true;
      }
    }
    return false;
  }

  bool get _canConfirm {
    if (_selectedGroup == null || _selectedModel == null) return false;
    return !_hasMissingLocalImage && !_hasMissingExtraFiles;
  }

  void _selectDevice(DeviceGroup group, String model) {
    final sameGroup = _selectedGroup != null &&
        _selectedGroup!.arch == group.arch &&
        _selectedGroup!.soc == group.soc;
    if (sameGroup && _selectedModel == model) {
      return;
    }

    setState(() {
      _selectedGroup = group;
      _selectedModel = model;
      if (!sameGroup) {
        _selectedFlashVia =
            group.flashMethods.isNotEmpty ? group.flashMethods.first.id : null;
        _useLocalImage = false;
        _localImagePath = null;
        _extraFilesByVia.clear();
      }
    });
  }

  void _selectFlashMethod(String methodId) {
    if (_selectedFlashVia == methodId) return;
    setState(() {
      _selectedFlashVia = methodId;
    });
  }

  Future<void> _pickExtraFile(FlashMethod method, ExtraFileRole role) async {
    if (_isPickingFile) return;
    final group = _selectedGroup;
    if (group == null) return;
    final expectedArch = group.arch;
    final expectedSoc = group.soc;
    final l10n = context.l10n;
    final dialogTitle = l10n.selectExtraFileDialogTitle(
      role.label(l10n),
      role.hintFor(method.via),
    );

    setState(() => _isPickingFile = true);
    try {
      final path = await ref.read(filePickerProvider)(
        dialogTitle: dialogTitle,
      );
      if (!mounted || path == null || path.isEmpty) return;
      if (_selectedGroup?.arch != expectedArch ||
          _selectedGroup?.soc != expectedSoc) {
        return;
      }
      setState(() {
        _extraFilesByVia.putIfAbsent(method.id, () => {})[role.slug] = path;
      });
    } finally {
      if (mounted) {
        setState(() => _isPickingFile = false);
      }
    }
  }

  void _clearExtraFile(FlashMethod method, ExtraFileRole role) {
    setState(() {
      _extraFilesByVia[method.id]?.remove(role.slug);
    });
  }

  Future<void> _pickLocalImage() async {
    if (_isPickingFile) return;
    final group = _selectedGroup;
    if (group == null) return;
    final expectedArch = group.arch;
    final expectedSoc = group.soc;
    final dialogTitle = context.l10n.selectLocalImageDialogTitle;

    setState(() => _isPickingFile = true);
    try {
      final path = await ref.read(filePickerProvider)(
        dialogTitle: dialogTitle,
      );
      if (!mounted || path == null || path.isEmpty) return;
      if (_selectedGroup?.arch != expectedArch ||
          _selectedGroup?.soc != expectedSoc) {
        return;
      }
      setState(() {
        _localImagePath = path;
      });
    } finally {
      if (mounted) {
        setState(() => _isPickingFile = false);
      }
    }
  }

  void _handleConfirm() {
    final group = _selectedGroup;
    final model = _selectedModel;
    if (group == null || model == null || !_canConfirm) return;

    final method = _activeMethod;
    final extras = <String, String>{};
    if (method != null) {
      final map = _currentExtraFiles;
      for (final role in method.extraRoles) {
        final path = map[role.slug];
        if (path != null && path.isNotEmpty) {
          extras[role.slug] = path;
        }
      }
    }

    widget.onConfirm(
      SelectedDevice(
        group: group,
        model: model,
        flashVia: method?.id,
        localImagePath:
            method != null && method.needsImage && _useLocalImage
                ? _localImagePath
                : null,
        extraFiles: Map<String, String>.unmodifiable(extras),
      ),
    );
  }

  Widget _buildConfirmButton() {
    return FilledButton(
      onPressed: _canConfirm ? _handleConfirm : null,
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 10,
        ),
        shape: const RoundedRectangleBorder(),
      ),
      child: const Text('Confirm'),
    );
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
            flashMethods: group.flashMethods,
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
    final hasDevice = _selectedGroup != null && _selectedModel != null;
    final activeMethod = _activeMethod;
    final currentExtras = _currentExtraFiles;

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
              _UnderlineTabBar<_ArchTab>(
                tabs: [
                  for (final tab in _ArchTab.values) (value: tab, label: tab.label),
                ],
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
                                        final isSelected =
                                            _selectedGroup?.arch ==
                                                    group.arch &&
                                                _selectedGroup?.soc ==
                                                    group.soc &&
                                                _selectedModel == model;
                                        return _DeviceListTile(
                                          label: model,
                                          isSelected: isSelected,
                                          onTap: () =>
                                              _selectDevice(group, model),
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
                if (!hasDevice)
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
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (hasDevice && activeMethod != null && activeMethod.needsImage)
                      _UnderlineTabBar<_ImageSourceTab>(
                        tabs: [
                          for (final tab in _ImageSourceTab.values)
                            (value: tab, label: tab.label),
                        ],
                        activeTab: _useLocalImage
                            ? _ImageSourceTab.local
                            : _ImageSourceTab.online,
                        onSelect: (tab) {
                          setState(
                            () => _useLocalImage = tab == _ImageSourceTab.local,
                          );
                        },
                      ),
                    Expanded(
                      child: !hasDevice
                          ? Padding(
                              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(
                                    child: Center(
                                      child: Text(
                                        'Select a device to continue',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 14,
                                          color: palette.textFaint,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Align(
                                    alignment: Alignment.bottomRight,
                                    child: _buildConfirmButton(),
                                  ),
                                ],
                              ),
                            )
                          : _DeviceOptionsPane(
                              methods: _selectedGroup!.flashMethods,
                              activeMethod: activeMethod,
                              useLocalImage: _useLocalImage,
                              localImagePath: _localImagePath,
                              extraFiles: currentExtras,
                              isPickingFile: _isPickingFile,
                              onSelectMethod: _selectFlashMethod,
                              onPickLocalImage: _pickLocalImage,
                              onClearLocalImage: () {
                                setState(() => _localImagePath = null);
                              },
                              onPickExtraFile: (role) {
                                if (activeMethod != null) {
                                  _pickExtraFile(activeMethod, role);
                                }
                              },
                              onClearExtraFile: (role) {
                                if (activeMethod != null) {
                                  _clearExtraFile(activeMethod, role);
                                }
                              },
                              confirmButton: _buildConfirmButton(),
                            ),
                    ),
                  ],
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

    return SizedBox(
      height: _paneHeaderHeight,
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        textAlignVertical: TextAlignVertical.center,
        style: TextStyle(fontSize: 13.5, color: palette.textSecondary),
        decoration: InputDecoration(
          isDense: true,
          constraints: const BoxConstraints.tightFor(height: _paneHeaderHeight),
          hintText: 'Search devices, e.g. visionfive-2, radxa-rock-5',
          hintStyle: TextStyle(fontSize: 13.5, color: palette.textFaint),
          prefixIcon: Icon(Icons.search, size: 16, color: palette.textFaint),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 36,
            minHeight: _paneHeaderHeight,
          ),
          suffixIconConstraints: const BoxConstraints(
            minWidth: 32,
            minHeight: _paneHeaderHeight,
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

class _UnderlineTabBar<T> extends StatelessWidget {
  const _UnderlineTabBar({
    required this.tabs,
    required this.activeTab,
    required this.onSelect,
  });

  final List<({T value, String label})> tabs;
  final T activeTab;
  final ValueChanged<T> onSelect;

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
                height: _paneHeaderHeight,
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

class _DeviceOptionsPane extends StatelessWidget {
  const _DeviceOptionsPane({
    required this.methods,
    required this.activeMethod,
    required this.useLocalImage,
    required this.localImagePath,
    required this.extraFiles,
    required this.isPickingFile,
    required this.onSelectMethod,
    required this.onPickLocalImage,
    required this.onClearLocalImage,
    required this.onPickExtraFile,
    required this.onClearExtraFile,
    required this.confirmButton,
  });

  final List<FlashMethod> methods;
  final FlashMethod? activeMethod;
  final bool useLocalImage;
  final String? localImagePath;
  final Map<String, String> extraFiles;
  final bool isPickingFile;
  final ValueChanged<String> onSelectMethod;
  final VoidCallback onPickLocalImage;
  final VoidCallback onClearLocalImage;
  final ValueChanged<ExtraFileRole> onPickExtraFile;
  final ValueChanged<ExtraFileRole> onClearExtraFile;
  final Widget confirmButton;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
    final method = activeMethod;
    final showMethodSelector = methods.length > 1;
    final showLocalImagePicker =
        method != null && method.needsImage && useLocalImage;

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: math.max(0.0, constraints.maxHeight - 32),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (method != null) ...[
                      if (showLocalImagePicker) ...[
                        _FilePickerField(
                          placeholder: l10n.selectLocalImagePlaceholder,
                          selectedPath: localImagePath,
                          disabled: isPickingFile,
                          onPick: onPickLocalImage,
                          onClear: onClearLocalImage,
                        ),
                      ] else if (method.needsImage &&
                          !useLocalImage &&
                          !showMethodSelector &&
                          method.extraRoles.isEmpty) ...[
                        Text(
                          l10n.latestOnlineImageHint,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: palette.textSoft,
                          ),
                        ),
                      ],
                      if (showMethodSelector) ...[
                        if (showLocalImagePicker) const SizedBox(height: 14),
                        Text(
                          'Flash method',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: palette.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        for (int i = 0; i < methods.length; i++) ...[
                          if (i > 0) const SizedBox(height: 6),
                          _FlashMethodOptionTile(
                            method: methods[i],
                            isSelected: methods[i].id == method.id,
                            onTap: () => onSelectMethod(methods[i].id),
                          ),
                        ],
                      ],
                      if (method.extraRoles.isNotEmpty) ...[
                        if (showLocalImagePicker || showMethodSelector)
                          const SizedBox(height: 14),
                        Text(
                          'Required files',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: palette.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        for (int i = 0; i < method.extraRoles.length; i++) ...[
                          if (i > 0) const SizedBox(height: 8),
                          _ExtraFileRow(
                            via: method.via,
                            role: method.extraRoles[i],
                            selectedPath:
                                extraFiles[method.extraRoles[i].slug],
                            disabled: isPickingFile,
                            onPick: () =>
                                onPickExtraFile(method.extraRoles[i]),
                            onClear: () =>
                                onClearExtraFile(method.extraRoles[i]),
                          ),
                        ],
                      ],
                    ],
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Align(
                    alignment: Alignment.bottomRight,
                    child: confirmButton,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _FlashMethodOptionTile extends StatelessWidget {
  const _FlashMethodOptionTile({
    required this.method,
    required this.isSelected,
    required this.onTap,
  });

  final FlashMethod method;
  final bool isSelected;
  final VoidCallback onTap;

  IconData _methodIcon() {
    if (method.id.startsWith('fastboot') || method.id.startsWith('rk-')) {
      return Icons.usb_rounded;
    }
    return Icons.storage_outlined;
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
          decoration: BoxDecoration(
            border: Border.all(
              color: isSelected ? palette.primaryBorder : palette.border,
            ),
          ),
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

class _ExtraFileRow extends StatelessWidget {
  const _ExtraFileRow({
    required this.via,
    required this.role,
    required this.selectedPath,
    required this.disabled,
    required this.onPick,
    required this.onClear,
  });

  final FlashViaKind via;
  final ExtraFileRole role;
  final String? selectedPath;
  final bool disabled;
  final VoidCallback onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
    final hint = role.hintFor(via);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              role.label(l10n),
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: palette.textSecondary,
              ),
            ),
            const SizedBox(width: 4),
            HelpBubbleIcon(message: hint),
          ],
        ),
        const SizedBox(height: 4),
        _FilePickerField(
          placeholder: l10n.selectFilePlaceholder(hint),
          selectedPath: selectedPath,
          disabled: disabled,
          onPick: onPick,
          onClear: onClear,
        ),
      ],
    );
  }
}

class _FilePickerField extends StatelessWidget {
  const _FilePickerField({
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
        color: hasFile ? palette.primarySoft.withValues(alpha: 0.45) : palette.canvas,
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
