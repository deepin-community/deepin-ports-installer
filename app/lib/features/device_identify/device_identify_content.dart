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
class const DeviceIdentifyContent({
  super.key,
  required final ValueChanged<SelectedDevice> onConfirm,
}) extends ConsumerStatefulWidget {
  @override
  ConsumerState<DeviceIdentifyContent> createState() =>
      _DeviceIdentifyContentState();
}

class _DeviceIdentifyContentState()
    extends ConsumerState<DeviceIdentifyContent> {
  DeviceGroupDto? _selectedGroup;
  String? _selectedModel;
  String? _selectedFlashVia;
  ImageSourceMode _sourceMode = ImageSourceMode.online;
  ImageDto? _selectedOnlineImage;
  String? _localImagePath;
  int _sectorSize = defaultSectorSize;
  bool _verifyFiles = true;
  final Map<ArtifactRoleDto, String> _customImageFiles = {};
  final Map<String, Map<ArtifactRoleDto, String>> _extraFilesByVia = {};
  bool _isPickingFile = false;
  late final FileCheckController _fileChecks;

  @override
  void initState() {
    super.initState();
    final core = ref.read(installerCoreProvider);
    _fileChecks = FileCheckController(
      checkPackageFile: core.checkPackageFile,
      checkRoleFile: core.checkRoleFile,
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
    if (initial.customImageFiles.isNotEmpty) {
      _sourceMode = ImageSourceMode.customFiles;
      _customImageFiles.addAll(initial.customImageFiles);
    } else if (initial.localImagePath != null &&
        initial.localImagePath!.isNotEmpty) {
      _sourceMode = ImageSourceMode.localPackage;
      _localImagePath = initial.localImagePath;
    }
    if (via != null && initial.extraFiles.isNotEmpty) {
      _extraFilesByVia[via] = Map<ArtifactRoleDto, String>.from(
        initial.extraFiles,
      );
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

  Map<ArtifactRoleDto, String> get _currentExtraFiles {
    final method = _activeMethod;
    if (method == null) return const {};
    return _extraFilesByVia[method.id] ?? const {};
  }

  bool get _hasMissingLocalImage {
    final method = _activeMethod;
    if (method == null ||
        !method.needsImage ||
        _sourceMode != ImageSourceMode.localPackage) {
      return false;
    }
    return _localImagePath == null || _localImagePath!.isEmpty;
  }

  bool get _hasMissingCustomImageFiles {
    final method = _activeMethod;
    if (method == null ||
        !method.supportsCustomFiles ||
        _sourceMode != ImageSourceMode.customFiles) {
      return false;
    }
    return method.imageFiles.any(
      (file) => (_customImageFiles[file.role] ?? '').isEmpty,
    );
  }

  bool get _hasMissingExtraFiles {
    final method = _activeMethod;
    if (method == null) return false;
    final extras = _currentExtraFiles;
    return method.extras.any((extra) => (extras[extra.role] ?? '').isEmpty);
  }

  void _checkCustomImageFiles(FlashMethodDto method) {
    if (!method.supportsCustomFiles ||
        _sourceMode != ImageSourceMode.customFiles) {
      return;
    }
    for (final file in method.imageFiles) {
      final filePath = _customImageFiles[file.role];
      if (filePath != null && filePath.isNotEmpty) {
        _fileChecks.checkCustomImage(file.role, filePath);
      }
    }
  }

  void _startRestoredChecks() {
    final method = _activeMethod;
    if (method == null) return;

    final path = _localImagePath;
    if (method.needsImage &&
        _sourceMode == ImageSourceMode.localPackage &&
        path != null &&
        path.isNotEmpty) {
      _fileChecks.checkPackage(path, method.via);
    }

    _checkCustomImageFiles(method);

    final files = _currentExtraFiles;
    for (final extra in method.extras) {
      final extraPath = files[extra.role];
      if (extraPath == null || extraPath.isEmpty) continue;
      _fileChecks.checkExtra(method.id, extra.role, extraPath);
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
    if (method == null ||
        !method.needsImage ||
        _sourceMode != ImageSourceMode.online) {
      return false;
    }
    return _resolveOnlineImage(asyncImages) == null;
  }

  bool _canConfirmWith(
    AsyncValue<List<ImageDto>>? asyncImages,
    FileValidation validation,
  ) {
    if (_selectedGroup == null || _selectedModel == null) return false;
    return !_isPickingFile &&
        !_hasMissingLocalImage &&
        !_hasMissingCustomImageFiles &&
        !_hasMissingOnlineImage(asyncImages) &&
        !_hasMissingExtraFiles &&
        !validation.checking &&
        validation.localImageIssue == null &&
        validation.customImageIssues.isEmpty &&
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
      _sourceMode = ImageSourceMode.online;
      _selectedOnlineImage = null;
      _localImagePath = null;
      _sectorSize = defaultSectorSize;
      _verifyFiles = true;
      _customImageFiles.clear();
      _extraFilesByVia.clear();
      _fileChecks.clearAll();
    });
  }

  void _selectFlashMethod(String methodId) {
    if (_selectedFlashVia == methodId) return;
    setState(() {
      _selectedFlashVia = methodId;
      final method = _activeMethod;
      if (method == null) return;

      if (!method.supportsCustomFiles &&
          _sourceMode == ImageSourceMode.customFiles) {
        _sourceMode = ImageSourceMode.online;
      }

      if (method.needsImage &&
          _sourceMode == ImageSourceMode.localPackage &&
          _localImagePath != null &&
          _localImagePath!.isNotEmpty) {
        _fileChecks.checkPackage(_localImagePath!, method.via);
      }

      _checkCustomImageFiles(method);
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

  void _onLocalImagePicked(FlashMethodDto method, String path) {
    _localImagePath = path;
    _sourceMode = ImageSourceMode.localPackage;
    _fileChecks.checkPackage(path, method.via);
  }

  void _selectCustomImageMode() {
    final method = _activeMethod;
    if (method == null || !method.supportsCustomFiles) return;
    setState(() {
      _sourceMode = ImageSourceMode.customFiles;
      _checkCustomImageFiles(method);
    });
  }

  Future<void> _pickCustomImageFile(FileRequirementDto file) {
    final l10n = context.l10n;
    final dialogTitle = l10n.selectFileDialogTitle(
      file.role.label(l10n),
      file.hint,
    );
    return _runFilePick(
      dialogTitle: dialogTitle,
      allowedExtensions: file.allowedExtensions,
      onPicked: (path) {
        _customImageFiles[file.role] = path;
        _fileChecks.checkCustomImage(file.role, path);
      },
    );
  }

  void _clearCustomImageFile(FileRequirementDto file) {
    setState(() {
      _customImageFiles.remove(file.role);
      _fileChecks.clearCustomImage(file.role);
    });
  }

  Future<void> _pickExtraFile(
    FlashMethodDto method,
    FileRequirementDto extra,
  ) {
    final l10n = context.l10n;
    final dialogTitle = l10n.selectFileDialogTitle(
      extra.role.label(l10n),
      extra.hint,
    );
    return _runFilePick(
      dialogTitle: dialogTitle,
      allowedExtensions: extra.allowedExtensions,
      onPicked: (path) {
        _extraFilesByVia.putIfAbsent(method.id, () => {})[extra.role] = path;
        _fileChecks.checkExtra(method.id, extra.role, path);
      },
    );
  }

  void _clearExtraFile(FlashMethodDto method, FileRequirementDto extra) {
    setState(() {
      _extraFilesByVia[method.id]?.remove(extra.role);
      _fileChecks.clearExtra(method.id, extra.role);
    });
  }

  void _clearLocalImage() {
    setState(() {
      _localImagePath = null;
      _fileChecks.clearImage();
    });
  }

  Future<void> _pickLocalImage() {
    final method = _activeMethod;
    if (method == null || !method.needsImage) return Future.value();
    final l10n = context.l10n;
    final dialogTitle = method.supportsCustomFiles
        ? l10n.selectLocalArchiveDialogTitle
        : l10n.selectLocalIsoDialogTitle;
    return _runFilePick(
      dialogTitle: dialogTitle,
      allowedExtensions: method.packageExtensions,
      onPicked: (path) => _onLocalImagePicked(method, path),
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
    final extras = <ArtifactRoleDto, String>{
      if (method != null)
        for (final extra in method.extras)
          if (map[extra.role] case final path? when path.isNotEmpty)
            extra.role: path,
    };

    final needsImage = method != null && method.needsImage;
    final isOnlineImage = needsImage && _sourceMode == ImageSourceMode.online;
    final isLocalPackage =
        needsImage && _sourceMode == ImageSourceMode.localPackage;
    final isCustomFiles =
        method != null &&
        method.supportsCustomFiles &&
        _sourceMode == ImageSourceMode.customFiles;
    final customImageFiles = <ArtifactRoleDto, String>{
      if (isCustomFiles)
        for (final file in method.imageFiles)
          if (_customImageFiles[file.role] case final path?
              when path.isNotEmpty)
            file.role: path,
    };
    final supportsSectorSize = method != null && method.supportsSectorSize;

    widget.onConfirm(
      SelectedDevice(
        group: group,
        model: model,
        flashVia: method?.id,
        onlineImage: isOnlineImage ? _resolveOnlineImage(asyncImages) : null,
        localImagePath: isLocalPackage ? _localImagePath : null,
        customImageFiles: Map<ArtifactRoleDto, String>.unmodifiable(
          customImageFiles,
        ),
        extraFiles: Map<ArtifactRoleDto, String>.unmodifiable(extras),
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
                sourceMode: _sourceMode,
                localImagePath: _localImagePath,
                customImageFiles: _customImageFiles,
                extraFiles: _currentExtraFiles,
              );
              return DeviceOptionsPane(
                hasDevice: hasDevice,
                methods:
                    _selectedGroup?.flashMethods ?? const <FlashMethodDto>[],
                activeMethod: activeMethod,
                sourceMode: _sourceMode,
                asyncImages: asyncImages,
                selectedOnlineImage: _resolveOnlineImage(asyncImages),
                localImagePath: _localImagePath,
                localImageIssue: validation.localImageIssue,
                customImageFiles: _customImageFiles,
                customImageIssues: validation.customImageIssues,
                sectorSize: _sectorSize,
                verifyFiles: _verifyFiles,
                extraFiles: _currentExtraFiles,
                extraIssues: validation.extraIssues,
                isPickingFile: _isPickingFile,
                canConfirm: _canConfirmWith(asyncImages, validation),
                onSelectOnlineImage: (image) {
                  setState(() {
                    _selectedOnlineImage = image;
                    _sourceMode = ImageSourceMode.online;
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
                onSelectCustomFiles: _selectCustomImageMode,
                onPickCustomImageFile: _pickCustomImageFile,
                onClearCustomImageFile: _clearCustomImageFile,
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
