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
    final asyncTargets = widget.targets != null
        ? AsyncData(widget.targets!)
        : ref.watch(targetsProvider);
    final targets = asyncTargets.maybeWhen(
      data: (value) => value,
      orElse: () => const <TargetDevice>[],
    );
    final canConfirm = _selected != null && targets.contains(_selected);

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: asyncTargets.when(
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
                        'Failed to scan targets: $error',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: palette.textSoft,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: () => ref.invalidate(targetsProvider),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              ),
              data: (value) => value.isEmpty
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
                      itemCount: value.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final target = value[index];
                        final isSelected = _selected == target;
                        return _TargetOptionTile(
                          target: target,
                          isSelected: isSelected,
                          onTap: () => setState(() => _selected = target),
                        );
                      },
                    ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (widget.targets == null)
                TextButton.icon(
                  onPressed: asyncTargets.isLoading
                      ? null
                      : () => ref.invalidate(targetsProvider),
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('Refresh'),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    shape: const RoundedRectangleBorder(),
                  ),
                ),
              const Spacer(),
              TextButton(
                onPressed: widget.onCancel,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  shape: const RoundedRectangleBorder(),
                ),
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: canConfirm ? () => widget.onConfirm(_selected!) : null,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  shape: const RoundedRectangleBorder(),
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

  IconData _targetIcon() {
    if (target.busType == 'MMC') {
      return Icons.sd_storage_outlined;
    }
    if (target.kind != TargetKind.block || target.busType == 'USB') {
      return Icons.usb_rounded;
    }
    return Icons.storage_outlined;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return Material(
      color: isSelected ? palette.primarySoft : palette.surface,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            border: Border.all(
              color: isSelected ? palette.primaryBorder : palette.border,
            ),
          ),
          child: Row(
            children: [
              Icon(
                _targetIcon(),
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
                      target.subtitle,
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
