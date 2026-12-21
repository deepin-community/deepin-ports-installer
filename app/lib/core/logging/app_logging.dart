import 'dart:async';

import 'package:deepin_ports_installer/core/error/app_error.dart';
import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';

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
StreamSubscription<LogRecord> setupAppLogging() {
  unawaited(_rootSubscription?.cancel());
  _rootSubscription = null;

  Logger.root.level = Level.WARNING;
  final subscription = Logger.root.onRecord.listen((record) {
    debugPrint(formatLogRecord(record));
  });
  _rootSubscription = subscription;
  return subscription;
}
