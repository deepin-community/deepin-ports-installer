import 'package:deepin_ports_installer/core/error/app_error.dart';
import 'package:deepin_ports_installer/core/logging/app_logging.dart';
import 'package:deepin_ports_installer/core/repository/rust_installer_core.dart';
import 'package:deepin_ports_installer/core/state/cache_provider.dart';
import 'package:deepin_ports_installer/core/state/catalog_providers.dart';
import 'package:deepin_ports_installer/rust/api/config.dart';
import 'package:material_ui/material_ui.dart';
import 'package:result_dart/result_dart.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

export 'package:deepin_ports_installer/rust/api/config.dart'
    show ConfigDto, ThemeModeDto;

part 'config_provider.g.dart';

extension ConfigDtoX on ConfigDto {
  ThemeMode get themeMode => switch (theme) {
    ThemeModeDto.system => ThemeMode.system,
    ThemeModeDto.light => ThemeMode.light,
    ThemeModeDto.dark => ThemeMode.dark,
  };
}

ThemeModeDto _toDto(ThemeMode mode) => switch (mode) {
  ThemeMode.system => ThemeModeDto.system,
  ThemeMode.light => ThemeModeDto.light,
  ThemeMode.dark => ThemeModeDto.dark,
};

/// Holds and persists all user configuration stored in `config.toml`.
@Riverpod(keepAlive: true)
class ConfigNotifier() extends _$ConfigNotifier {
  static const ConfigDto _fallbackConfig = ConfigDto(
    theme: ThemeModeDto.system,
    cacheDir: '',
    defaultCacheDir: '',
    configPath: '',
    isCustomCacheDir: false,
  );

  @override
  ConfigDto build() {
    final result = ref
        .watch(installerCoreProvider)
        .getConfig()
        .onFailure(logAppError);
    return result.fold((config) => config, (_) => _fallbackConfig);
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (state.themeMode == mode) return;
    final dto = _toDto(mode);
    state = ConfigDto(
      theme: dto,
      cacheDir: state.cacheDir,
      defaultCacheDir: state.defaultCacheDir,
      configPath: state.configPath,
      isCustomCacheDir: state.isCustomCacheDir,
    );
    final result = await guardAsyncResult(
      () => ref.read(installerCoreProvider).setThemeMode(dto),
    ).onFailure(logAppError);
    if (!ref.mounted) return;
    result.onSuccess((updated) => state = updated);
  }

  AsyncAppResult<ConfigDto> _updateCacheDir(
    AsyncAppResult<ConfigDto> Function(RustInstallerCore core) action,
  ) async {
    final link = ref.keepAlive();
    try {
      final core = ref.read(installerCoreProvider);
      final result = await guardAsyncResult(() => action(core))
          .onFailure(logAppError);
      if (!ref.mounted) return result;
      result.onSuccess((updated) {
        state = updated;
        ref.invalidate(cacheUsageProvider);
      });
      return result;
    } finally {
      link.close();
    }
  }

  AsyncAppResult<ConfigDto> setCacheDir(String path) =>
      _updateCacheDir((core) => core.setCacheDir(path));

  AsyncAppResult<ConfigDto> resetCacheDir() =>
      _updateCacheDir((core) => core.resetCacheDir());
}
