import 'dart:io';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:result_dart/result_dart.dart';

import '../core/error/app_error.dart';
import 'frb_generated.dart';

AsyncAppResult<Unit>? _initFuture;

/// Initializes `flutter_rust_bridge` once per process, loading the bundled or
/// workspace `bridge` library on desktop.
AsyncAppResult<Unit> ensureRustBridgeInitialized() {
  if (RustLib.instance.initialized) {
    return Future.value(const Success(unit));
  }

  final pending = _initFuture;
  if (pending != null) {
    return pending;
  }

  final future = _doInit().then((result) {
    if (result.isError()) {
      _initFuture = null;
    }
    return result;
  });
  _initFuture = future;
  return future;
}

AsyncAppResult<Unit> _doInit() {
  return guardAsync<Unit>(
    () async {
      if (!kIsWeb && (Platform.isLinux || Platform.isWindows)) {
        final resolved = _findDesktopBridgeLibrary();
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

File? _findDesktopBridgeLibrary() {
  final sep = Platform.pathSeparator;
  final exeDir = File(Platform.resolvedExecutable).parent.path;
  final cwd = Directory.current.path;
  final libName = Platform.isWindows ? 'bridge.dll' : 'libbridge.so';

  final candidates = <String>[
    if (Platform.isWindows) '$exeDir$sep$libName',
    if (Platform.isLinux) '$exeDir${sep}lib$sep$libName',
    '$cwd$sep..${sep}target${sep}debug$sep$libName',
    '$cwd$sep..${sep}target${sep}release$sep$libName',
    '$cwd${sep}target${sep}debug$sep$libName',
    '$cwd${sep}target${sep}release$sep$libName',
  ];

  return candidates.map(File.new).firstWhereOrNull((file) => file.existsSync());
}
