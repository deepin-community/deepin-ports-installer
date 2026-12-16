# macOS 适配实施计划

日期：2026-12-17  
范围：`app/`、`crates/shared/`、`crates/sidecar/`、`crates/bridge/`、`crates/cli/`、`packaging/`、`.github/`、`flake.nix`、`docs/`

## 概述

仓库已经为 macOS 预留了部分条件编译分支，但核心实现均为空桩或 `todo!()`，当前在 macOS 上：

- 目标扫描会直接 panic（`crates/shared/src/targets/block_device.rs`）；
- 提权启动 helper 会 panic（`crates/shared/src/sidecar/platform/macos.rs`）；
- 打开块设备会 panic（`crates/sidecar/src/driver/block/macos.rs`）；
- 没有 Flutter `app/macos/` 桌面工程，也无法构建 `.app`；
- 没有 macOS 打包脚本与 CI 工作流。

本计划按 **“先 CLI 后 App”** 的顺序推进：先让 Rust CLI/helper 在 macOS 上完整跑通（提权、块设备枚举与写入、USB 刷写），再接入 Flutter 桌面端，最后做打包、CI 与回归。

---

## 现状盘点

| 位置 | 当前状态 | 需要处理 |
| --- | --- | --- |
| `crates/shared/src/targets/block_device.rs` | `#[cfg(target_os = "macos")] scan()` 为 `todo!()` | 实现 macOS 块设备枚举 |
| `crates/shared/src/targets.rs` | `Enumerator` 无 macOS 枚举值 | 新增枚举值并接入 `Target::kind()` / 渲染 |
| `crates/shared/src/targets/usb.rs` | 非 Linux 分支返回 `usb:bus-port` 虚拟路径 | 验证 nusb macOS IOKit 后端的路径/重连匹配 |
| `crates/sidecar/src/driver/block/macos.rs` | 打开块设备为 `todo!()`，`Guard` 为空 | 实现卸载、独占打开、容量/扇区、刷新与清理 |
| `crates/shared/src/sidecar/platform/macos.rs` | `SUPPORTED = true`，`spawn()` 为 `todo!()` | 实现 macOS 提权启动 helper |
| `crates/sidecar/src/peer/unix.rs` | 仅支持 `PKEXEC_UID` 校验逻辑 | macOS 提权场景下补充 peer 校验 |
| `crates/shared/src/sidecar/ipc.rs` | 使用 `interprocess::GenericNamespaced` | macOS 映射到 `/tmp/<name>` UDS；确认路径长度/权限/清理 |
| `crates/shared/src/config.rs` | 使用 `directories::ProjectDirs` | 确认 macOS 目录名与 GUI/CLI 一致性 |
| `app/lib/rust/rust_bridge.dart` | 仅处理 Linux（`libbridge.so`）与 Windows（`bridge.dll`） | 增加 macOS `libbridge.dylib` 查找 |
| `app/` | 无 `macos/` 目录 | 生成并维护 Xcode 工程、Info.plist、entitlements、图标 |
| `app/lib/main.dart`、`app/lib/widgets/app_header_bar.dart` | 隐藏原生标题栏 + 自绘窗口按钮 | 适配 macOS traffic lights / 拖拽区域 / 全屏行为 |
| `packaging/` | 只有 `linux/`、`windows/` | 新增 `macos/` 打包脚本（ad-hoc 签名） |
| `.github/workflows/` | 只有 Linux/Windows 工作流 | 新增 `macos.yml` 并接入 `ci.yml` |
| `flake.nix`、`docs/development.md` | 仅覆盖 Linux/Windows | 补充 macOS 开发/构建说明 |
| `crates/*/Cargo.toml` | 只有 `cfg(windows)` 原生依赖 | 按实现方式增加 `cfg(target_os = "macos")` 依赖 |

---

## 已确认的决策

### D1. 提权方式：方案 A（`osascript`）

采用 `osascript -e 'do shell script ... with administrator privileges'` 启动 root helper。

实现要求：

