import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:result_dart/result_dart.dart';

import '../error/app_error.dart';
import '../logging/app_logging.dart';

/// Outcome of invoking a native file picker dialog.
@immutable
sealed class FilePickOutcome {
  const FilePickOutcome();
}

/// User selected a file at [path].
final class FilePicked extends FilePickOutcome {
  const FilePicked(this.path);

  final String path;
}

/// User dismissed the file picker without choosing a file.
final class FilePickCancelled extends FilePickOutcome {
  const FilePickCancelled();
}

/// Injectable native file picker callback; overridden in widget tests.
typedef FilePickerFn = AsyncAppResult<FilePickOutcome> Function({
  String? dialogTitle,
});

AsyncAppResult<FilePickOutcome> defaultPickFile({String? dialogTitle}) {
  return guardAsync(
    () async {
      final picked = await FilePicker.pickFile(dialogTitle: dialogTitle);
      final path = picked?.path;
      if (path == null || path.isEmpty) {
        return const FilePickCancelled();
      }
      return FilePicked(path);
    },
    onError: (error, stackTrace) => FilePickError(
      'Failed to pick file: $error',
      cause: error,
      stackTrace: stackTrace,
    ),
  ).onFailure(logAppError);
}

final filePickerProvider = Provider<FilePickerFn>((ref) => defaultPickFile);
