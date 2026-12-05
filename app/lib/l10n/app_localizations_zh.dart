// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get flashMethodDdWholeLabel => '整盘写入';

  @override
  String get flashMethodIsoWriteLabel => 'ISO 镜像写入';

  @override
  String get flashMethodDdBootRootLabel => '分区写入 (Boot + Root)';

  @override
  String get flashMethodDdEfiRootLabel => '分区写入 (EFI + Root)';

  @override
  String get flashMethodDdRootLabel => '单分区写入 (Root)';

  @override
  String get flashMethodDdTh1520Label => '分区写入 (Boot + Swap + Root)';

  @override
  String get flashMethodDdA733Label => '磁盘写入 (A733)';

  @override
  String get flashMethodFastbootLabel => 'Fastboot 刷写';

  @override
  String get flashMethodFastbootTh1520Label => 'Fastboot 刷写';

  @override
  String get flashMethodFastbootSpacemitLabel => 'Fastboot 刷写 (SpacemiT)';

  @override
  String get flashMethodRkLoaderLabel => 'RockUSB SPL 引导加载';

  @override
  String get flashMethodRkRootLabel => 'RockUSB 根分区镜像';

  @override
  String get flashMethodRkSpiLabel => 'RockUSB SPI 引导加载器';

  @override
  String get flashMethodRkIdbloaderUbootLabel => 'RockUSB IDBLoader 与 U-Boot';

  @override
  String get flashMethodDdWholeDesc => '将单个整盘镜像直接写入存储介质';

  @override
  String get flashMethodIsoWriteDesc => '将可启动 ISO 镜像写入可移动介质';

  @override
  String get flashMethodDdBootRootDesc => '划分 boot 与 root 分区并写入对应分区镜像';

  @override
  String get flashMethodDdEfiRootDesc => '划分 EFI 与 root 分区并写入对应分区镜像';

  @override
  String get flashMethodDdRootDesc => '创建单个 root 分区并写入根分区镜像';

  @override
  String get flashMethodDdTh1520Desc => '划分 boot、swap 与 root 分区并写入镜像';

  @override
  String get flashMethodDdA733Desc => '划分介质分区并写入 boot0、U-Boot 与根分区镜像';

  @override
  String get flashMethodFastbootDesc => '通过 Fastboot 刷写 boot 与 root 分区';

  @override
  String get flashMethodFastbootTh1520Desc =>
      '通过 Fastboot 刷写 U-Boot、boot 与 root';

  @override
  String get flashMethodFastbootSpacemitDesc =>
      '通过 Fastboot 刷写原厂引导加载器、boot 与 root';

  @override
  String get flashMethodRkLoaderDesc => '通过 RockUSB 加载 MaskROM SPL 引导程序';

  @override
  String get flashMethodRkRootDesc => '通过 RockUSB 写入根分区镜像';

  @override
  String get flashMethodRkSpiDesc => '通过 RockUSB 写入 SPI 引导加载器';

  @override
  String get flashMethodRkIdbloaderUbootDesc =>
      '通过 RockUSB 写入 IDBLoader 与 U-Boot';

  @override
  String get extraRoleLoaderLabel => 'SPL 引导程序';

  @override
  String get extraRoleBootinfoLabel => 'Bootinfo';

  @override
  String get extraRoleFsblLabel => 'FSBL';

  @override
  String get extraRoleEnvLabel => 'U-Boot 环境变量';

  @override
  String get extraRoleOpensbiLabel => 'OpenSBI';

  @override
  String get extraRoleBoot0Label => 'Boot0';

  @override
  String get extraRoleIdbloaderLabel => 'IDBLoader';

  @override
  String get extraRoleUbootLabel => 'U-Boot';

  @override
  String selectFilePlaceholder(String hint) {
    return '选择 $hint';
  }

  @override
  String selectExtraFileDialogTitle(String label, String hint) {
    return '选择 $label ($hint)';
  }

  @override
  String get selectLocalImagePlaceholder => '选择本地镜像...';

  @override
  String get selectLocalImageDialogTitle => '选择本地镜像文件';

  @override
  String get latestBadge => '最新';

  @override
  String get loadingImageVersions => '正在加载镜像版本...';

  @override
  String get failedToLoadImages => '加载镜像版本失败。';

  @override
  String get noOnlineImagesAvailable => '该设备暂无可用的在线镜像。';

  @override
  String get retryLabel => '重试';

  @override
  String get noTargetsTitle => '未检测到目标设备。';

  @override
  String get noTargetsHint => '请连接支持的设备后点击刷新。';

  @override
  String get noBlockTargetsTitle => '未检测到可用的存储设备。';

  @override
  String get noBlockTargetsHint => '请插入 SD 卡或 U 盘后点击刷新。';

  @override
  String get noFastbootTargetsTitle => '未检测到 Fastboot 设备。';

  @override
  String get noFastbootTargetsHint => '请将开发板进入 Fastboot 模式并通过 USB 连接后点击刷新。';

  @override
  String get noRockusbTargetsTitle => '未检测到 RockUSB 设备。';

  @override
  String get noRockusbTargetsHint =>
      '请将开发板进入 MaskROM 或 Loader 模式并通过 USB 连接后点击刷新。';

  @override
  String get flashPhasePreparing => '正在准备';

  @override
  String get flashPhaseDownloading => '正在下载';

  @override
  String get flashPhaseExtracting => '正在解压';

  @override
  String get flashPhaseVerifying => '正在校验';

  @override
  String get flashPhaseWriting => '正在写入';

  @override
  String get flashPhaseCompleted => '刷写完成';

  @override
  String get flashPhaseFailed => '刷写失败';

  @override
  String flashStepCounter(int current, int total) {
    return '$current/$total';
  }

  @override
  String get flashProgressIndeterminate => '进行中';

  @override
  String get flashingButtonLabel => '刷写中...';
}
