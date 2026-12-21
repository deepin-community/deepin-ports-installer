import 'dart:async';

import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/core/state/installer_providers.dart';
import 'package:deepin_ports_installer/features/device_identify/device_identify_content.dart';
import 'package:deepin_ports_installer/features/device_identify/widgets/image_source_picker.dart';
import 'package:deepin_ports_installer/features/target_select/target_select_content.dart';
import 'package:deepin_ports_installer/l10n/app_localizations.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/rust/api/targets.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

class FakeEventRequest extends EventRequest {
  FakeEventRequest() : super.borrowed(0);

  bool cancelled = false;

  @override
  bool cancel() {
    cancelled = true;
    return true;
  }

  @override
  bool get isCancelled => cancelled;

  @override
  bool get isPending => !cancelled;
}

class FakeWindow extends Window {
  FakeWindow() : super.borrowed(0);

  final calls = <String>[];
  final Map<ListenerId, FutureOr<void> Function(WindowEvent)> _listeners = {};
  int _nextListenerId = 1;

  @override
  void minimize() => calls.add('minimize');

  @override
  bool close() {
    calls.add('close');
    return true;
  }

  @override
  void startDragging() => calls.add('startDragging');

  @override
  ListenerId addListener(FutureOr<void> Function(WindowEvent) callback) {
    final id = _nextListenerId++;
    _listeners[id] = callback;
    return id;
  }

  @override
  bool removeListener(ListenerId listenerId) {
    return _listeners.remove(listenerId) != null;
  }

  Future<void> dispatchEvent(WindowEvent event) async {
    for (final listener in List<FutureOr<void> Function(WindowEvent)>.from(
      _listeners.values,
    )) {
      await listener(event);
    }
  }
}

ProviderScope testProviderScope({
  List<Override> overrides = const [],
  List<ProviderObserver> observers = const [AppProviderObserver()],
  required Widget child,
}) {
  return ProviderScope(
    overrides: overrides,
    observers: observers,
    retry: noProviderRetry,
    child: child,
  );
}

void setDesktopWindowSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 480);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Future<void> pumpDeviceIdentifyContent(
  WidgetTester tester, {
  ValueChanged<SelectedDevice>? onConfirm,
  FilePickerFn? filePicker,
  ProviderContainer? container,
  Locale? locale,
}) {
  assert(
    container == null || filePicker == null,
    'Pass overrides to ProviderContainer when providing a custom container.',
  );

  final app = MaterialApp(
    theme: buildAppTheme(),
    locale: locale,
    localizationsDelegates: appLocalizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: SizedBox(
        width: 672,
        height: 384,
        child: DeviceIdentifyContent(onConfirm: onConfirm ?? (_) {}),
      ),
    ),
  );

  return tester.pumpWidget(
    container != null
        ? UncontrolledProviderScope(container: container, child: app)
        : testProviderScope(
            overrides: [
              if (filePicker != null)
                filePickerProvider.overrideWithValue(filePicker),
            ],
            child: app,
          ),
  );
}

Future<void> openImageSourceMenu(WidgetTester tester) async {
  await tester.tap(find.byType(ImageSourcePicker));
  await tester.pumpAndSettle();
}

Future<void> pickLocalImageFromMenu(
  WidgetTester tester, {
  String label = 'Select local image...',
}) async {
  await openImageSourceMenu(tester);
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

Future<void> pumpTargetSelectContent(
  WidgetTester tester, {
  ValueChanged<TargetDeviceDto>? onConfirm,
  ProviderContainer? container,
  Locale? locale,
}) {
  final app = MaterialApp(
    theme: buildAppTheme(),
    locale: locale,
    localizationsDelegates: appLocalizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: SizedBox(
        width: 480,
        height: 320,
        child: TargetSelectContent(onConfirm: onConfirm ?? (_) {}),
      ),
    ),
  );

  return tester.pumpWidget(
    container != null
        ? UncontrolledProviderScope(container: container, child: app)
        : testProviderScope(child: app),
  );
}

Future<void> selectDefaultDeviceAndTarget(
  WidgetTester tester, {
  bool isZh = false,
}) async {
  await tester.tap(find.text(isZh ? '选择设备' : 'Select device'));
  await tester.pumpAndSettle();
  await tester.tap(
    find.descendant(
      of: find.byType(CustomScrollView),
      matching: find.text(isZh ? '昉·星光 2' : 'VisionFive 2'),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(FilledButton, isZh ? '确认' : 'Confirm'));
  await tester.pumpAndSettle();

  await tester.tap(find.text(isZh ? '选择目标' : 'Select target'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Mock USB Drive'));
  await tester.pumpAndSettle();
}
