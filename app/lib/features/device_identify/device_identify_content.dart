import 'dart:async';

import 'package:deepin_ports_installer/core/models/device.dart';
import 'package:deepin_ports_installer/core/state/installer_providers.dart';
import 'package:deepin_ports_installer/features/device_identify/file_check_controller.dart';
import 'package:deepin_ports_installer/features/device_identify/widgets/device_browser_pane.dart';
import 'package:deepin_ports_installer/features/device_identify/widgets/device_options_pane.dart';
import 'package:deepin_ports_installer/l10n/flash_l10n.dart';
import 'package:deepin_ports_installer/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Split-pane device identification view, decoupled from the dialog shell so it
/// can be embedded either inside [AppDialog] or as a standalone surface.
class DeviceIdentifyContent extends ConsumerStatefulWidget {
  const DeviceIdentifyContent({super.key, required this.onConfirm});

  final ValueChanged<SelectedDevice> onConfirm;

  @override
  ConsumerState<DeviceIdentifyContent> createState() =>
      _DeviceIdentifyContentState();
}

class _DeviceIdentifyContentState extends ConsumerState<DeviceIdentifyContent> {
  DeviceGroupDto? _selectedGroup;
  String? _selectedModel;
  String? _selectedFlashVia;
  bool _useLocalImage = false;
  ImageDto? _selectedOnlineImage;
  String? _localImagePath;
  int _sectorSize = defaultSectorSize;
  bool _verifyFiles = true;
  final Map<String, Map<String, String>> _extraFilesByVia = {};
  bool _isPickingFile = false;
  late final FileCheckController _fileChecks;

  @override
  void initState() {
    super.initState();
    _fileChecks = FileCheckController(
      checkFile: (path, {role}) =>
          ref.read(installerCoreProvider).checkFile(path, role: role),
      onChanged: () {
        if (mounted) setState(() {});
      },
    );

    final initial = ref.read(selectionProvider).selectedDevice;
    if (initial == null) return;

    _selectedGroup = initial.group;
    _selectedModel = initial.model;
    final defaultVia = initial.group.flashMethods.isNotEmpty
        ? initial.group.flashMethods.first.id
        : null;
    final via = initial.flashVia ?? defaultVia;
    _selectedFlashVia = via;
    _selectedOnlineImage = initial.onlineImage;
    _sectorSize = initial.sectorSize;
    _verifyFiles = initial.verifyFiles;
    if (initial.localImagePath != null && initial.localImagePath!.isNotEmpty) {
      _useLocalImage = true;
      _localImagePath = initial.localImagePath;
    }
    if (via != null && initial.extraFiles.isNotEmpty) {
      _extraFilesByVia[via] = Map<String, String>.from(initial.extraFiles);
    }
    _startRestoredChecks();
  }

  @override
  void dispose() {
    _fileChecks.dispose();
    super.dispose();
  }

  FlashMethodDto? get _activeMethod =>
      _selectedGroup?.resolveFlashMethod(_selectedFlashVia);

  Map<String, String> get _currentExtraFiles {
    final method = _activeMethod;
    if (method == null) return const {};
    return _extraFilesByVia[method.id] ?? const {};
  }

  bool get _hasMissingLocalImage {
    final method = _activeMethod;
    if (method == null || !method.needsImage || !_useLocalImage) return false;
    return _localImagePath == null || _localImagePath!.isEmpty;
  }

  bool get _hasMissingExtraFiles {
    final method = _activeMethod;
    if (method == null) return false;
    final extras = _currentExtraFiles;
    return method.extras.any((extra) => (extras[extra.slug] ?? '').isEmpty);
  }

  void _startRestoredChecks() {
    final path = _localImagePath;
    if (path != null && path.isNotEmpty) {
      _fileChecks.checkImage(path);
    }

    final method = _activeMethod;
    if (method == null) return;
    final files = _currentExtraFiles;
    for (final extra in method.extras) {
      final extraPath = files[extra.slug];
      if (extraPath == null || extraPath.isEmpty) continue;
      _fileChecks.checkExtra(method.id, extra.slug, extraPath, extra.role);
    }
  }

  ImageDto? _resolveOnlineImage(AsyncValue<List<ImageDto>>? asyncImages) {
    if (asyncImages == null || asyncImages.isLoading) return null;
    final list = asyncImages.asData?.value;
    if (list == null || list.isEmpty) return null;
    final selected = _selectedOnlineImage;
    if (selected != null && list.contains(selected)) {
      return selected;
    }
    return list.first;
  }

