import 'dart:async';

import 'package:deepin_ports_installer/core/error/app_error.dart';
import 'package:deepin_ports_installer/core/logging/app_logging.dart';
import 'package:deepin_ports_installer/core/models/device.dart';

class const _FileCheck({
  required final String path,
  final FlashViaDto? via,
  final FileCheckDto? result,
}) {}

class const FileValidation({
  required final FileCheckDto? localImageIssue,
  required final Map<ArtifactRoleDto, FileCheckDto> customImageIssues,
  required final Map<ArtifactRoleDto, FileCheckDto> extraIssues,
  required final bool checking,
}) {}

typedef PackageCheckCall = AsyncAppResult<FileCheckDto> Function(
  String path, {
  required FlashViaDto via,
});

typedef RoleCheckCall = AsyncAppResult<FileCheckDto> Function(
  String path, {
  required ArtifactRoleDto role,
});

class FileCheckController({
  required final PackageCheckCall checkPackageFile,
  required final RoleCheckCall checkRoleFile,
  required final void Function() onChanged,
}) {
  static const _packageKey = 'package';
  static const _unreadableCheck = FileCheckDto.unreadable;

  final Map<String, _FileCheck> _checks = {};
  bool _disposed = false;

  static String _customKey(ArtifactRoleDto role) => 'custom:${role.name}';
  static String _extraKey(String methodId, ArtifactRoleDto role) =>
      '$methodId:${role.name}';

  void checkPackage(String path, FlashViaDto via) {
    final previous = _checks[_packageKey];
    if (previous != null && previous.path == path && previous.via == via) {
      return;
    }

    final pending = _FileCheck(path: path, via: via);
    _checks[_packageKey] = pending;

    unawaited(() async {
      final result = await checkPackageFile(path, via: via);
      if (_disposed || !identical(_checks[_packageKey], pending)) return;

      final checked = result.fold((value) => value, (error) {
        logAppError(error);
        return _unreadableCheck;
      });

      if (_disposed || !identical(_checks[_packageKey], pending)) {
        return;
      }
      _checks[_packageKey] = _FileCheck(path: path, via: via, result: checked);
      onChanged();
    }());
  }

  void checkCustomImage(ArtifactRoleDto role, String path) {
    _launchRole(_customKey(role), path, role);
  }

  void checkExtra(String methodId, ArtifactRoleDto role, String path) {
    _launchRole(_extraKey(methodId, role), path, role);
  }

  void clearImage() {
    _checks.remove(_packageKey);
  }

  void clearCustomImage(ArtifactRoleDto role) {
    _checks.remove(_customKey(role));
  }

  void clearExtra(String methodId, ArtifactRoleDto role) {
    _checks.remove(_extraKey(methodId, role));
  }

  void clearAll() {
    _checks.clear();
  }

  void dispose() {
    _disposed = true;
    _checks.clear();
  }

  FileValidation validate({
    required FlashMethodDto? method,
    required ImageSourceMode sourceMode,
    required String? localImagePath,
    required Map<ArtifactRoleDto, String> customImageFiles,
    required Map<ArtifactRoleDto, String> extraFiles,
  }) {
    if (method == null) {
      return const FileValidation(
        localImageIssue: null,
        customImageIssues: {},
        extraIssues: {},
        checking: false,
      );
    }

    var checking = false;
    FileCheckDto? localImageIssue;

    if (method.needsImage &&
        sourceMode == ImageSourceMode.localPackage &&
        localImagePath != null &&
        localImagePath.isNotEmpty) {
      final check = _checks[_packageKey];
      if (check == null ||
          check.path != localImagePath ||
          check.via != method.via ||
          check.result == null) {
        checking = true;
      } else if (!check.result!.isValid) {
        localImageIssue = check.result;
      }
    }

    final customImageIssues = <ArtifactRoleDto, FileCheckDto>{};
    if (method.supportsCustomFiles &&
        sourceMode == ImageSourceMode.customFiles) {
      for (final file in method.imageFiles) {
        final path = customImageFiles[file.role];
        if (path == null || path.isEmpty) continue;

        final check = _checks[_customKey(file.role)];
        if (check == null || check.path != path || check.result == null) {
          checking = true;
        } else if (!check.result!.isValid) {
          customImageIssues[file.role] = check.result!;
        }
      }
    }

    final extraIssues = <ArtifactRoleDto, FileCheckDto>{};
    for (final extra in method.extras) {
      final path = extraFiles[extra.role];
      if (path == null || path.isEmpty) continue;

      final check = _checks[_extraKey(method.id, extra.role)];
      if (check == null || check.path != path || check.result == null) {
        checking = true;
      } else if (!check.result!.isValid) {
        extraIssues[extra.role] = check.result!;
      }
    }

    return FileValidation(
      localImageIssue: localImageIssue,
      customImageIssues: customImageIssues,
      extraIssues: extraIssues,
      checking: checking,
    );
  }

  void _launchRole(String key, String path, ArtifactRoleDto role) {
    final pending = _FileCheck(path: path);
    _checks[key] = pending;

    unawaited(() async {
      final result = await checkRoleFile(path, role: role);
      if (_disposed || !identical(_checks[key], pending)) return;

      final checked = result.fold((value) => value, (error) {
        logAppError(error);
        return _unreadableCheck;
      });

      if (_disposed || !identical(_checks[key], pending)) return;
      _checks[key] = _FileCheck(path: path, result: checked);
      onChanged();
    }());
  }
}