- 严格对 helper 路径与 `--socket <name>` 参数做 shell 转义，处理路径空格与特殊字符；
- 解析 `osascript` 的退出码与 stderr，区分“用户取消授权”与“执行失败”；
- `Process` 保存子进程句柄，支持 `wait_graceful` / `wait_exit` / `Drop`；
- 安全加固：helper 不应长期位于普通用户可写目录（如用户拖入 `/Applications` 且所有者为当前用户）。优先在首次提权时复制到 root 所有目录（如 `/Library/PrivilegedHelperTools/`），或提权前校验 helper 的内容哈希，避免重演 Linux AppImage P0-4 的用户可写 helper 替换风险；
- 保持平台后端接口不变，后续可平滑替换为 `SMJobBless`/`SMAppService`。

决策影响：

- `crates/shared/src/sidecar/platform/macos.rs`（`spawn`、`SYSTEM_HELPER_PATHS`、`ExpectedPeer`、`Process` 生命周期）
- `crates/sidecar/src/peer/unix.rs`（原 uid 传递与校验）
- `packaging/macos/`（helper 路径、安装/卸载）
- `.github/workflows/macos.yml`

### D2. 块设备枚举与写入：方案 A（`diskutil` + raw 设备）

- 枚举：解析 `diskutil list -plist` / `diskutil info -plist`；
- 卸载：`diskutil unmountDisk`（必要时 `force`），卸载整盘上所有已挂载卷；
- 写入：使用标准文件 API 打开 `/dev/rdiskN`（raw 设备，性能更好）；枚举与 UI/CLI 统一以 `/dev/diskN` 作为逻辑标识，sidecar 打开块设备时映射到 `/dev/rdiskN`（普通文件路径不变）；
- 写入完成：`sync_all` / `F_FULLFSYNC`，按需调用 `diskutil` 刷新分区表信息；
- 过滤规则：只列出 `Whole == true` 的整盘，排除 APFS 合成卷、虚拟磁盘、包含 `/` 的系统盘。

### D3. 签名、沙箱与架构

**签名与注册（决定：不做正式签名/公证）**

- 不注册 Apple Developer 账号，不申请 Developer ID 证书，不做公证（notarization）。
- 仅保留 macOS 本地可运行所需的最小签名：Apple Silicon 要求可执行文件至少有 ad-hoc 签名，Xcode 构建/“Sign to Run Locally” 会自动完成这种签名（等价于 `codesign -s -`），不需要任何账号或证书。
- 分发方式：直接分发 ad-hoc 签名的 `.app`/`.dmg`/`.zip`；下载后若被 Gatekeeper 拦截，用户可右键“打开”，或执行 `xattr -dr com.apple.quarantine <app>` 解除隔离属性。
- CI 不配置签名/公证步骤，只产出未公证的 universal 构建产物。

**App Sandbox（决定：关闭）**

- App Sandbox 是 macOS 的应用沙箱机制，开启后应用只能访问自己的容器目录和用户通过文件选择器明确授权的文件，默认禁止 raw 磁盘、USB 设备和控制台/特权操作；上架 Mac App Store 时必须开启，站外分发不强制。
- 本项目需要访问块设备、USB、执行 root helper，**明确关闭 App Sandbox**：移除 `DebugProfile.entitlements` / `Release.entitlements` 中的 `com.apple.security.app-sandbox` 或设为 `false`。

**架构**

- 发布产物为 **Universal Binary（`arm64` + `x86_64`）**；
- Rust 侧需同时构建 `aarch64-apple-darwin` 与 `x86_64-apple-darwin`，用 `lipo -create` 合并 `libbridge.dylib` 与 `deepin-ports-installer-helper`；
- Flutter macOS Release 需确保 `ARCHS` 包含 `arm64 x86_64`、`ONLY_ACTIVE_ARCH=NO`；
- Debug 本地开发可仅构建当前主机架构，Release 打包必须为 universal；
- 最低系统版本：定为 macOS 26.0+；Xcode 工程 `MACOSX_DEPLOYMENT_TARGET = 26.0`，`Info.plist` 的 `LSMinimumSystemVersion` 设为 `26.0`。

### D4. UI 标题栏：原生

- macOS 使用系统原生标题栏与 traffic lights（`TitleBarStyle.normal`），不再隐藏原生标题栏；
- 调整 `app/lib/main.dart`：macOS 下不隐藏标题栏、允许原生窗口控制行为（按需调整可缩放性）；
- 调整 `app/lib/widgets/app_header_bar.dart`：macOS 下隐藏自绘的最小化/关闭按钮，保留应用 logo/标题与设置入口，并预留原生 traffic lights 的左侧空间或让原生标题栏承载窗口控制；
- 确保拖拽、全屏/缩放、关闭守卫（`window_close_guard.dart`）在原生标题栏模式下行为正常。

