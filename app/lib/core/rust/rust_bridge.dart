import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

import '../../src/rust/frb_generated.dart';

Future<void>? _initFuture;

/// Initializes the generated `flutter_rust_bridge` runtime once per process.
///
/// On Linux, checks the bundled `lib/` directory next to the executable as well
/// as workspace `target/` directories so both `flutter build linux` bundles and
/// local `flutter test` / `flutter run` invocations find `libbridge.so`.
Future<void> ensureRustBridgeInitialized({ExternalLibrary? externalLibrary}) {
  if (RustLib.instance.initialized) {
    return Future.value();
  }

  final pending = _initFuture;
  if (pending != null) {
    return pending;
  }

  final future = _doInit(externalLibrary: externalLibrary).catchError((Object err, StackTrace st) {
    _initFuture = null;
    Error.throwWithStackTrace(err, st);
  });
  _initFuture = future;
  return future;
}

Future<void> _doInit({ExternalLibrary? externalLibrary}) async {
  if (externalLibrary != null) {
    await RustLib.init(externalLibrary: externalLibrary);
    return;
  }

  if (!kIsWeb && Platform.isLinux) {
    final resolved = _findLinuxBridgeLibrary();
    if (resolved != null) {
      await RustLib.init(externalLibrary: ExternalLibrary.open(resolved.path));
      return;
    }
  }

  await RustLib.init();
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

  for (final path in candidates) {
    final file = File(path);
    if (file.existsSync()) {
      return file;
    }
  }
  return null;
}
