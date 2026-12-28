# deepin Ports 安装器

**deepin Ports 安装器**是由 deepin 社区开发的图形化镜像刷写工具，支持目前 deepin-ports 适配的绝大部分设备。

![主页](./docs/screenshots/homepage.png)

## 快速上手

本安装器采用直观的三段式交互界面：

1. **选择目标机型**：首先，选择您要运行 deepin 操作系统的设备型号：

![型号选择](./docs/screenshots/devices.png)

> 在此弹窗中，您也可以按需配置安装方式及高级选项。

2. **选择目标设备**：完成机型确认后，选择需要写入镜像的存储设备或目标硬件：

![目标选择](./docs/screenshots/targets.png)

3. **开始刷写**：最后，点击“开始刷写”即可启动烧录流程。

> 点击刷写后，安装器将自动完成系统镜像的下载、本地缓存与完整性校验，并在获取管理员权限后执行写入操作。

## 额外文件配置

部分特定设备除了系统镜像外，还需搭配额外的引导或固件文件进行刷写。这些补充文件通常可在 [deepin-ports-kernel Actions 构建页面](https://github.com/deepin-community/deepin-ports-kernel/actions) 中获取。请参考对应设备的安装指南下载所需文件，并在安装器中手动指定。

## 疑难解答

### 为什么目标设备列表中没有显示我的设备？
* 请检查数据线与硬件连接是否稳固。
* 若使用 Fastboot 或 RockUSB 刷写模式，请确认电脑已正确安装对应的驱动程序。RockUSB 刷写模式支持瑞芯微官方驱动。

### macOS 提示“无法验证开发者”或“已损坏”？
* 拖入 `/Applications` 后执行 `xattr -cr "/Applications/deepin Ports Installer.app"` 即可正常打开。

### 如何让 Rockchip 设备进入刷写模式？
* 先将设备进入 MaskROM 模式（通常需在按住 MaskROM 按键的状态下通电，并通过 USB 连接电脑），再加载 SPL Loader 进入刷写模式。详细步骤请参考 [Rockchip 通用镜像安装指南](https://deepin-community.github.io/sig-deepin-ports/docs/install/rockchip#%E8%BF%9B%E5%85%A5%E5%88%B7%E5%86%99%E6%A8%A1%E5%BC%8F)。
* 进入刷写模式后，设备在电脑上呈现的 USB 设备会发生变化（从 MaskROM 设备变为 Loader 设备）。如果安装器中原有的目标设备消失，请点击“刷新”重新扫描并选择新的目标设备。

### 如何彻底卸载并清理残留的配置与缓存？
* 卸载或删除程序不会自动清理本地配置与镜像缓存，各平台残留路径及清理命令见 [卸载与数据清理指南](./docs/uninstall.md)。

## 问题反馈与注意事项

deepin Ports 安装器目前仍处于 **Alpha 测试阶段**，使用过程中可能会遇到未知问题。**操作前请务必备份个人重要数据**，以免刷写过程导致数据丢失。如遇到 Bug 或有改进建议，欢迎前往 [GitHub Issues](https://github.com/deepin-community/deepin-ports-installer/issues) 提交反馈。