---

## 分阶段实施

### Phase 0：决策与环境准备

- [x] 拍板 D1–D4，并记录在本文件（D1=osascript、D2=diskutil + raw、D3=Universal/关闭 Sandbox/仅 ad-hoc、D4=原生标题栏）；
- [ ] 确认 macOS 开发机/Xcode/Flutter/CocoaPods/Rust 版本要求；
- [ ] 准备 macOS 测试机（建议同时覆盖 arm64 与 x86_64）、测试用 USB 设备、可刷写开发板（Rockchip / Fastboot 设备）。

### Phase 1：Rust CLI/helper 基础打通（编译、提权、IPC、配置）

目标：macOS 上 `cargo build -p cli -p sidecar` 成功；CLI 基础命令（`devices`、`images`、`manifest`、`cache`）可运行；能通过 osascript 启动 helper 完成握手、peer 校验与优雅退出。

1. 环境与基础检查：
   - macOS 上安装 Rust 交叉目标：`rustup target add aarch64-apple-darwin x86_64-apple-darwin`；
   - 确认 `cargo build -p cli -p sidecar` 与 `cargo test --workspace` 通过（`crates/cli` 的 `restore_sigpipe` 已有 `#[cfg(unix)]`，macOS 可用）；
   - 确认 `crates/shared/src/config.rs` 使用 `directories::ProjectDirs` 在 macOS 下的目录（`~/Library/Application Support/...`、`~/Library/Caches/...`）符合预期，且 CLI 与后续 GUI 一致；
   - 检查 `crates/shared/src/fsx/sibling.rs`、`archive`、`fetch`/`download` 在 macOS 上的临时文件、权限与路径行为；
   - 运行 `deepin-ports-installer-cli devices`、`images`、`manifest`、`cache` 做基础 smoke test。
2. 实现 `crates/shared/src/sidecar/platform/macos.rs`（按 D1 使用 `osascript`）：
   - 替换 `spawn()` 的 `todo!()`；
   - 构造安全的 shell 引用（避免路径/参数注入，处理空格与特殊字符）；
   - 运行 `osascript -e 'do shell script "..." with administrator privileges'`，把 `--socket <name>` 传入 helper；
   - 处理 stderr、失败退出码、用户取消授权；
   - `Process` 保存子进程句柄用于 `wait_graceful` / `wait_exit` / `Drop`；
   - helper 路径安全：首次提权时复制到 root 所有目录（如 `/Library/PrivilegedHelperTools/`）或提权前校验内容哈希，避免可写目录替换；
   - `SYSTEM_HELPER_PATHS` 给出 `/Library/PrivilegedHelperTools` 与构建产物同目录候选路径；
   - `ExpectedPeer`/`SUPPORTED` 与真实提权后 euid 保持一致（helper 以 root 运行）。
3. 修正 helper peer 校验：
   - `crates/sidecar/src/peer/unix.rs` 当前只认 `PKEXEC_UID`；macOS 无该环境变量；
   - 方案：
     - 由客户端在启动 helper 时通过参数/环境变量传递原 uid（并校验当前 uid 合法性），或
     - 校验 socket 对端 euid 与 helper 记录的客户端 uid 一致（注意 macOS `PeerCreds::pid()` 为 `None`，不要依赖 pid）；
   - 增加 macOS 单元测试与 `#[cfg]` 分支，保留 Linux/Windows 现有行为。
4. IPC 细节：
   - 确认 `interprocess::GenericNamespaced` 在 macOS 映射为 `/tmp/<name>` UDS；
   - 验证 socket 路径长度（UDS 约 104 字节）与 `unique_socket_name()` 生成名在限制内；
   - 确认 socket 文件权限、root helper 连接用户 socket、drop/退出时清理；
   - 注意 `ipc.rs` 中 `close_immediately()` 仅处理 Windows 分支，macOS 走默认即可，但需确认 `Drop` 顺序（`conn` 先关闭再回收 process）。
5. 验证：
   - `cargo test -p shared -p sidecar`；
   - 手动启动最小 client/server 测试（复用 `shared::sidecar::Client::launch` 与 mock）验证提权弹窗、握手、用户取消授权、helper 异常退出、取消。

