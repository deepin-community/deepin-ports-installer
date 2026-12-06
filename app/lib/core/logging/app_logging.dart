import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';

import '../error/app_error.dart';

final _errorLog = Logger('app.error');
StreamSubscription<LogRecord>? _rootSubscription;

/// Logs a typed [AppError] at [Level.SEVERE] through `package:logging`.
void logAppError(AppError error) {
  _errorLog.severe(
    '[${error.runtimeType}] ${error.message}',
    error.cause,
    error.stackTrace,
  );
}

/// Formats [record] as a single log line plus optional error and stack trace.
String formatLogRecord(LogRecord record) {
  final timestamp = record.time.toIso8601String();
  final level = record.level.name.padRight(7);
  final loggerName = record.loggerName.isEmpty ? 'root' : record.loggerName;
  final buffer = StringBuffer(
    '$timestamp [$level] $loggerName: ${record.message}',
  );
  if (record.error != null) {
    buffer.write('\n  error: ${record.error}');
  }
  if (record.stackTrace != null) {
    buffer.write('\n${record.stackTrace}');
  }
  return buffer.toString();
}

/// Configures root `package:logging` filtering and output handling.
///
/// Calling this again replaces the previous listener installed by this module.
void setupAppLogging({
  Level level = Level.WARNING,
  void Function(String line)? output,
}) {
  unawaited(_rootSubscription?.cancel());
  _rootSubscription = null;

  final emit = output ?? debugPrint;

  Logger.root.level = level;
  _rootSubscription = Logger.root.onRecord.listen((record) {
    emit(formatLogRecord(record));
  });
}

/// Cancels the root log listener installed by [setupAppLogging].
void disposeAppLogging() {
  unawaited(_rootSubscription?.cancel());
  _rootSubscription = null;
}
