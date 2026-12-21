import 'dart:io';

import 'package:deepin_ports_installer/core/error/app_error.dart';
import 'package:deepin_ports_installer/core/logging/app_logging.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:result_dart/result_dart.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'file_picker_provider.g.dart';

/// Outcome of invoking a native file or directory picker dialog.
@immutable
sealed class FilePickOutcome {
  const FilePickOutcome();
}

/// User selected a file or directory at [path].
final class FilePicked extends FilePickOutcome {
  const FilePicked(this.path);

  final String path;
}

/// User dismissed the picker without choosing a path.
final class FilePickCancelled extends FilePickOutcome {
  const FilePickCancelled();
}

/// Injectable native file picker callback; overridden in widget tests.
typedef FilePickerFn = AsyncAppResult<FilePickOutcome> Function({
  String? dialogTitle,
  required List<String> allowedExtensions,
});

/// Injectable native directory picker callback; overridden in widget tests.
typedef DirectoryPickerFn = AsyncAppResult<FilePickOutcome> Function({
  String? dialogTitle,
  String? initialDirectory,
});

AsyncAppResult<FilePickOutcome> _pickPath(
  Future<String?> Function() pick,
  String errorPrefix,
) {
  return guardAsync(
    () async {
      final path = await pick();
      return path == null || path.isEmpty
          ? const FilePickCancelled()
          : FilePicked(path);
    },
    onError: (error, stackTrace) => FilePickError(
      '$errorPrefix: $error',
      cause: error,
      stackTrace: stackTrace,
    ),
  ).onFailure(logAppError);
}

AsyncAppResult<FilePickOutcome> defaultPickFile({
  String? dialogTitle,
  required List<String> allowedExtensions,
}) {
  return _pickPath(() async {
    if (allowedExtensions.isEmpty) {
      throw const FilePickError('No allowed file extensions configured');
    }
    return (await FilePicker.pickFile(
      dialogTitle: dialogTitle,
      type: FileType.custom,
      allowedExtensions: allowedExtensions,
    ))?.path;
  }, 'Failed to pick file');
}

AsyncAppResult<FilePickOutcome> defaultPickDirectory({
  String? dialogTitle,
  String? initialDirectory,
}) {
  return _pickPath(() async {
    final initial =
        initialDirectory != null &&
            initialDirectory.isNotEmpty &&
            Directory(initialDirectory).existsSync()
        ? initialDirectory
        : null;
    final uri = await FilePicker.pickDirectory(
      dialogTitle: dialogTitle,
      initialDirectory: initial,
    );
    return uri == null
        ? null
        : (uri.isScheme('file') ? uri.toFilePath() : uri.toString());
  }, 'Failed to pick directory');
}

@Riverpod(keepAlive: true)
FilePickerFn filePicker(Ref ref) => defaultPickFile;

@Riverpod(keepAlive: true)
DirectoryPickerFn directoryPicker(Ref ref) => defaultPickDirectory;