### Phase 2：CLI 块设备枚举与写入

目标：`deepin-ports-installer-cli targets` 能列出可刷写 USB/SD 盘（排除系统盘与虚拟盘）；`deepin-ports-installer-cli flash` 能对真实 U 盘完成写入。

1. 扩展 `crates/shared/src/targets.rs`：
   - 为 `Enumerator` 增加 macOS 枚举值（`MacosDiskutil`，serde 名对齐 `lsblk:json` 风格，如 `diskutil:plist`）；
   - 更新 `Target::kind()` 匹配；
   - 检查 CLI `render.rs` 对枚举/描述/挂载点的展示与测试。
2. 实现 `crates/shared/src/targets/block_device.rs` 的 macOS 分支：
   - 新建 `crates/shared/src/targets/block_device/macos.rs`；
   - 通过 `diskutil list -plist` / `diskutil info -plist`（按 D2）获取：
     - 整盘设备路径（`/dev/diskN`）、卷名/描述、容量；
     - `Internal`/`Removable`/`Virtual`/`Whole` 等标志；
     - 总线类型（USB / SATA / NVMe / PCI 等）与协议；
     - 分区表类型（GPT / MBR）与扇区大小；
     - 挂载点列表（每个卷的 `MountPoint` 与卷名）。
   - 过滤规则：
     - 仅保留整盘（`Whole == true`），排除 APFS 合成卷、虚拟盘、system/根卷；
     - `is_system`：包含 `/` 或其底层整盘为系统盘；
     - `is_removable`：USB/可移除介质；
     - `is_virtual`：disk image / 虚拟盘；
     - `mountpoints` 转换到 `Mountpoint`；
   - 错误类型复用/新增 `Error::Command` / `Error::CommandFailed` / 新解析错误；
   - 补充解析层单元测试（喂入固定 plist/结构样本）。
3. 实现 `crates/sidecar/src/driver/block/macos.rs`（按 D2）：
   - 识别 `/dev/diskN` 或 `/dev/rdiskN`（普通文件路径继续支持，用于测试与镜像文件写入）；
   - 普通用户态枚举输出 `/dev/diskN` 作为逻辑 id，sidecar 写盘时映射到 `/dev/rdiskN`（普通文件路径保持不变）；
   - 块设备打开前：
     - 通过 `diskutil unmountDisk` 卸载该整盘全部已挂载卷，带重试与清晰错误；
     - 必要时 `diskutil unmountDisk force`；
     - 以读写方式打开设备，确认独占策略（`O_EXCL`）；
   - `size_bytes`：通过 `diskutil info -plist` 或 ioctl（`DKIOCGETBLOCKCOUNT`/`DKIOCGETBLOCKSIZE`）获取容量；
   - `with_io`：对需要对齐的写路径复用/移植 `SectorAlignedDisk` 逻辑，处理 512/4096 扇区；
   - `finish`：`sync_all` / `F_FULLFSYNC`，释放设备；按 D2 决定是否重新挂载/弹出或通知分区表变化；
   - `Guard` 记录是否为真实块设备以及是否需要在 Drop 时清理；
   - 补充单元测试（普通文件路径）与 macOS 条件编译测试。
4. 与刷写计划/安全校验对接：
   - 确认 `FlashPlan.target` 路径校验逻辑（参考 P0 审计报告中的目标重校验建议）对 `/dev/diskN` 生效；
   - 确认 `crates/shared/src/flash/plan.rs`、`crates/bridge/src/flash.rs`（后续 GUI 使用）与 sidecar 两侧接受的 block target 形式一致（枚举出的 `/dev/diskN` 与 D2 决定的 `/dev/rdiskN` 映射点）。
5. CLI 验证：
   - `cargo test --workspace`（在 macOS 与 Linux 均跑）；
   - 插入 U 盘后运行 `deepin-ports-installer-cli targets --format json`，确认 USB 盘出现、系统盘与虚拟盘不出现；
   - 用本地镜像对真实 U 盘执行 `deepin-ports-installer-cli flash`（覆盖 `dd-whole` 与 GPT 分区方式），验证写入后重新插入可被系统识别；
   - 验证卸载已挂载 U 盘、写入中途拔盘错误、目标为系统盘时被拒绝。

