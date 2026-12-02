# Flutter GUI 迁移与项目结构重组报告

## 1. 背景与目标

本报告记录在 `next` 分支上将 `origin/legacy` 分支中的 Electron + SolidJS 图形界面（`gui/`）迁移至 Flutter（Material 3 / `material_ui`），并重新组织项目目录结构以便利后续接入 Rust 核心的过程与结果。

本次迁移的目标：
1. 在 `next` 分支基于当前 `main` 分支（`87361b5`）建立清晰的工程结构，保持现有 Rust 工作区与历史提交可平滑合并。
2. 使用 Flutter 3.50.1（`material_ui`）复刻 `legacy` 分支的界面风格与核心交互流程，暂不接入真实刷写/下载核心，保留可演示的 Mock 数据与占位反馈。
3. 更新根目录 `flake.nix`，补齐 Flutter Linux 桌面构建工具链、`window_manager` 原生依赖并按职责拆分 `devShell`。
4. 基于 `flutter_riverpod` 与 `core/` 抽象接口隔离 UI 与后端，为后续接入 `crates/shared` 与 `crates/sidecar` 提供无痛替换路径。

---

## 2. 项目结构重组

### 2.1 分支结构演进对比

| 分支 | 目录布局 | 说明 |
| --- | --- | --- |
| `origin/legacy` | `gui/`（Electron）+ `native/`（Rust Workspace） | 前后端各自独立目录与 `flake.nix`，Rust 位于子目录 `native/` |
| `main` | 根目录 Cargo Workspace（`crates/*`） | 删除了 Electron `gui/`，将 Rust 提升至仓库根目录 |
| `next` | 根目录 Cargo Workspace（`crates/*`）+ `app/`（Flutter）+ `doc/` | 保留根目录 Rust 工作区，新增 Flutter 桌面前端与文档目录 |

### 2.2 `next` 分支目录总览

```text
deepin-ports-installer/
├── Cargo.toml                         # Rust Workspace 根配置 (members = ["crates/*"])
├── Cargo.lock
├── flake.nix                          # 统一管理 Rust 与 Flutter 开发环境
├── flake.lock
├── .gitignore                         # 新增 app/ Flutter 构建与缓存忽略规则
├── crates/                            # Rust 核心工作区（后续可在此直接新增 crates/bridge）
│   ├── shared/                        # 目录索引、目标设备发现、下载、校验、解压、刷写编排
│   ├── sidecar/                       # 特权写盘/Fastboot/RockUSB 助手服务
│   ├── cli/                           # CLI 前端
│   └── manifest/                      # 镜像清单抓取工具
├── app/                               # Flutter Linux 桌面前端
│   ├── pubspec.yaml
│   ├── assets/logo.svg                # 提取自 origin/legacy:gui/src/app/assets/logo.svg
│   ├── linux/runner/my_application.cc # GTK3 RGBA visual、CSD 标题栏托管及 800x480 默认尺寸
│   ├── lib/
│   │   ├── main.dart                  # window_manager 窗口配置与 ProviderScope 入口
│   │   ├── app.dart                   # MaterialApp 装配
│   │   ├── theme/app_theme.dart       # 复刻 legacy 语义色板与 Material 3 主题
│   │   ├── widgets/
│   │   │   ├── app_header_bar.dart    # 32px 无边框标题栏（DragToMoveArea + 自绘最小化/关闭按钮）
│   │   │   └── app_dialog.dart        # 通用弹窗外壳（直角、1px 边框、柔和阴影、SnapshotWidget 过渡）
│   │   ├── core/                      # Rust 核心接入边界层
│   │   │   ├── models/                # 领域模型（device.dart / target.dart / flash_state.dart）
│   │   │   ├── repository/            # 抽象仓库接口与 Mock 实现
│   │   │   └── state/                 # Riverpod Providers 与 InstallerNotifier 状态管理
│   │   └── features/                  # 按功能模块组织页面与弹窗（弹窗外壳与内容分离）
│   │       ├── home/                  # 三步向导首页及虚线胶囊按钮
│   │       ├── device_identify/       # device_identify_dialog.dart + device_identify_content.dart
│   │       └── target_select/         # target_select_dialog.dart + target_select_content.dart
│   └── test/widget_test.dart          # 覆盖向导、弹窗筛选、标题栏控制及独立内容组件的测试
└── doc/
    └── flutter-migration-report.md    # 本报告
```

### 2.3 重组设计考量

