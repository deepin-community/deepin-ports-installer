import 'package:deepin_ports_installer/core/models/cache.dart';
import 'package:deepin_ports_installer/core/state/installer_providers.dart';
import 'package:deepin_ports_installer/features/settings/widgets/clear_cache_dialog.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:deepin_ports_installer/widgets/async_state_switcher.dart';
import 'package:deepin_ports_installer/widgets/help_bubble_icon.dart';
import 'package:deepin_ports_installer/widgets/path_picker_field.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

typedef _Feedback = ({String message, bool isError});

class CacheSettingsPane extends ConsumerStatefulWidget {
  const CacheSettingsPane({super.key});

  @override
  ConsumerState<CacheSettingsPane> createState() => _CacheSettingsPaneState();
}

class _CacheSettingsPaneState extends ConsumerState<CacheSettingsPane> {
  bool _isBusy = false;
  bool _isClearing = false;
  bool _isRefreshingManifest = false;
  _Feedback? _feedback;

  Future<void> _runAction(
    Future<_Feedback?> Function() action, {
    bool clearing = false,
    bool refreshingManifest = false,
  }) async {
    if (_isBusy) return;
    setState(() {
      _isBusy = true;
      _isClearing = clearing;
      _isRefreshingManifest = refreshingManifest;
      _feedback = null;
    });
    try {
      final feedback = await action();
      if (mounted && feedback != null) {
        setState(() => _feedback = feedback);
      }
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
          _isClearing = false;
          _isRefreshingManifest = false;
        });
      }
    }
  }

  Future<void> _pickCacheDirectory(String currentDir) {
    return _runAction(() async {
      final pickResult = await ref.read(directoryPickerProvider)(
        dialogTitle: context.l10n.selectCacheDirectoryDialogTitle,
        initialDirectory: currentDir,
      );
      if (!mounted) return null;

      final error = pickResult.exceptionOrNull();
      if (error != null) {
        return (message: error.message, isError: true);
      }
      final picked = pickResult.getOrNull();
      if (picked is! FilePicked) return null;

      final updateResult = await ref
          .read(cacheInfoProvider.notifier)
          .setCacheDir(picked.path);
      if (!mounted) return null;
      return updateResult.fold(
        (_) => (message: context.l10n.cacheDirUpdatedMessage, isError: false),
        (err) => (message: err.message, isError: true),
      );
    });
  }

  Future<void> _resetCacheDirectory() {
    return _runAction(() async {
      final result = await ref.read(cacheInfoProvider.notifier).resetCacheDir();
      if (!mounted) return null;
      return result.fold(
        (_) => (message: context.l10n.cacheDirResetMessage, isError: false),
        (err) => (message: err.message, isError: true),
      );
    });
  }

  Future<void> _clearCache(CacheInfoDto info) async {
    if (_isBusy) return;
    final confirmed = await showClearCacheDialog(
      context,
      formattedSize: info.formattedSize,
    );
    if (confirmed != true || !mounted) return;

    await _runAction(clearing: true, () async {
      final result = await ref.read(cacheInfoProvider.notifier).clearCache();
      if (!mounted) return null;
      final l10n = context.l10n;
      return result.fold((cleared) {
        final isEmpty =
            cleared.freedBytes == BigInt.zero &&
            cleared.removedFiles == BigInt.zero;
        return (
          message: isEmpty
              ? l10n.cacheAlreadyEmptyMessage
              : l10n.cacheClearedMessage(cleared.formattedFreedSize),
          isError: false,
        );
      }, (err) => (message: err.message, isError: true));
    });
  }

  Future<void> _refreshManifest() {
    return _runAction(refreshingManifest: true, () async {
      final result = await ref.read(manifestProvider.notifier).refresh();
      if (!mounted) return null;
      return result.fold(
        (_) => (message: context.l10n.manifestUpdatedMessage, isError: false),
        (err) => (message: err.message, isError: true),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
    final asyncInfo = ref.watch(cacheInfoProvider);
    final asyncManifest = ref.watch(manifestProvider);
    final isFlashing = ref.watch(
      flashProvider.select((s) => s?.phase.isActive ?? false),
    );

    return AsyncValueSwitcher<CacheInfoDto>(
      value: asyncInfo,
      loading: (_) => const Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
      error: (_, error) => Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.failedToLoadCacheInfo(error.message),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: palette.textSoft),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => ref.invalidate(cacheInfoProvider),
                child: Text(l10n.retryLabel),
              ),
            ],
          ),
        ),
      ),
      data: (_, info) {
        final canMutate = !_isBusy && !isFlashing;
        final canClear = canMutate && !info.isEmpty;
        final usageText = info.isEmpty
            ? l10n.cacheEmptyStatus
            : l10n.cacheSizeSummary(info.formattedSize, info.fileCount.toInt());
        final manifestState = asyncManifest.asData?.value;
        final manifestStatusText = switch (manifestState) {
          ManifestReady(:final imageCount) => l10n.manifestImageCountSummary(
            imageCount,
          ),
          _ => l10n.manifestNotLoadedStatus,
        };

        return LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          l10n.cacheDirectoryLabel,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: palette.textStrong,
                          ),
                        ),
                        const SizedBox(width: 4),
                        HelpBubbleIcon(message: l10n.cacheDirectoryDescription),
                      ],
                    ),
                    const SizedBox(height: 6),
                    PathPickerField(
                      icon: Icons.folder_outlined,
                      placeholder: info.defaultCacheDir,
                      placeholderTooltip: info.defaultCacheDir,
                      selectedPath: info.isCustom ? info.cacheDir : null,
                      showBasename: false,
                      clearTooltip: l10n.resetCacheDirectoryLabel,
                      disabled: !canMutate,
                      onPick: () => _pickCacheDirectory(info.cacheDir),
                      onClear: _resetCacheDirectory,
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            usageText,
                            style: TextStyle(
                              fontSize: 12,
                              color: palette.textMuted,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          onPressed: canClear ? () => _clearCache(info) : null,
                          tooltip: _isClearing
                              ? l10n.clearingCacheLabel
                              : l10n.clearCacheLabel,
                          iconSize: 16,
                          padding: const EdgeInsets.all(6),
                          constraints: const BoxConstraints.tightFor(
                            width: 28,
                            height: 28,
                          ),
                          style: IconButton.styleFrom(
                            foregroundColor: palette.danger,
                            disabledForegroundColor: palette.textFaint,
                            hoverColor: palette.danger.withValues(alpha: 0.08),
                            shape: const RoundedRectangleBorder(),
                          ),
                          icon: _isClearing
                              ? SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: palette.danger,
                                  ),
                                )
                              : const Icon(Icons.delete_outline_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Text(
                          l10n.manifestSectionLabel,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: palette.textStrong,
                          ),
                        ),
                        const SizedBox(width: 4),
                        HelpBubbleIcon(message: l10n.manifestDescription),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            manifestStatusText,
                            style: TextStyle(
                              fontSize: 12,
                              color: palette.textMuted,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          onPressed: canMutate ? _refreshManifest : null,
                          tooltip: _isRefreshingManifest
                              ? l10n.refreshingManifestLabel
                              : l10n.refreshManifestLabel,
                          iconSize: 16,
                          padding: const EdgeInsets.all(6),
                          constraints: const BoxConstraints.tightFor(
                            width: 28,
                            height: 28,
                          ),
                          style: IconButton.styleFrom(
                            foregroundColor: palette.primaryText,
                            disabledForegroundColor: palette.textFaint,
                            hoverColor: palette.primary.withValues(alpha: 0.08),
                            shape: const RoundedRectangleBorder(),
                          ),
                          icon: _isRefreshingManifest
                              ? SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: palette.primaryText,
                                  ),
                                )
                              : const Icon(Icons.refresh_rounded),
                        ),
                      ],
                    ),
                    if (isFlashing) ...[
                      const SizedBox(height: 12),
                      _InlineStatusNote(
                        icon: Icons.lock_outline_rounded,
                        color: palette.warning,
                        message: l10n.cacheLockedWhileFlashing,
                      ),
                    ] else if (_feedback != null) ...[
                      const SizedBox(height: 12),
                      _InlineStatusNote(
                        icon: _feedback!.isError
                            ? Icons.error_outline_rounded
                            : Icons.check_circle_outline_rounded,
                        color: _feedback!.isError
                            ? palette.danger
                            : palette.success,
                        message: _feedback!.message,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _InlineStatusNote extends StatelessWidget {
  const _InlineStatusNote({
    required this.icon,
    required this.color,
    required this.message,
  });

  final IconData icon;
  final Color color;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 14, color: color),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            message,
            style: TextStyle(fontSize: 12, height: 1.4, color: color),
          ),
        ),
      ],
    );
  }
}