### Phase 3：CLI USB Fastboot / RockUSB 验证与修补

目标：macOS 上 CLI 能识别并刷写 fastboot / RockUSB 设备。

1. 验证 `crates/shared/src/targets/usb.rs`：
   - nusb 0.2.9 的 `macos_iokit` 后端能否在 CLI 进程（非 root）正确枚举 fastboot / Rockchip 设备；
   - `target_paths()` 非 Linux 分支的 `usb:<bus>-<port_chain>` 与 `usb::matches()`；
   - `usb::same_port()` 在 macOS 的 `bus_id`/`port_chain` 语义下是否稳定（尤其 fastboot reboot 后、MaskROM→Loader 切换后）；
   - 若 macOS 的 `port_chain` 为空或 `bus_id` 不稳定，需要为 macOS 提供稳定匹配键（如序列号或 device registry id，若 `nusb` 暴露）。
2. 验证 `crates/sidecar/src/driver/fastboot.rs`、`crates/sidecar/src/driver/rk/unix.rs`：
   - rockusb/fastboot 的 nusb 打开路径在 macOS root helper 中是否需要额外权限/entitlement；
   - 补充 `#[cfg(target_os = "macos")]` 的单测（至少对 `target_paths` / `matches` / `same_port` 做可测抽象）。
3. CLI 验证：
   - `deepin-ports-installer-cli targets --format json` 能列出连接的 Fastboot / RockUSB 设备；
   - 对可刷写开发板执行一次 Fastboot 或 RockUSB 刷写 smoke test（至少验证设备打开、分区读取/写入握手不报错）；
   - 记录 macOS 下 USB 设备权限与驱动要求（无需额外驱动，但可能需要系统扩展/权限说明），供后续 README 使用。

### Phase 4：Flutter macOS 工程与 Rust 桥接

目标：`flutter build macos` 成功生成 `.app`，能加载 `libbridge.dylib` 与 sidecar helper，并能通过桥接调用已完成的后端（扫描目标、刷写）。

1. 生成 `app/macos/` Flutter 桌面工程：
   - `Runner.xcodeproj`、`Runner.xcworkspace`、`Podfile`
   - `Runner/Info.plist`（`LSMinimumSystemVersion = 26.0`、bundle id `org.deepin.ports.deepin_ports_installer` 风格）
   - `Runner.entitlements` / `DebugProfile.entitlements` / `Release.entitlements`：关闭 App Sandbox（移除或设置 `com.apple.security.app-sandbox = false`）
   - `AppDelegate.swift`、`MainFlutterWindow.swift`
   - `Assets.xcassets/AppIcon.appiconset`（准备 macOS 图标尺寸）
   - 更新 `app/.metadata` 增加 `macos` 平台记录
2. Rust bridge / sidecar 构建与打包：
   - 新增 macOS 构建脚本（Xcode Build Phase 或 `app/macos/rust_bridge.sh`），逻辑对齐：
     - `app/linux/rust_bridge.cmake`
     - `app/windows/rust_bridge.cmake`
   - 调用 `cargo build --manifest-path ../../Cargo.toml -p bridge -p sidecar`（debug/release 对应配置）；
   - 支持 `SKIP_RUST_BUILD=1` 复用目标目录产物；
   - 将 `target/<profile>/libbridge.dylib` 与 `target/<profile>/deepin-ports-installer-helper` 复制到 `.app/Contents/MacOS/`（或 frameworks 目录）并设置可执行权限；
   - Release 构建同时编译 `aarch64-apple-darwin` 与 `x86_64-apple-darwin`，使用 `lipo -create` 生成 universal 的 `libbridge.dylib` 与 helper；
   - 确认 `cargo build -p bridge` 在 macOS 上产出的 cdylib 名称确为 `libbridge.dylib`（`crates/bridge/Cargo.toml` `crate-type = ["cdylib", "rlib"]`），并确认 flutter_rust_bridge 默认加载路径；
   - Xcode Release 配置确认 `ARCHS = arm64 x86_64`、`ONLY_ACTIVE_ARCH = NO`，`MACOSX_DEPLOYMENT_TARGET = 26.0`。