1. **保留根目录 Cargo Workspace**：不将 `crates/*` 再次移入 `native/`，这样后续从 `main` 合并或变基到 `next` 时不会发生大规模路径冲突，`cargo` / `rust-analyzer` 也能直接在仓库根目录开箱即用。
2. **原生支持桥接 Crate 扩展**：`Cargo.toml` 使用 `members = ["crates/*"]`，日后引入 `crates/bridge`（如 `flutter_rust_bridge` 或 C ABI 封装）时会自动纳入工作区管理。
3. **单一环境入口与目录命名清晰**：前端目录命名为 `app/`，与 Rust 后端目录 `crates/` 及文档目录 `doc/` 并列；由根目录 `flake.nix` 统一提供 Rust 与 Flutter 工具链，并拆分 `devShells.rust` 与 `devShells.app`。

---

## 3. 界面复刻、窗口与状态架构

### 3.1 视觉规范映射（`legacy/gui/src/app/index.css` -> `app/lib/theme/app_theme.dart`）

通过自定义 `AppPalette`（继承 `ThemeExtension<AppPalette>`）完整保留了 `legacy` 中的语义颜色：
- 画布与表面色：`#FFFFFF`（`canvas`）、`#F9FAFB`（`surface`）、`#F3F4F6`（`surfaceHover`）、`#E5E7EB`（`surfaceActive`）
- 边框与分割线：`#E5E7EB`（`border`）、`#D1D5DB`（`borderStrong`）、`#9CA3AF`（`borderHover`）
- 文本阶梯：`#111827` -> `#1F2937` -> `#374151` -> `#4B5563` -> `#6B7280` -> `#9CA3AF`
- 主强调色与警告色：`#3B82F6`（`primary`）、`#EFF6FF`（`primarySoft`）、`#60A5FA`（`primaryBorder`）、`#F97316`（`warning`）

### 3.2 组件与页面对照

| Legacy 组件 | Flutter 实现 | 说明与适配细节 |
| --- | --- | --- |
| `main.ts` + `TitleBar.tsx`（`800x480` 固定无边框窗口） | `app/linux/runner/my_application.cc` + `app/lib/main.dart` + `AppHeaderBar` | 使用 `window_manager 0.7.2`（`nativeapi`）隐藏系统标题栏、锁定 `800x480` 不可缩放/不可最大化并居中显示；`AppHeaderBar` 通过 `DragToMoveArea` 支持窗口拖拽，并使用 `CustomPainter` 自绘最小化横线与关闭叉号按钮 |
| `Home.tsx`（三步水平向导） | `HomePage` + `DashedPillButton` | 复刻三列网格、横向连接线（`#E5E7EB`）、第一步（`Select device` 描边胶囊按钮 + `Select local file` 文本按钮）、第二步（虚线边框胶囊按钮 `Select target`）、第三步（蓝色实心 `Flash!` 胶囊按钮与橙色闪电图标） |
| `Dialog.tsx` | `AppDialog` + `showAppDialog` | 抽离通用弹窗外壳（直角、`1px` `#E5E7EB` 边框、`elevation: 8` 柔和阴影），保留 200ms 淡入淡出 + 缩放（`0.95 -> 1.0`）过渡动画，并在动画帧期间通过 `SnapshotWidget` 缓存单张光栅图以消除 Impeller 字形图集报错 |
| `DeviceIdentifyDialog.tsx` | `DeviceIdentifyDialog` + `DeviceIdentifyContent` | 拆分为弹窗包装与独立内容组件：`672x384` 双栏布局，左侧为垂直居中的搜索框、`All` / `RISC-V` / `ARM64` 标签栏及粘性 SoC 吸顶分组列表；右侧保留斜向矢量设备水印（`SvgPicture.string`）、设备详情与 `Confirm` 按钮 |
| 未完成弹窗占位 | `TargetSelectDialog` + `TargetSelectContent` + `SnackBar` | 同样采用外壳与内容分离，展示 Mock 可移动磁盘（`/dev/sdb`、`/dev/mmcblk0`）；点击 `Select local file` 或 `Flash!` 时通过 Material 3 `SnackBar` 明确提示当前处于未接核心的 UI 预览模式 |

### 3.3 状态管理与 Mock 数据同步

- 采用 `flutter_riverpod 3.5.0` 管理全局状态（`app/lib/core/state/installer_providers.dart`）：
  - `installerCoreProvider`：提供 `InstallerCore` 实例（当前默认为 `MockInstallerCore`）。
  - `deviceGroupsProvider` / `targetsProvider`：`FutureProvider` 异步读取设备分组与目标设备列表。
  - `installerStateProvider`：`NotifierProvider<InstallerNotifier, InstallerState>` 管理当前选中的镜像源、目标设备与刷写预览状态。
