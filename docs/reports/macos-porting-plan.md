# macOS 适配实施计划

日期：2026-12-17  
范围：`app/`、`crates/shared/`、`crates/sidecar/`、`crates/bridge/`、`crates/cli/`、`packaging/`、`.github/`、`flake.nix`、`docs/`

## 目标

按 **先 CLI 后 App** 的顺序推进：先打通 Rust CLI/helper（启动与 IPC、块设备枚举与写入、USB 刷写），再接 Flutter 桌面端，最后做打包、CI 与回归。

当前核心缺口：

- `targets/block_device.rs`、`sidecar/platform/macos.rs`、`sidecar/driver/block/macos.rs` 均为 `todo!()`；
- 无 `app/macos/` 工程、无 macOS 打包脚本与 CI；
- `app/lib/rust/rust_bridge.dart` 仅支持 Linux/Windows。

## 已确认决策

- **D1 提权：`authopen`**。helper 以普通用户运行，不启动 root helper。写块设备时调用 `/usr/libexec/authopen -stdoutpipe -o <O_RDWR> /dev/rdiskN`，经 `socketpair` + `SCM_RIGHTS` 取回 fd 后进程内写入；不走 shell，不用 `-w`（避免截断）。仅允许经校验的 `/dev/diskN`/`/dev/rdiskN`，打开前校验设备类型并 `diskutil unmountDisk`；区分 `ECANCELED`（取消）、`EBUSY`、`EPERM`/`EACCES`。普通文件路径不走 `authopen`。首版不用 `-extauth`。
- **USB 刷写**：Fastboot/RockUSB 通过 nusb 的 macOS IOKit 后端在普通用户态访问，不需要 root；`authopen` 只负责块设备，Phase 3 实测确认。
- **D2 块设备：`diskutil` + raw**。`diskutil list/info -plist` 枚举整盘，过滤 `Whole != true`、APFS 合成卷、虚拟盘和系统盘；枚举与 UI 用 `/dev/diskN`，写入映射到 `/dev/rdiskN`；完成后 `sync_all`/`F_FULLFSYNC`。
- **D3 签名/沙箱/架构**：不做 Developer ID 签名与公证，仅 ad-hoc 签名；关闭 App Sandbox；Release 为 universal（`arm64` + `x86_64`，Rust 双目标 + `lipo`）；最低 macOS 26.0。
- **D4 标题栏**：使用系统原生标题栏与 traffic lights（`TitleBarStyle.normal`），隐藏自绘窗口按钮。

## 分阶段实施

### Phase 0：环境准备

- 确认 Xcode/Flutter/CocoaPods/Rust 版本，安装 `aarch64-apple-darwin`、`x86_64-apple-darwin` 目标。
- 准备 arm64/x86_64 测试机、USB 盘与 Rockchip/Fastboot 开发板。

### Phase 1：CLI/helper 基础打通

- 实现 `sidecar/platform/macos.rs`：直接 `Command::new(program).arg("--socket").arg(name)` 启动 helper；`Process` 支持 `wait_graceful`/`wait_exit`/`Drop`；`ExpectedPeer` 为当前 euid；`SYSTEM_HELPER_PATHS` 留空。
- `sidecar/peer/unix.rs` 增加 macOS 分支：校验对端 euid == 自身 euid，不依赖 `PKEXEC_UID`/pid。
- 检查 `ipc.rs`：`/tmp/<name>` 长度 < 104 字节、socket 权限与清理；检查 `config.rs` 目录与 `fsx` 路径行为。
- 验证：`cargo build -p cli -p sidecar`、`cargo test -p shared -p sidecar`；CLI `devices`/`images`/`manifest`/`cache` smoke test；`Client::launch` 握手、异常退出与取消。

### Phase 2：块设备枚举与写入

