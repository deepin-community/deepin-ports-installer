import 'package:deepin_ports_installer/core/error/app_error.dart';
import 'package:deepin_ports_installer/core/logging/app_logging.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Disables Riverpod's automatic exponential backoff retry across the app.
Duration? noProviderRetry(int retryCount, Object error) => null;

/// Global Riverpod observer that forwards provider initialization/async errors
/// to [logAppError].
final class AppProviderObserver extends ProviderObserver {
  const AppProviderObserver();

  @override
  void providerDidFail(
    ProviderObserverContext context,
    Object error,
    StackTrace stackTrace,
  ) {
    logAppError(AppError.fromObject(error, stackTrace));
  }
}
