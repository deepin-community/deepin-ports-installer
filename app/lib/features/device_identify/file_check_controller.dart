import 'dart:async';

import 'package:deepin_ports_installer/core/error/app_error.dart';
import 'package:deepin_ports_installer/core/logging/app_logging.dart';
import 'package:deepin_ports_installer/core/models/device.dart';

class _FileCheck {
  const _FileCheck({required this.path, this.result});

  final String path;
  final FileCheckDto? result;
}

class FileValidation {
  const FileValidation({
    required this.localImageIssue,
    required this.extraIssues,
    required this.checking,
  });

  final FileCheckDto? localImageIssue;
  final Map<String, FileCheckDto> extraIssues;
  final bool checking;
}

typedef FileCheckCall = AsyncAppResult<FileCheckDto> Function(
  String path, {
  ExtraRoleDto? role,
});

class FileCheckController {
  FileCheckController({required this.checkFile, required this.onChanged});

  static const _imageKey = 'image';

  final FileCheckCall checkFile;
  final void Function() onChanged;
  final Map<String, _FileCheck> _checks = {};
  bool _disposed = false;

  static String _extraKey(String methodId, String slug) => '$methodId:$slug';

  void checkImage(String path) {
    _launch(_imageKey, path, () => checkFile(path));
  }

  void checkExtra(
    String methodId,
    String slug,
    String path,
    ExtraRoleDto role,
  ) {
    _launch(_extraKey(methodId, slug), path, () => checkFile(path, role: role));
  }

  void clearImage() => _checks.remove(_imageKey);

  void clearExtra(String methodId, String slug) {
    _checks.remove(_extraKey(methodId, slug));
  }

  void clearAll() => _checks.clear();

  void dispose() {
    _disposed = true;
    _checks.clear();
  }

  FileValidation validate({
    required FlashMethodDto? method,
    required bool useLocalImage,
    required String? localImagePath,
    required Map<String, String> extraFiles,
  }) {
    if (method == null) {
      return const FileValidation(
        localImageIssue: null,
        extraIssues: {},
        checking: false,
      );
    }

    var checking = false;
    FileCheckDto? localImageIssue;

    if (method.needsImage &&
        useLocalImage &&
        localImagePath != null &&
        localImagePath.isNotEmpty) {
      final check = _checks[_imageKey];
      if (check == null ||
          check.path != localImagePath ||
          check.result == null) {
        checking = true;
      } else if (check.result != FileCheckDto.valid) {
        localImageIssue = check.result;
      }
    }

    final extraIssues = <String, FileCheckDto>{};
    for (final extra in method.extras) {
      final path = extraFiles[extra.slug];
      if (path == null || path.isEmpty) continue;

      final check = _checks[_extraKey(method.id, extra.slug)];
      if (check == null || check.path != path || check.result == null) {
        checking = true;
      } else if (check.result != FileCheckDto.valid) {
        extraIssues[extra.slug] = check.result!;
      }
    }

    return FileValidation(
      localImageIssue: localImageIssue,
      extraIssues: extraIssues,
      checking: checking,
    );
  }

  void _launch(
    String key,
    String path,
    AsyncAppResult<FileCheckDto> Function() run,
  ) {
    final pending = _FileCheck(path: path);
    _checks[key] = pending;

    unawaited(() async {
      final result = await run();
      if (_disposed || !identical(_checks[key], pending)) return;

      final checked = result.fold((value) => value, (error) {
        logAppError(error);
        return FileCheckDto.unreadable;
      });

      if (_disposed || !identical(_checks[key], pending)) return;
      _checks[key] = _FileCheck(path: path, result: checked);
      onChanged();
    }());
  }
}
