import 'dart:io';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:result_dart/result_dart.dart';

import '../core/error/app_error.dart';
import 'frb_generated.dart';

AsyncAppResult<Unit>? _initFuture;

/// Initializes the generated `flutter_rust_bridge` runtime once per process.
///
/// On Linux, checks the bundled `lib/` directory next to the executable as well
/// as workspace `target/` directories so both `flutter build linux` bundles and
/// local `flutter test` / `flutter run` invocations find `libbridge.so`.
AsyncAppResult<Unit> ensureRustBridgeInitialized({
  ExternalLibrary? externalLibrary,
}) {
  if (RustLib.instance.initialized) {
    return Future.value(const Success(unit));
  }

  final pending = _initFuture;
  if (pending != null) {
    return pending;
  }

  final future = _doInit(externalLibrary: externalLibrary).then((result) {
    if (result.isError()) {
      _initFuture = null;
    }
    return result;
  });
  _initFuture = future;
  return future;
}

AsyncAppResult<Unit> _doInit({ExternalLibrary? externalLibrary}) {
  return guardAsync<Unit>(
    () async {
      if (externalLibrary != null) {
        await RustLib.init(externalLibrary: externalLibrary);
        return unit;
      }

      if (!kIsWeb && Platform.isLinux) {
        final resolved = _findLinuxBridgeLibrary();
        if (resolved != null) {
          await RustLib.init(
            externalLibrary: ExternalLibrary.open(resolved.path),
          );
          return unit;
        }
      }

      await RustLib.init();
      return unit;
    },
    onError: (err, st) => BridgeInitError(
      'Failed to initialize Rust bridge: $err',
      cause: err,
      stackTrace: st,
    ),
  );
}

File? _findLinuxBridgeLibrary() {
  final sep = Platform.pathSeparator;
  final exeDir = File(Platform.resolvedExecutable).parent.path;
  final cwd = Directory.current.path;

  final candidates = <String>[
    '$exeDir${sep}lib${sep}libbridge.so',
    '$cwd$sep..${sep}target${sep}debug${sep}libbridge.so',
    '$cwd$sep..${sep}target${sep}release${sep}libbridge.so',
    '$cwd${sep}target${sep}debug${sep}libbridge.so',
    '$cwd${sep}target${sep}release${sep}libbridge.so',
  ];

  return candidates.map(File.new).firstWhereOrNull((file) => file.existsSync());
}
