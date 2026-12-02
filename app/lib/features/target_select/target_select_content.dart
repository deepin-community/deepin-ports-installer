import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/target.dart';
import '../../core/state/installer_providers.dart';
import '../../theme/app_theme.dart';

/// Target drive selection view, decoupled from the dialog shell so it can be
/// embedded inside [AppDialog] or hosted independently.
class TargetSelectContent extends ConsumerStatefulWidget {
  const TargetSelectContent({
    super.key,
    required this.onCancel,
    required this.onConfirm,
    this.targets,
    this.initialSelection,
  });

  final VoidCallback onCancel;
  final ValueChanged<TargetDevice> onConfirm;
  final List<TargetDevice>? targets;
  final TargetDevice? initialSelection;

  @override
  ConsumerState<TargetSelectContent> createState() =>
      _TargetSelectContentState();
}

class _TargetSelectContentState extends ConsumerState<TargetSelectContent> {
  TargetDevice? _selected;

  @override
  void initState() {
    super.initState();
    _selected =
        widget.initialSelection ?? ref.read(installerStateProvider).selectedTarget;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final targets = widget.targets ??
        switch (ref.watch(targetsProvider)) {
          AsyncData(:final value) => value,
          _ => const <TargetDevice>[],
        };

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Select target device',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: palette.textStrong,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Preview mode — mock removable drives',
            style: TextStyle(fontSize: 12.5, color: palette.textSoft),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: targets.isEmpty
                ? Center(
                    child: Text(
                      'No target drives detected.',
                      style: TextStyle(
                        fontSize: 13,
                        color: palette.textFaint,
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: targets.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final target = targets[index];
                      final isSelected = _selected == target;
                      return _TargetOptionTile(
                        target: target,
                        isSelected: isSelected,
                        onTap: () => setState(() => _selected = target),
                      );
                    },
                  ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: widget.onCancel,
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _selected == null
                    ? null
                    : () => widget.onConfirm(_selected!),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: const Text('Confirm'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TargetOptionTile extends StatelessWidget {
  const _TargetOptionTile({
    required this.target,
    required this.isSelected,
    required this.onTap,
  });

  final TargetDevice target;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return Material(
      color: isSelected ? palette.primarySoft : palette.surface,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isSelected ? palette.primaryBorder : palette.border,
            ),
          ),
          child: Row(
            children: [
              Icon(
                target.busType == 'MMC'
                    ? Icons.sd_storage_outlined
                    : Icons.usb_rounded,
                size: 20,
                color: isSelected ? palette.primaryText : palette.textMuted,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      target.name,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: isSelected
                            ? palette.primaryText
                            : palette.textStrong,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${target.description} · ${target.formattedSize}',
                      style: TextStyle(fontSize: 12, color: palette.textSoft),
                    ),
                  ],
                ),
              ),
              Icon(
                isSelected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                size: 18,
                color: isSelected ? palette.primary : palette.borderHover,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
