# P0 级缺陷审计报告

日期：2026-12-16  
范围：`app/`、`crates/bridge/`、`crates/shared/`、`crates/sidecar/`、`packaging/`

## 概述

本轮审计以“会造成数据破坏、刷错设备或本地提权”为标准，当前剩余 **2 个 P0 级问题**：

1. 刷写执行前不重新校验目标，设备路径复用时会刷错盘；
2. AppImage 将 root helper 放入用户可写临时目录，存在 TOCTOU 本地提权风险。

---

## 摘要

| ID | 级别 | 类型 | 位置 | 影响 |
| --- | --- | --- | --- | --- |
| P0-3 | P0 | 刷错设备 | bridge / plan / sidecar | 目标路径被内核复用时写入另一块盘；缺少类型/容量校验 |
| P0-4 | P0 | 本地提权 | AppImage 打包与 Linux 提权启动 | 用户可写路径的 helper 被替换后由 pkexec 以 root 执行 |

---

## P0-3：刷写执行前不重新校验目标，可能刷错物理设备

### 位置

- `crates/bridge/src/flash.rs:232-290`（`FlashJob::from_request`）
- `crates/shared/src/flash/plan.rs:48-60`（`PlanRequest::build`）
- `crates/sidecar/src/driver.rs:65-85`（按 `plan.via` 分发）
- `crates/sidecar/src/driver/block/unix.rs:19-25`（直接打开 `plan.target`）
- `app/lib/features/home/home_page.dart:72-87`
- `app/lib/core/state/flash_provider.dart:92-107`
- `crates/bridge/src/api/targets.rs:21-28`

### 原因

`FlashJob::from_request` 对目标只做非空检查：

```rust
if request.target.trim().is_empty() {
    return Err(...);
}
```

后续 `PlanRequest::build` 不校验 `target`：

- 不校验 `target` 是否与 `via.target_kind()` 匹配（block / fastboot / rockusb）；
- 不校验目标是否仍存在、是否仍是原设备；
- 不校验目标是否为系统盘/磁盘本身；
- 不校验 `dd-whole` / `iso-write` 的目标容量是否足够容纳镜像。

`TargetDeviceDto` 只有 `id/name/description/size_bytes/bus_type/kind`，没有序列号、`device_path` 或稳定设备指纹。Flutter 端直接使用对话框选择时缓存的 `target.id`，在点击“开始刷写”时不会重新扫描或比对设备身份。

### 可复现场景

1. 用户选择 `/dev/sdb`（U 盘 A），关闭目标选择对话框；
2. 拔掉 A，插入 U 盘 B（或设备重新枚举）；
3. Linux 内核将 `/dev/sdb` 重新分配给 B，但 UI 仍缓存 A 的名称和容量；
4. 点击“开始刷写”，旧字符串 `/dev/sdb` 被传给 root helper，sidecar 直接打开并覆盖 B。

此外，后端也没有校验 `via` 与目标类型的一致性：从 API/CLI 传入不匹配的组合时，block 驱动甚至可能尝试把 USB 设备节点或普通文件当作目标打开并写入。

### 修复建议

1. 刷写前重新枚举目标，并校验设备身份（`device_path`、序列号、容量、`is_system`、`is_flashable`）；
2. 在 bridge 和 root sidecar 两侧双重校验 `via.target_kind()` 与目标类型；
3. sidecar 只接受已知类型的合法目标（block 设备节点 / USB 设备），拒绝系统盘和已挂载/正在使用的盘；
4. 对 `dd-whole` / `iso-write` 增加镜像大小与目标容量预检，并暴露明确的容量不足错误。

---

## P0-4：AppImage 的 root helper 位于用户可写临时目录，存在本地提权风险

### 位置

- `packaging/linux/build-appimage.sh:121-135`
- `crates/shared/src/sidecar/client.rs:55-79`
- `crates/shared/src/sidecar/platform/linux.rs:85-109`
- `packaging/linux/org.deepin.ports.installer.policy`

### 原因

AppImage 的 `AppRun` 会：

```sh
STAGED_HELPER="$(mktemp "${STAGE_BASE}/deepin-ports-installer-sidecar-XXXXXX")"
install -m 0755 \
  "${HERE}/usr/lib/deepin-ports-installer/deepin-ports-installer-helper" \
  "$STAGED_HELPER"
export DEEPIN_PORTS_INSTALLER_HELPER="$STAGED_HELPER"
```

随后客户端无条件优先采用该环境变量路径（`default_helper_path`），并且 `platform/linux.rs` 只检查路径存在，就将其作为 `pkexec` 的执行目标。

### 攻击路径（TOCTOU）

1. 用户启动 AppImage，AppRun 把 helper 复制到 `/tmp` 或 `/run/user/$UID`，文件归普通用户所有且可写；
2. 客户端执行 `pkexec <staged-helper>`，用户在弹窗中输入管理员密码；
3. 同 UID 的恶意进程可通过 `/proc/<pid>/environ`、命令行或 `/tmp` 轮询发现临时路径；
4. 在认证完成前用恶意二进制替换该文件；
5. `pkexec` 认证成功后执行被替换的文件，恶意代码获得 root 权限。

此外，polkit 策略文件的 `exec.path` 只匹配：

```
/usr/lib/deepin-ports-installer/deepin-ports-installer-helper
```

AppImage 的临时路径不匹配该策略，会走通用 pkexec 行为，进一步削弱了策略约束。

### 修复建议

1. 不要从用户可写目录通过 pkexec 执行 root helper；
2. AppImage 如需临时解包，应使用 root 拥有且不可被用户修改的固定路径/安装机制；
3. release 构建中移除 `DEEPIN_PORTS_INSTALLER_HELPER` 环境变量覆盖；
4. 在执行 pkexec 前校验 helper 的所有者、权限（不可用户写）和固定哈希。

---

## 非 P0 但有价值的后续项

- `crates/shared/src/targets/block_device/linux/pairs.rs`：`--pairs` 回退路径未请求 `SUBSYSTEMS/TRAN/VENDOR/MODEL/PHY-SEC/LOG-SEC`，且只读取单数 `MOUNTPOINT`，在新版 `lsblk` 输出 `MOUNTPOINTS` 时会丢失挂载点。
- `crates/shared/src/sidecar/platform/macos.rs:4, 39` 与 `crates/shared/src/targets/block_device.rs:12-14`：`SUPPORTED = true` 但实现为 `todo!()`，macOS 上会 panic（若平台不在发布范围内可忽略）。
- `crates/sidecar/src/driver/fastboot.rs`、`rk.rs` 的单个 USB 操作缺少超时；详见 `docs/reports/error-handling-audit.md` 的 Medium/Low 项。
- 归档内附带的校验清单无法防御服务端/传输层同时被篡改的情况（当前校验主要防止下载损坏而非恶意替换）。

---

## 优先修复顺序

1. **P0-3**：刷写前重扫与设备身份校验、类型/容量校验；
2. **P0-4**：AppImage helper 提权面与 release 环境变量覆盖。