  bool _hasMissingOnlineImage(AsyncValue<List<ImageDto>>? asyncImages) {
    final method = _activeMethod;
    if (method == null || !method.needsImage || _useLocalImage) return false;
    return _resolveOnlineImage(asyncImages) == null;
  }

  bool _canConfirmWith(
    AsyncValue<List<ImageDto>>? asyncImages,
    FileValidation validation,
  ) {
    if (_selectedGroup == null || _selectedModel == null) return false;
    return !_isPickingFile &&
        !_hasMissingLocalImage &&
        !_hasMissingOnlineImage(asyncImages) &&
        !_hasMissingExtraFiles &&
        !validation.checking &&
        validation.localImageIssue == null &&
        validation.extraIssues.isEmpty;
  }

  void _selectDevice(DeviceGroupDto group, String model) {
    final sameGroup =
        _selectedGroup != null &&
        _selectedGroup!.arch == group.arch &&
        _selectedGroup!.soc == group.soc;
    if (sameGroup && _selectedModel == model) {
      return;
    }

    setState(() {
      _selectedGroup = group;
      _selectedModel = model;
      if (sameGroup) return;

      _selectedFlashVia = group.flashMethods.isNotEmpty
          ? group.flashMethods.first.id
          : null;
      _useLocalImage = false;
      _selectedOnlineImage = null;
      _localImagePath = null;
      _sectorSize = defaultSectorSize;
      _verifyFiles = true;
      _extraFilesByVia.clear();
      _fileChecks.clearAll();
    });
  }

  void _selectFlashMethod(String methodId) {
    if (_selectedFlashVia == methodId) return;
    setState(() {
      _selectedFlashVia = methodId;
    });
  }

  Future<void> _runFilePick({
    required String dialogTitle,
    required List<String> allowedExtensions,
    required void Function(String path) onPicked,
  }) async {
    if (_isPickingFile) return;
    final group = _selectedGroup;
    if (group == null) return;
    final expectedArch = group.arch;
    final expectedSoc = group.soc;

    setState(() => _isPickingFile = true);
    final result = await ref.read(filePickerProvider)(
      dialogTitle: dialogTitle,
      allowedExtensions: allowedExtensions,
    );
    if (!mounted) return;
    setState(() => _isPickingFile = false);

    if (_selectedGroup?.arch != expectedArch ||
        _selectedGroup?.soc != expectedSoc) {
      return;
    }

    result.fold((outcome) {
      switch (outcome) {
        case FilePicked(:final path):
          setState(() => onPicked(path));
        case FilePickCancelled():
          break;
      }
    }, (error) => _showErrorSnackBar(error.message));
  }