- `MockInstallerCore` 中的设备分组数据已对齐当前 `crates/shared/assets/devices.toml` 的全部 12 个分组（包含 `milkv-meles` 等条目）及 `platform`、`links`、`flash_via` 字段。

---

## 4. `flake.nix` 与构建环境调整

对根目录 [flake.nix](file:///home/leo/Code/project/deepin-ports-installer/flake.nix) 进行了以下更新：
- 在 `devShells.default` 中保留 Rust 工具链（`rustc`、`cargo`、`gcc`、`rustfmt`、`clippy`），并加入 `appPackages`。
- 新增 `devShells.rust` 与 `devShells.app`，便于单独调试 Rust 核心或 Flutter 应用。
- 针对 Dart `hooks_runner` 在运行原生构建钩子时过滤 `PKG_CONFIG_PATH`、`CFLAGS` 等环境变量的特性，在 `flake.nix` 中构造了内置 `gtk3`、`libx11`、`libxi` 搜索路径的 `flutterPkgConfig` 包装器，并将 `appDeps`（`gtk3`、`libx11`、`libxi`）加入 `appPackages`，确保 `window_manager` 底层的 `cnativeapi` C++ 原生构建钩子在 `nix develop` 下可正常编译链接（含 `wayland-client.h` 等私有传递依赖）。

**开发提示（代理环境变量）**：
- 执行 `flutter pub get` / `flutter pub add` 访问 `pub.dev` 时可设置 `https_proxy=http://192.168.31.227:36176`。
- 运行 `flutter test` 时，测试框架会连接本地回环地址 `127.0.0.1` 的资源服务；若环境中存在全局 `http_proxy` 且未配置 `no_proxy=127.0.0.1,localhost`，建议在执行 `flutter test` 时取消代理变量或设置 `no_proxy`。

---

## 5. 后续接入 Rust 核心的架构建议

当前 `app/lib/core/` 已围绕 `crates/shared` 的数据结构建立清晰边界，后续接入核心可按以下步骤推进：

1. **新增桥接 Crate（`crates/bridge`）**：
   - 在 `crates/bridge` 引入 `flutter_rust_bridge`（推荐 v2）或 C FFI，依赖 `shared = { path = "../shared", features = ["full"] }`。
   - 暴露以下接口给 Dart：
     - `list_device_groups()` -> 直接读取 `shared::catalog::DeviceIndex::embedded()` 与 `ImageIndex`。
     - `list_targets()` -> 调用 `shared::targets` 枚举真实块设备、Fastboot 及 RockUSB 目标。
     - `start_flash(source, target)` -> 串联 `shared::fetch`、`shared::checksum`、`shared::archive`、`shared::flash::FlashPlan` 与 `shared::sidecar_client`，并通过 Stream 推送进度与错误。
2. **实现 `RustInstallerCore`**：
   - 在 `app/lib/core/repository/` 新增 `RustInstallerCore implements InstallerCore`。
   - 将 `DeviceIdentifyContent` 补充在线镜像版本/日期选择（对应 `shared::catalog::images`），并将 `Select local file` 接入桌面文件选择器。
3. **通过 Riverpod Override 切换实现**：
   - 只需将 `installerCoreProvider`（或在 `ProviderScope(overrides: [...])` 中）从 `MockInstallerCore` 替换为 `RustInstallerCore`，UI 页面与弹窗内容组件无需大规模改动即可直接工作。

---

## 6. 验证结果

在 `nix develop` 环境下执行目录重命名后的全量静态检查、组件测试、Linux 桌面端构建与 Rust 工作区检查（详见下方实际运行记录）：

| 检查项 | 命令 | 结果 |
| --- | --- | --- |
| Flutter 静态分析 | `cd app && flutter analyze` | 通过（`No issues found!`） |
| Flutter Widget 测试 | `cd app && flutter test` | 通过（5/5 用例通过：首页向导、设备弹窗、目标选择与预览、标题栏控制、独立内容组件） |
| Linux 桌面端构建 | `cd app && flutter build linux --debug` | 通过（生成 `app/build/linux/x64/debug/bundle/deepin_ports_installer`） |
| Rust 工作区测试 | `cargo test --workspace` | 通过（共 115 项测试全部通过：`manifest` 10、`shared` 92 + 1 doc-test、`sidecar` 12，0 失败） |
