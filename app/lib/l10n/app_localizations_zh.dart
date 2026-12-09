// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get appTitle => 'deepin Ports 安装器';

  @override
  String get minimizeTooltip => '最小化';

  @override
  String get closeTooltip => '关闭';

  @override
  String get menuTooltip => '菜单';

  @override
  String get closeSettingsDialogLabel => '关闭设置弹窗';

  @override
  String get settingsTabLabel => '设置';

  @override
  String get aboutTabLabel => '关于';

  @override
  String get aboutDescription => '用于为 RISC-V 和 ARM64 设备刷写 deepin 系统的安装工具。';

  @override
  String get aboutSourceCodeLabel => '源码地址';

  @override
  String get cacheDirectoryLabel => '缓存目录';

  @override
  String get cacheDirectoryDescription => '用于存放下载和解压的镜像文件。';

  @override
  String get resetCacheDirectoryLabel => '恢复默认';

  @override
  String get selectCacheDirectoryDialogTitle => '选择缓存目录';

  @override
  String get cacheEmptyStatus => '暂无缓存文件。';

  @override
  String cacheSizeSummary(String size, int count) {
    return '已缓存 $count 个文件，占用 $size。';
  }

  @override
  String get clearCacheLabel => '清理缓存';

  @override
  String get clearingCacheLabel => '清理中...';

  @override
  String get closeClearCacheDialogLabel => '关闭清理缓存确认弹窗';

  @override
  String get clearCacheConfirmTitle => '清理已缓存的镜像文件？';

  @override
  String clearCacheConfirmMessage(String size) {
    return '这将删除 $size 的已下载镜像与解压缓存文件，用于断点续传的临时文件也会一并清理。';
  }

  @override
  String get cancelLabel => '取消';

  @override
  String get cacheDirUpdatedMessage => '缓存目录已更新。';

  @override
  String get cacheDirResetMessage => '缓存目录已恢复为默认位置。';

  @override
  String cacheClearedMessage(String size) {
    return '已清理 $size 的缓存文件。';
  }

  @override
  String get cacheAlreadyEmptyMessage => '缓存已为空。';

  @override
  String failedToLoadCacheInfo(String error) {
    return '加载缓存设置失败：$error';
  }

  @override
  String get cacheLockedWhileFlashing => '正在刷写设备，暂时无法更改或清理缓存。';

  @override
  String get selectDeviceFirstMessage => '请先选择设备。';

  @override
  String get selectTargetFirstMessage => '请先选择目标设备。';

  @override
  String get selectDeviceSemantics => '选择设备类型';

  @override
  String get selectDeviceButtonLabel => '选择设备';

  @override
  String get selectTargetSemantics => '选择目标设备';

  @override
  String get selectTargetButtonLabel => '选择目标';

  @override
  String get startFlashingSemantics => '开始刷写';

  @override
  String get flashButtonLabel => '开始刷写';

  @override
  String get closeDeviceDialogLabel => '关闭设备选择弹窗';

  @override
  String get closeTargetDialogLabel => '关闭目标设备弹窗';

  @override
  String get closeCancelDialogLabel => '关闭取消确认弹窗';

  @override
  String get closeErrorDialogLabel => '关闭错误详情弹窗';

  @override
  String get copyErrorLabel => '复制';

  @override
  String get copiedLabel => '已复制';

  @override
  String get archTabAll => '全部';

  @override
  String get archTabRiscv => 'RISC-V';

  @override
  String get archTabArm64 => 'ARM64';

  @override
  String failedToLoadDevices(String error) {
    return '加载设备列表失败：$error';
  }

  @override
  String get noMatchingDevices => '没有匹配的设备。';

  @override
  String get searchDevicesHint => '搜索设备，例如 昉·星光 2、瑞莎 ROCK 5';

  @override
  String get imageSourceOnline => '在线';

  @override
  String get imageSourceLocal => '本地';

  @override
  String get selectDeviceToContinue => '请选择设备以继续';

  @override
  String get flashMethodSectionTitle => '刷写方式';

  @override
  String get align4kLabel => '启用 4K 对齐';

  @override
  String get align4kHelp => '使用 4096 字节扇区（4Kn），通常为 UFS 模块强制要求。';

  @override
  String get verifyFilesLabel => '启用文件校验';

  @override
  String get verifyFilesHelp => '刷写前校验文件完整性（SHA-256）。';

  @override
  String get requiredFilesSectionTitle => '所需文件';

  @override
  String failedToScanTargets(String error) {
    return '扫描目标设备失败：$error';
  }

  @override
  String get refreshLabel => '刷新';

  @override
  String get confirmLabel => '确认';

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
  String get flashPhaseSyncing => '正在同步';

  @override
  String get flashPhaseCancelling => '正在取消';

  @override
  String get flashPhaseCancelled => '已取消';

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

  @override
  String get cancelFlashButtonLabel => '取消刷写';

  @override
  String get cancellingButtonLabel => '取消中...';

  @override
  String get flashCancelledMessage => '已取消刷写。';

  @override
  String get cancelConfirmTitle => '取消刷写？';

  @override
  String get cancelConfirmMessage => '安装任务正在进行中。现在取消将安全中止操作并清理临时文件。';

  @override
  String get cancelConfirmWritingMessage =>
      '正在向目标设备写入数据。现在取消将安全中止写入，目标设备可能处于未完成状态。';

  @override
  String get cancelConfirmStopFlashing => '中止刷写';

  @override
  String get exitConfirmTitle => '取消刷写并退出？';

  @override
  String get exitConfirmMessage => '安装任务正在进行中。现在退出将安全中止操作并清理临时文件。';

  @override
  String get exitConfirmWritingMessage =>
      '正在向目标设备写入数据。现在退出将安全中止写入，目标设备可能处于未完成状态。';

  @override
  String get exitConfirmKeepFlashing => '继续刷写';

  @override
  String get exitConfirmStopAndExit => '中止并退出';

  @override
  String flashCompletedMessage(String source, String target) {
    return '已将 $source 刷写至 $target。';
  }

  @override
  String get socJh7110Label => '赛昉 JH7110';

  @override
  String get socEic7700Label => '奕斯伟 EIC7700';

  @override
  String get socSg2042Label => '算能 SG2042';

  @override
  String get socSg2044Label => '算能 SG2044';

  @override
  String get socTh1520Label => '平头哥 TH1520';

  @override
  String get socK1Label => '进迭时空 K1';

  @override
  String get socK3Label => '进迭时空 K3';

  @override
  String get socGenericLabel => '通用 RISC-V';

  @override
  String get socPhytiumpiLabel => '飞腾';

  @override
  String get socQcomLabel => '高通';

  @override
  String get socRockchipLabel => '瑞芯微';

  @override
  String get socA733Label => '全志 A733';

  @override
  String get modelVisionfive2Label => '昉·星光 2';

  @override
  String get modelMilkvMarsLabel => 'Milk-V Mars';

  @override
  String get modelDcRomaLabel => 'DC-ROMA';

  @override
  String get modelEic7700EvbLabel => 'EIC7700 EVB';

  @override
  String get modelHifivePremierP550Label => 'HiFive Premier P550';

  @override
  String get modelMilkvMegrezLabel => 'Milk-V Megrez';

  @override
  String get modelStarPro64Label => 'StarPro64';

  @override
  String get modelEic7700SbcLabel => 'EIC7700 SBC';

  @override
  String get modelSg2042EvbLabel => 'SG2042 EVB';

  @override
  String get modelMilkvPioneerLabel => 'Milk-V Pioneer';

  @override
  String get modelSg2044EvbLabel => 'SG2044 EVB';

  @override
  String get modelTHeadLightALabel => '平头哥 Light-A';

  @override
  String get modelLicheepi4aLabel => '荔枝派 4A';

  @override
  String get modelMilkvMelesLabel => 'Milk-V Meles';

  @override
  String get modelMuseBoxLabel => 'MUSE Box';

  @override
  String get modelMuseBookLabel => 'MUSE Book';

  @override
  String get modelMusePiLabel => 'MUSE Pi';

  @override
  String get modelMusePiProLabel => 'MUSE Pi Pro';

  @override
  String get modelDcRoma2Label => 'DC-ROMA II';

  @override
  String get modelLicheepi3aLabel => '荔枝派 3A';

  @override
  String get modelOrangepiRv2Label => '香橙派 RV2';

  @override
  String get modelK3PicoItxLabel => 'K3 Pico-ITX';

  @override
  String get modelQemuRvLabel => 'QEMU RISC-V';

  @override
  String get modelMilkvTitanLabel => 'Milk-V Titan';

  @override
  String get modelUltrariscDp1000Label => 'UltraRISC DP1000';

  @override
  String get modelSophgoSg2044Label => '算能 SG2044';

  @override
  String get modelPhytiumPiLabel => '飞腾派';

  @override
  String get modelRadxaDragonQ6aLabel => '瑞莎 Dragon Q6A';

  @override
  String get modelRadxaDragonQ8bLabel => '瑞莎 Dragon Q8B';

  @override
  String get modelRadxaRock5Label => '瑞莎 ROCK 5';

  @override
  String get modelRadxaRock4dLabel => '瑞莎 ROCK 4D';

  @override
  String get modelDshanpiA1Label => '东山派 A1';

  @override
  String get modelOtherRockchipDevicesLabel => '其他瑞芯微设备';

  @override
  String get modelRadxaCubieA7aLabel => '瑞莎 Cubie A7A';

  @override
  String get modelRadxaCubieA7zLabel => '瑞莎 Cubie A7Z';
}