- `targets.rs` 增加 `Enumerator::MacosDiskutil`（serde `diskutil:plist`）并接入 `kind()`/渲染。
- 新增 `targets/block_device/macos.rs`：解析 `diskutil list/info -plist`，产出整盘路径、容量、总线、分区表、扇区大小、挂载点及 system/removable/virtual 标志；补解析单测。
- 实现 `sidecar/driver/block/macos.rs`：映射 `/dev/diskN` → `/dev/rdiskN`；`diskutil unmountDisk`（必要时 `force`）；校验设备类型；`authopen` 取 fd；容量用 `diskutil`/ioctl；扇区对齐复用 `SectorAlignedDisk`；`finish` 做 `F_FULLFSYNC`；普通文件路径直开；补单测。
- 确认 `FlashPlan.target` 校验与 `/dev/diskN` 一致。
- 验证：真实 U 盘 `flash`（`dd-whole` 与 GPT 方式）、已挂载盘自动卸载、系统盘拒绝、拔盘报错、授权取消/失败、无 Full Disk Access 时仍可写入。

### Phase 3：Fastboot / RockUSB

- 验证 `targets/usb.rs` 与 nusb 在非 root 下枚举/打开设备；检查 `target_paths()`、`matches()`、`same_port()` 在 macOS `bus_id`/`port_chain` 下是否稳定，必要时改用序列号/registry id。
- 验证 `driver/fastboot.rs`、`driver/rk/unix.rs` 用户态访问；补 macOS 单测。
- 验证：`targets` 列出开发板；完成一次 Fastboot 或 RockUSB smoke test；记录权限/驱动要求。

### Phase 4：Flutter macOS 工程与桥接

- 生成 `app/macos/` 工程：Info.plist（`LSMinimumSystemVersion = 26.0`、bundle id）、关闭 App Sandbox、图标、`AppDelegate.swift`、`MainFlutterWindow.swift`、`.metadata`。
- 新增构建脚本（对齐 Linux/Windows 的 `rust_bridge`）：构建 `bridge` + `sidecar`，支持 `SKIP_RUST_BUILD=1`；复制 `libbridge.dylib` 与 helper 到 `.app/Contents/MacOS/`；Release 双架构 `lipo` 合并；Xcode 设 `ARCHS=arm64 x86_64`、`ONLY_ACTIVE_ARCH=NO`。
- 修改 `app/lib/rust/rust_bridge.dart`：支持 `Platform.isMacOS` 与 `libbridge.dylib` 查找路径。
- 验证：`flutter build macos --debug`；`.app` 正常加载 dylib/helper 并展示目标列表。

### Phase 5：UI 与桌面行为

- `main.dart` 使用 `TitleBarStyle.normal`；`app_header_bar.dart` 隐藏自绘窗口按钮并避开 traffic lights。
- 复核沙箱关闭、文件选择器、`about_pane.dart` 的 `open`。
- 确认关闭守卫、全屏/缩放/最小化与刷写交互正常。
- 验证：`flutter analyze && flutter test`，GUI 刷写真实 USB 一次。

### Phase 6：打包、CI 与文档

- `packaging/macos/`：构建 `.app`、校验 universal dylib/helper、生成 `.dmg`、ad-hoc 签名；可选 CLI tar.gz。
- 新增 `.github/workflows/macos.yml`（`macos-latest`）：setup/codegen、clippy/test、flutter analyze/test、双架构构建、打包并上传 artifact；接入 `ci.yml`。
- 更新 `docs/development.md`、`README.md`、`flake.nix`、`.gitignore`（Pods/xcuserdata/DerivedData）。

### Phase 7：回归验证

- Linux/Windows CI 不回归。
- macOS CLI：基础命令、目标扫描、真实 USB 刷写（含 GPT）、Fastboot/RockUSB smoke test、授权取消/拔盘/系统盘拒绝。
- macOS GUI：启动、目标列表、文件选择器、原生标题栏、真实 USB 刷写。
- 产物：拖入 `/Applications` 可运行、`authopen` 授权刷写可用、`lipo -archs` 含双架构、Gatekeeper 绕过流程可用。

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
| M4 | Phase 4 + 5 | `.app` 加载 dylib/helper，GUI 目标列表/文件选择/标题栏/刷写可用 |
| M5 | Phase 6 + 7 | 打包/CI/文档落地，验证矩阵通过 |
