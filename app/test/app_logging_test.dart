import 'package:deepin_ports_installer/core/error/app_error.dart';
import 'package:deepin_ports_installer/core/logging/app_logging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';

void main() {
  group('formatLogRecord', () {
    test('formats record without error or stack trace', () {
      final record = LogRecord(Level.SEVERE, 'bridge failed', 'app.bridge');
      final formatted = formatLogRecord(record);

      expect(
        formatted,
        '${record.time.toIso8601String()} [SEVERE ] app.bridge: bridge failed',
      );
    });

    test('formats record with root fallback, error, and stack trace', () {
      final stack = StackTrace.fromString('#0 main (main.dart:1)');
      final record = LogRecord(
        Level.SEVERE,
        'failed',
        '',
        StateError('boom'),
        stack,
      );
      final formatted = formatLogRecord(record);

      expect(
        formatted,
        startsWith(
          '${record.time.toIso8601String()} [SEVERE ] root: failed',
        ),
      );
      expect(formatted, contains('\n  error: Bad state: boom'));
      expect(formatted, contains('\n#0 main (main.dart:1)'));
    });
  });

  group('logAppError', () {
    test('logs AppError at SEVERE on app.error with type, cause, and stack', () async {
      final previousLevel = Logger.root.level;
      addTearDown(() {
        disposeAppLogging();
        Logger.root.level = previousLevel;
      });

      final records = <LogRecord>[];
      final sub = Logger.root.onRecord.listen(records.add);
      addTearDown(sub.cancel);
      Logger.root.level = Level.WARNING;

      final cause = StateError('disk full');
      final stack = StackTrace.fromString('#0 writeImage');
      logAppError(FlashError('write failed', cause: cause, stackTrace: stack));

      await Future<void>.delayed(Duration.zero);

      expect(records, hasLength(1));
      final record = records.single;
      expect(record.level, Level.SEVERE);
      expect(record.loggerName, 'app.error');
      expect(record.message, '[FlashError] write failed');
      expect(record.error, same(cause));
      expect(record.stackTrace, same(stack));
    });
  });

  group('setupAppLogging', () {
    test('defaults to WARNING, suppressing INFO/FINE while keeping WARN/SEVERE', () async {
      final previousLevel = Logger.root.level;
      addTearDown(() {
        disposeAppLogging();
        Logger.root.level = previousLevel;
      });

      final lines = <String>[];
      setupAppLogging(output: lines.add);

      expect(Logger.root.level, Level.WARNING);

      Logger('app.core').fine('suppressed debug');
      Logger('app.core').info('suppressed info');
      Logger('bridge::flash').warning('silent fallback warning');
      Logger('app.core').severe('critical failure');

      await Future<void>.delayed(Duration.zero);

      expect(lines, hasLength(2));
      expect(
        lines.any((l) => l.contains('bridge::flash: silent fallback warning')),
        isTrue,
      );
      expect(
        lines.any((l) => l.contains('app.core: critical failure')),
        isTrue,
      );
    });

    test('respects custom log level', () async {
      final previousLevel = Logger.root.level;
      addTearDown(() {
        disposeAppLogging();
        Logger.root.level = previousLevel;
      });

      final lines = <String>[];
      setupAppLogging(level: Level.ALL, output: lines.add);

      Logger('nusb::linux').finer('low level usb trace');
      Logger('app.core').info('diagnostic info');

      await Future<void>.delayed(Duration.zero);

      expect(lines, hasLength(2));
      expect(
        lines.any((l) => l.contains('nusb::linux: low level usb trace')),
        isTrue,
      );
      expect(
        lines.any((l) => l.contains('app.core: diagnostic info')),
        isTrue,
      );
    });
  });
}
