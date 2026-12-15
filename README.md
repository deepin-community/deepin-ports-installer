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

## 问题反馈与注意事项

deepin Ports 安装器目前仍处于 **Alpha 测试阶段**，使用过程中可能会遇到未知问题。**操作前请务必备份个人重要数据**，以免刷写过程导致数据丢失。如遇到 Bug 或有改进建议，欢迎前往 [GitHub Issues](https://github.com/deepin-community/deepin-ports-installer/issues) 提交反馈。