3. 修改 `app/lib/rust/rust_bridge.dart`：
   - 将 `Platform.isLinux || Platform.isWindows` 扩展为包含 `Platform.isMacOS`；
   - `libName` 增加 macOS `libbridge.dylib`；
   - 增加 mac candidate 路径：`$exeDir$sep$libName`、bundle 内实际路径以及 `target/debug|release`；
   - 单元测试或文档中补充 dylib 路径说明。
4. 验证：
   - `cd app && flutter build macos --debug`；
   - 启动 `.app` 能完成 `ensureRustBridgeInitialized()`，日志无 dylib 加载错误；
   - 在 GUI 中先走通目标列表展示（应能看到 Phase 2 已打通的 macOS 目标枚举结果）；
   - `file target/debug/libbridge.dylib` 为 Mach-O，helper 可执行。

### Phase 5：Flutter UI 与桌面行为适配

目标：窗口、标题栏、文件选择器、权限与刷写流程在 macOS 上行为正常。

1. 窗口配置（按 D4 使用原生标题栏）：
   - 调整 `app/lib/main.dart`：macOS 下使用 `TitleBarStyle.normal`，交由系统绘制原生标题栏与 traffic lights；窗口尺寸/居中与可缩放性按 macOS 习惯调整；
   - 调整 `app/lib/widgets/app_header_bar.dart`：macOS 下隐藏自绘的最小化/关闭按钮，保留应用 logo/标题与设置入口，确保不与原生 traffic lights 重叠；
   - 确认拖拽、全屏/缩放、关闭守卫（`window_close_guard.dart`）在原生标题栏下行为正常。
2. 权限/工程配置复核：
   - 确认 `Info.plist` / `Runner.entitlements` 中 App Sandbox 已关闭、`LSMinimumSystemVersion = 26.0`；
   - `file_picker` 在 macOS 沙箱关闭后的行为，确认目录选择返回的 `file://` URI 已由 `file_picker_provider.dart` 正确处理；
   - `about_pane.dart` 的 macOS `open` 已实现，仅需实测。
3. 窗口关闭守卫与刷写流程：
   - 参考 `app/lib/features/home/widgets/window_close_guard.dart`、`mounted_target_dialog.dart`，确认 macOS 关闭窗口/最小化/全屏与刷写中的交互一致。
4. 自动化测试：
   - `cd app && flutter analyze && flutter test`；
   - 现有 widget tests 不受影响；补充平台相关路径查找的单测（`rust_bridge.dart` 若抽函数）。

### Phase 6：打包、CI 与文档

目标：产出可分发的 macOS `.app`/`.dmg`/`.pkg`，并纳入 CI。

1. 打包脚本 `packaging/macos/`：
   - 构建 `.app`（调用 `flutter build macos --release`，复用 `SKIP_RUST_BUILD=1` 产物）；
   - 校验 bundle 内包含 universal 的 `libbridge.dylib`、helper 可执行文件与 `flutter_assets`；
   - 生成 `.dmg`（拖拽安装到 `/Applications`）或 `.pkg`（可安装 root 所有的 helper 到 `/Library/PrivilegedHelperTools/`，解决可写 helper 风险）；
   - 本地构建使用 ad-hoc 签名（`codesign -s -`）；不做 Developer ID 签名与公证；
   - 可选：同时打包 macOS CLI tar.gz（`deepin-ports-installer-cli` + `deepin-ports-installer-helper`）；
   - helper 可执行权限、bundle id、Info.plist 检查。
2. GitHub Actions：
   - 新增 `.github/workflows/macos.yml`（`macos-latest`），包含：
     - 安装依赖/Flutter/Rust 与交叉编译目标（`rustup target add aarch64-apple-darwin x86_64-apple-darwin`），复用 `.github/actions/setup`；
     - codegen（`.github/actions/codegen`）；
     - `cargo clippy --workspace --all-targets -- -D warnings`、`cargo test --workspace`；
     - `flutter analyze`、`flutter test`；
     - 构建双架构 Rust 产物并 `lipo` 合并，`flutter build macos --release`；
     - 打包（ad-hoc 签名，无公证）、上传 artifact；
   - 在 `.github/workflows/ci.yml` 中新增 `macos` job 调用 `macos.yml`；
   - 检查 `setup/action.yml` 在 macOS 上的缓存键与工具安装行为。
