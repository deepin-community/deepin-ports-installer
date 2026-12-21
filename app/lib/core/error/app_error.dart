import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:result_dart/result_dart.dart';

/// Synchronous [ResultDart] using [AppError] as the typed failure value.
typedef AppResult<T extends Object> = ResultDart<T, AppError>;

/// Asynchronous [AsyncResultDart] using [AppError] as the typed failure value.
typedef AsyncAppResult<T extends Object> = AsyncResultDart<T, AppError>;

/// Typed domain failure hierarchy for the installer application.
///
/// Implements [Exception] so failures remain interoperable with
/// `result_dart`'s [Result]/[AsyncResult] typedefs as well as [AppResult].
@immutable
sealed class AppError implements Exception {
  const AppError(this.message, {this.cause, this.stackTrace});

  final String message;
  final Object? cause;
  final StackTrace? stackTrace;

  /// Wraps an arbitrary thrown [error] into an [AppError] without double-wrapping
  /// existing [AppError] instances.
  factory AppError.fromObject(Object error, [StackTrace? stackTrace]) {
    if (error is AppError) return error;
    return UnexpectedError('$error', cause: error, stackTrace: stackTrace);
  }

  @override
  String toString() => message;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppError &&
          runtimeType == other.runtimeType &&
          message == other.message &&
          cause == other.cause;

  @override
  int get hashCode => Object.hash(runtimeType, message, cause);
}

/// Rust FFI runtime initialization failed.
final class BridgeInitError extends AppError {
  const BridgeInitError(super.message, {super.cause, super.stackTrace});
}

/// Failed to load device catalog or online image metadata.
final class CatalogError extends AppError {
  const CatalogError(super.message, {super.cause, super.stackTrace});
}

/// Failed to enumerate removable storage or USB flashing targets.
final class TargetScanError extends AppError {
  const TargetScanError(super.message, {super.cause, super.stackTrace});
}

/// Native file picker invocation failed.
final class FilePickError extends AppError {
  const FilePickError(super.message, {super.cause, super.stackTrace});
}

/// Lightweight file validation could not be invoked through the bridge.
final class FileValidationError extends AppError {
  const FileValidationError(super.message, {super.cause, super.stackTrace});
}

/// Image flashing failed or could not start due to invalid preconditions.
final class FlashError extends AppError {
  const FlashError(super.message, {super.cause, super.stackTrace});
}

/// Cache inspection, directory configuration, or cleanup failed.
final class CacheError extends AppError {
  const CacheError(super.message, {super.cause, super.stackTrace});
}

/// Unexpected error captured at a boundary.
final class UnexpectedError extends AppError {
  const UnexpectedError(super.message, {super.cause, super.stackTrace});
}

Failure<T, AppError> _toFailure<T extends Object>(
  Object error,
  StackTrace stackTrace,
  AppError Function(Object error, StackTrace stackTrace)? onError,
) {
  if (error is AppError) return Failure(error);
  if (onError != null) return Failure(onError(error, stackTrace));
  return Failure(AppError.fromObject(error, stackTrace));
}

/// Runs synchronous [action] and captures any thrown object into an [AppResult].
AppResult<T> guardSync<T extends Object>(
  T Function() action, {
  AppError Function(Object error, StackTrace stackTrace)? onError,
}) {
  try {
    return Success(action());
  } catch (error, stackTrace) {
    return _toFailure(error, stackTrace, onError);
  }
}

/// Runs asynchronous [action] and captures any thrown object into an [AppResult].
AsyncAppResult<T> guardAsync<T extends Object>(
  Future<T> Function() action, {
  AppError Function(Object error, StackTrace stackTrace)? onError,
}) async {
  try {
    return Success(await action());
  } catch (error, stackTrace) {
    return _toFailure(error, stackTrace, onError);
  }
}

/// Runs an [AsyncAppResult]-returning [action] and converts unexpected throws
/// into [Failure] without double-wrapping the returned [AppResult].
AsyncAppResult<T> guardAsyncResult<T extends Object>(
  AsyncAppResult<T> Function() action, {
  AppError Function(Object error, StackTrace stackTrace)? onError,
}) async {
  try {
    return await action();
  } catch (error, stackTrace) {
    return _toFailure(error, stackTrace, onError);
  }
}

/// Wraps a `Stream<AppResult<T>>` so any unhandled stream error is emitted as a
/// typed [Failure] event instead of crashing stream consumers.
Stream<AppResult<T>> guardResultStream<T extends Object>(
  Stream<AppResult<T>> stream, {
  AppError Function(Object error, StackTrace stackTrace)? onError,
}) {
  return stream.transform(
    StreamTransformer<AppResult<T>, AppResult<T>>.fromHandlers(
      handleData: (data, sink) => sink.add(data),
      handleError: (error, stackTrace, sink) =>
          sink.add(_toFailure(error, stackTrace, onError)),
    ),
  );
}

/// Converts a raw `Stream<T>` into a `Stream<AppResult<T>>`.
extension ResultStreamExtension<T extends Object> on Stream<T> {
  Stream<AppResult<T>> toResultStream({
    AppError Function(Object error, StackTrace stackTrace)? onError,
  }) => transform(
    StreamTransformer<T, AppResult<T>>.fromHandlers(
      handleData: (data, sink) => sink.add(Success(data)),
      handleError: (error, stackTrace, sink) =>
          sink.add(_toFailure(error, stackTrace, onError)),
    ),
  );
}
