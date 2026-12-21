import 'dart:async';

import 'package:deepin_ports_installer/core/error/app_error.dart';
import 'package:deepin_ports_installer/core/logging/app_logging.dart';
import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/core/state/catalog_providers.dart';
import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:result_dart/result_dart.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'manifest_provider.g.dart';

final _manifestLog = Logger('app.manifest');

@immutable
sealed class ManifestState {
  const ManifestState();
}

final class ManifestReady extends ManifestState {
  const ManifestReady({required this.fromCache, required this.imageCount});

  final bool fromCache;
  final int imageCount;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ManifestReady &&
          runtimeType == other.runtimeType &&
          fromCache == other.fromCache &&
          imageCount == other.imageCount;

  @override
  int get hashCode => Object.hash(runtimeType, fromCache, imageCount);
}

final class ManifestSkipped extends ManifestState {
  const ManifestSkipped();

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ManifestSkipped && runtimeType == other.runtimeType;

  @override
  int get hashCode => runtimeType.hashCode;
}

@Riverpod(keepAlive: true)
class ManifestNotifier extends _$ManifestNotifier {
  int _generation = 0;

  @override
  Future<ManifestState> build() async {
    final generation = ++_generation;
    final core = ref.watch(installerCoreProvider);
    final status = (await core.ensureManifest()).getOrThrow();
    if (status.fromCache) {
      unawaited(_backgroundRefresh(generation));
    }
    return ManifestReady(
      fromCache: status.fromCache,
      imageCount: status.imageCount.toInt(),
    );
  }

  Future<void> _backgroundRefresh(int generation) async {
    final core = ref.read(installerCoreProvider);
    final result = await guardAsyncResult(core.refreshManifest);
    if (!ref.mounted || _generation != generation) return;

    result.fold(
      (status) {
        final imageCount = status.imageCount.toInt();
        final previous = state.value;
        state = AsyncData(
          ManifestReady(fromCache: false, imageCount: imageCount),
        );
        if (previous is! ManifestReady || previous.imageCount != imageCount) {
          ref.invalidate(deviceImagesProvider);
        }
      },
      (error) {
        _manifestLog.warning(
          'Background manifest refresh failed: ${error.message}',
          error.cause,
          error.stackTrace,
        );
      },
    );
  }

  void retry() {
    ref.invalidateSelf();
  }

  void continueOffline() {
    _generation++;
    state = const AsyncData(ManifestSkipped());
  }

  AsyncAppResult<ManifestStatusDto> refresh() async {
    final generation = ++_generation;
    final link = ref.keepAlive();
    try {
      final core = ref.read(installerCoreProvider);
      final result = await guardAsyncResult(core.refreshManifest)
          .onFailure(logAppError);
      if (!ref.mounted || _generation != generation) return result;
      result.onSuccess((status) {
        state = AsyncData(
          ManifestReady(
            fromCache: false,
            imageCount: status.imageCount.toInt(),
          ),
        );
        ref.invalidate(deviceImagesProvider);
      });
      return result;
    } finally {
      link.close();
    }
  }
}