3. 开发环境与文档：
   - `docs/development.md` 增加 macOS 环境要求、`flutter build macos`、ad-hoc 签名/本地运行说明；
   - `flake.nix`：补充 macOS devShell（或至少保证 `.#rust` 可用并注明 macOS GUI 依赖由 Xcode 提供）；
   - `README.md` 更新支持平台说明与 macOS 使用注意事项（首次授权、磁盘工具、Gatekeeper、系统盘保护等）；
   - `.gitignore` 检查是否需要忽略 `app/macos/Pods/`、`xcuserdata/`、DerivedData。

### Phase 7：验证与回归

- [ ] Linux 与 Windows 构建/测试不回归：`cargo clippy/test --workspace`、Flutter analyze/test 在现有 CI 工作流通过；
- [ ] macOS CLI 完整矩阵：
  - `devices`、`images`、`manifest`、`cache`、`targets` 正常输出；
  - 目标扫描（内置系统盘/虚拟盘/普通 USB/已挂载 USB）；
  - `flash` 写入普通文件目标与真实 USB；
  - GPT 分区方式（`dd-boot-root` / `dd-efi-root` / `dd-root` 等）在真实 USB 上验证；
  - Fastboot 与 RockUSB 设备识别与刷写（至少 smoke test）；
  - 提权取消、授权失败、helper 异常退出、刷写取消；
  - 刷写中拔盘错误提示；
- [ ] macOS GUI 完整矩阵：
  - 启动、dylib/helper 加载、目标列表展示、文件选择器、缓存设置页、原生标题栏/窗口控制正常；
  - GUI 端刷写真实 USB 一次；
- [ ] 打包产物验证：
  - 拖入 `/Applications` 后可启动、helper 可提权执行、卸载无残留（若安装 privileged helper）；
  - universal 二进制检查（`lipo -archs` 含 `arm64` 与 `x86_64`）；
  - Gatekeeper 提示与 `xattr -dr com.apple.quarantine` 绕过流程可用。

---

## 风险与注意事项

1. **提权安全**：osascript 拼接命令必须严格转义参数；helper 路径与 socket 名称不可由低权限用户替换（避免重演 Linux AppImage P0-4 的本地提权问题）。优先通过 `.pkg` 安装或首次提权时复制 helper 到 root 所有目录，或提权前校验 helper 哈希。
2. **磁盘仲裁与自动挂载**：macOS 可能在写入过程中自动挂载/占用目标盘，卸载后需确认不会被 DiskArbitration 重新挂载。
3. **TCC/Privacy 权限**：访问可移除卷、USB 设备可能触发系统隐私提示；打包需明确 Info.plist/entitlement 配置与用户指引。
4. **APFS 合成卷**：`/dev/disk3` 等可能是合成卷，枚举与写入必须过滤，避免误刷系统盘。
5. **Gatekeeper 与运行体验**：ad-hoc 签名且未公证的构建在其他机器上下载后会被 Gatekeeper 拦截，用户需右键“打开”或 `xattr -dr com.apple.quarantine`；`libbridge.dylib` 需被正确加载。
6. **UDS 路径长度**：`interprocess` 在 macOS 使用 `/tmp/<name>`，后续若更改 socket 命名需保持总长度在 104 字节内。
7. **PeerCreds 平台差异**：macOS 基于 `xucred`，无 pid 可用；校验逻辑不要依赖 pid。
8. **nusb 行为差异**：macOS IOKit 的 `bus_id`/`port_chain` 与 Linux 不同，重连匹配需实测，必要时改为基于序列号/registry id。

---

## 里程碑

| 里程碑 | 内容 | 完成标准 |
| --- | --- | --- |
| M1 | Phase 0 + Phase 1 | CLI/helper 在 macOS 编译运行；基础命令可用；osascript 提权握手与 peer 校验通过 |
| M2 | Phase 2 | `cli targets` 能列出 USB 盘，CLI 能完成真实 U 盘刷写（含 GPT 分区方式） |
| M3 | Phase 3 | CLI 能识别并 smoke test 刷写 Fastboot/RockUSB 设备，CLI 链路完整 |
| M4 | Phase 4 + Phase 5 | `.app` 能构建并加载 `libbridge.dylib`；GUI 目标列表/文件选择/原生标题栏/刷写流程可用 |
| M5 | Phase 6 + Phase 7 | 打包/CI/文档落地，CLI 与 GUI 验证矩阵通过，PR 合并 |