  void _showErrorSnackBar(String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _onLocalImagePicked(String path) {
    _localImagePath = path;
    _useLocalImage = true;
    _fileChecks.checkImage(path);
  }

  Future<void> _pickExtraFile(
    FlashMethodDto method,
    ExtraRequirementDto extra,
  ) {
    final l10n = context.l10n;
    final dialogTitle = l10n.selectExtraFileDialogTitle(
      extra.role.label(l10n),
      extra.hint,
    );
    return _runFilePick(
      dialogTitle: dialogTitle,
      allowedExtensions: extra.allowedExtensions,
      onPicked: (path) {
        _extraFilesByVia.putIfAbsent(method.id, () => {})[extra.slug] = path;
        _fileChecks.checkExtra(method.id, extra.slug, path, extra.role);
      },
    );
  }

  void _clearExtraFile(FlashMethodDto method, ExtraRequirementDto extra) {
    setState(() {
      _extraFilesByVia[method.id]?.remove(extra.slug);
      _fileChecks.clearExtra(method.id, extra.slug);
    });
  }

  void _clearLocalImage() {
    setState(() {
      _localImagePath = null;
      _fileChecks.clearImage();
    });
  }

  Future<void> _pickLocalImage() {
    return _runFilePick(
      dialogTitle: context.l10n.selectLocalImageDialogTitle,
      allowedExtensions: ref.read(imageFileExtensionsProvider),
      onPicked: _onLocalImagePicked,
    );
  }

  Future<void> _retryImagesFor(DeviceGroupDto group) async {
    final manifest = ref.read(manifestProvider).asData?.value;
    if (manifest is ManifestSkipped) {
      await ref.read(manifestProvider.notifier).refresh();
      if (!mounted) return;
    }
    ref.invalidate(deviceImagesProvider(arch: group.arch, soc: group.soc));
  }

  void _handleConfirm(
    AsyncValue<List<ImageDto>>? asyncImages,
    FileValidation validation,
  ) {
    final group = _selectedGroup;
    final model = _selectedModel;
    if (group == null ||
        model == null ||
        !_canConfirmWith(asyncImages, validation)) {
      return;
    }

    final method = _activeMethod;
    final map = _currentExtraFiles;
    final extras = <String, String>{
      if (method != null)
        for (final extra in method.extras)
          if (map[extra.slug] case final path? when path.isNotEmpty)
            extra.slug: path,
    };

    final needsImage = method != null && method.needsImage;
    final isOnlineImage = needsImage && !_useLocalImage;
    final supportsSectorSize = method != null && method.supportsSectorSize;

    widget.onConfirm(
      SelectedDevice(
        group: group,
        model: model,
        flashVia: method?.id,
        onlineImage: isOnlineImage ? _resolveOnlineImage(asyncImages) : null,
        localImagePath: needsImage && _useLocalImage ? _localImagePath : null,
        extraFiles: Map<String, String>.unmodifiable(extras),
        sectorSize: supportsSectorSize ? _sectorSize : defaultSectorSize,
        verifyFiles: isOnlineImage ? _verifyFiles : true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final group = _selectedGroup;
    final hasDevice = group != null && _selectedModel != null;
    final activeMethod = _activeMethod;

    return Row(
      children: [
        Expanded(
          child: DeviceBrowserPane(
            selectedGroup: _selectedGroup,
            selectedModel: _selectedModel,
            onSelectDevice: _selectDevice,
          ),
        ),
        VerticalDivider(width: 1, thickness: 1, color: palette.border),
        Expanded(
          child: Consumer(
            builder: (context, ref, _) {
              final shouldLoadImages =
                  hasDevice && activeMethod != null && activeMethod.needsImage;
              final asyncImages = shouldLoadImages
                  ? ref.watch(
                      deviceImagesProvider(arch: group.arch, soc: group.soc),
                    )
                  : null;
              final validation = _fileChecks.validate(
                method: activeMethod,
                useLocalImage: _useLocalImage,
                localImagePath: _localImagePath,
                extraFiles: _currentExtraFiles,
              );
              return DeviceOptionsPane(
                hasDevice: hasDevice,
                methods:
                    _selectedGroup?.flashMethods ?? const <FlashMethodDto>[],
                activeMethod: activeMethod,
                useLocalImage: _useLocalImage,
                asyncImages: asyncImages,
                selectedOnlineImage: _resolveOnlineImage(asyncImages),
                localImagePath: _localImagePath,
                localImageIssue: validation.localImageIssue,
                sectorSize: _sectorSize,
                verifyFiles: _verifyFiles,
                extraFiles: _currentExtraFiles,
                extraIssues: validation.extraIssues,
                isPickingFile: _isPickingFile,
                canConfirm: _canConfirmWith(asyncImages, validation),
                onSelectOnlineImage: (image) {
                  setState(() {
                    _selectedOnlineImage = image;
                    _useLocalImage = false;
                  });
                },
                onRetryImages: () {
                  if (group != null) {
                    unawaited(_retryImagesFor(group));
                  }
                },
                onSelectMethod: _selectFlashMethod,
                onSelectSectorSize: (sectorSize) {
                  setState(() => _sectorSize = sectorSize);
                },
                onToggleVerifyFiles: (enabled) {
                  setState(() => _verifyFiles = enabled);
                },
                onPickLocalImage: _pickLocalImage,
                onClearLocalImage: _clearLocalImage,
                onPickExtraFile: (role) {
                  if (activeMethod != null) {
                    _pickExtraFile(activeMethod, role);
                  }
                },
                onClearExtraFile: (role) {
                  if (activeMethod != null) {
                    _clearExtraFile(activeMethod, role);
                  }
                },
                onConfirm: () => _handleConfirm(asyncImages, validation),
              );
            },
          ),
        ),
      ],
    );
  }
}
