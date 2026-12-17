# macOS 适配实施计划

日期：2026-12-17  
范围：`app/`、`crates/shared/`、`crates/sidecar/`、`crates/bridge/`、`crates/cli/`、`packaging/`、`.github/`、`flake.nix`、`docs/`

## 目标

按先 CLI 后 App 的顺序完成 macOS 适配：打通 CLI/helper（IPC、块设备、Fastboot/RockUSB），完成 Flutter 桌面端、打包、CI 与回归验证。

## 已确认决策

- **D1 提权**：块设备经 `/usr/libexec/authopen` 获取 fd 后进程内写入，不启动 root helper、不经 shell；仅允许校验后的 `/dev/rdiskN`，写入前卸载并区分取消/占用/权限错误。
- **USB 刷写**：Fastboot/RockUSB 通过 nusb IOKit 在普通用户态访问，无需 root。
- **D2 块设备**：`diskutil -plist` 枚举，过滤非整盘、APFS 合成卷、虚拟盘与系统盘；`/dev/diskN` 展示、`/dev/rdiskN` 写入，完成后 `F_FULLFSYNC`。
- **D3 打包**：仅 ad-hoc 签名，关闭 App Sandbox，Release universal（arm64 + x86_64），最低 macOS 26.0。
- **D4 标题栏**：全平台保持统一的隐藏标题栏与自绘窗口按钮样式，并在所有平台禁用全屏（`isFullScreenable = false`）。

## 开发与验证目标

- 本机作为唯一代码库；远程开发机 `apple@appledemac-mini.lan`（`ssh apple@appledemac-mini.lan`）仅用于同步后的构建、测试与真机验证，不在远端修改代码或提交。
- 所有修改在本机完成，并依据远程构建与测试结果持续迭代。

## 分阶段实施

### Phase 0：环境准备

- ~~可用远程开发机 `ssh apple@appledemac-mini.lan` 用于各阶段的构建与真机验证。~~
- ~~工具链就绪，支持 arm64 与 x86_64 双架构构建。~~
- 测试机、USB 盘与 Rockchip/Fastboot 开发板就绪（arm64 开发机与 USB 盘已就绪；x86_64 测试机与开发板待接入）。

### Phase 1：CLI/helper 基础打通

- ~~helper 能在普通用户下启动并稳定支持优雅退出与异常退出。~~
- ~~IPC 握手、socket 安全与 peer 身份校验可靠。~~
- ~~CLI 基础命令（设备、镜像、manifest、缓存）与 client 生命周期管理可用。~~

### Phase 2：块设备枚举与写入

- ~~正确枚举整盘并识别系统盘、虚拟盘与可移除盘。~~
- ~~写入前安全卸载并校验目标，写入过程经授权且避免依赖 Full Disk Access。~~
- ~~真实 U 盘刷写可用（含整盘与 GPT 方式），异常与取消场景有明确错误。~~

### Phase 3：Fastboot / RockUSB

- ~~普通用户态下识别开发板（真机 USB 枚举已实测通过）及重连实例释放/校验（`FastbootSession::reconnect` / `usb::reconnect`）完成。~~
- 开发板连接后的 Fastboot / RockUSB 刷写 smoke test 与跨重连实测待完成；权限与驱动要求将在实测确认后于 Phase 6 统一补充到文档。

### Phase 4：Flutter macOS 工程与桥接

- ~~macOS Flutter 工程、关闭沙箱、双架构（Release Universal `x86_64` + `arm64`）与 ad-hoc 签名构建及 `SKIP_RUST_BUILD=1` 流程完成。~~
- ~~应用正常加载 `libbridge.dylib` 与 `deepin-ports-installer-helper`，桌面端可启动运行，FFI 目标列表扫描与 UI 展示验证通过。~~

### Phase 6：打包、CI 与文档

- ~~产出可分发、可 ad-hoc 签名的 universal 应用包（`.dmg`）与 universal CLI 归档（`.tar.gz`）。~~
- ~~CI 覆盖 macOS 构建、测试与打包（`.github/workflows/macos.yml`），并接入统一流程（`.github/workflows/ci.yml`）。~~
- ~~相关开发、环境与使用文档完成更新（`docs/development.md`、`README.md`）。~~

### Phase 7：回归验证

- Linux/Windows 无回归。
- macOS CLI 基础命令、目标扫描、真实 USB 刷写、Fastboot/RockUSB 与异常场景验证通过。
- macOS GUI 启动、目标列表、文件选择、关闭守卫与真实 USB 刷写验证通过。
- 发布产物可正常运行、授权刷写与双架构校验通过，Gatekeeper 绕过流程可用。

## 风险与注意

- **目标校验**：只对经校验的块设备调用 `authopen`，规范化路径并校验 `stat` 设备类型，防符号链接/TOCTOU；参数数组 `exec`，不经 shell。
- **磁盘仲裁**：写入过程中可能被自动挂载/占用，卸载后需确认不被重新挂载。
- **TCC**：`authopen` 打开块设备不需要 Full Disk Access；USB/可移除卷仍可能有系统提示，需在 README 说明。
- **APFS 合成卷**：枚举与写入必须过滤，避免误刷系统盘。
- **UDS 与 PeerCreds**：socket 路径保持 < 104 字节；macOS `PeerCreds` 无 pid，校验勿依赖 pid。
- **nusb 差异**：macOS `bus_id`/`port_chain` 与 Linux 不同，重连匹配需实测。

## 里程碑

| 里程碑 | 内容 | 完成标准 |
| --- | --- | --- |
| M1 | Phase 0 + 1 | CLI/helper 编译运行，基础命令与 IPC 握手/peer 校验通过 |
| M2 | Phase 2 | 列出 USB 盘并经 `authopen` 完成真实 U 盘刷写（含 GPT） |
| M3 | Phase 3 | Fastboot/RockUSB 识别与 smoke test 通过 |
| M4 | Phase 4 | `.app` 加载 dylib/helper，GUI 目标列表/文件选择/刷写可用 |
| M5 | Phase 6 + 7 | 打包/CI/文档落地，验证矩阵通过 |
