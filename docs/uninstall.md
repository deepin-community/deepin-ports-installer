# 卸载与数据清理

卸载或删除程序本体不会自动清理本地配置与镜像缓存。卸载前可先在应用 **设置** 中点击 **清理缓存**（或执行 `deepin-ports-installer-cli cache clear`），再按平台删除残留目录。

* **配置目录**：存放 `config.toml`（偏好与缓存路径）、`images.json` 和 `image-labels.json`。
* **缓存目录**：存放 `images/`（已下载和解压的镜像、`.part` 断点续传文件）。

## Linux

* **卸载程序**：`.deb` 包执行 `sudo apt purge deepin-ports-installer`；`AppImage` 直接删除文件。
* **残留路径**：
  * 配置：`~/.config/deepin-ports-installer`（或 `$XDG_CONFIG_HOME/deepin-ports-installer`）
  * 缓存：`~/.cache/deepin-ports-installer`（或 `$XDG_CACHE_HOME/deepin-ports-installer`）

```bash
rm -rf "${XDG_CONFIG_HOME:-$HOME/.config}/deepin-ports-installer" \
       "${XDG_CACHE_HOME:-$HOME/.cache}/deepin-ports-installer"
```

## Windows

* **卸载程序**：便携版直接删除解压目录即可（不写入注册表）。
* **残留路径**：
  * 配置：`%APPDATA%\deepin-community\deepin-ports-installer\config`
  * 缓存：`%LOCALAPPDATA%\deepin-community\deepin-ports-installer\cache`

```powershell
Remove-Item -Recurse -Force `
  "$env:APPDATA\deepin-community\deepin-ports-installer", `
  "$env:LOCALAPPDATA\deepin-community\deepin-ports-installer" `
  -ErrorAction SilentlyContinue
```

## macOS

* **卸载程序**：删除 `/Applications/deepin Ports Installer.app`（CLI 版直接删除解压目录）。
* **残留路径**：
  * 配置：`~/Library/Application Support/deepin-community.deepin-ports-installer`
  * 缓存：`~/Library/Caches/deepin-community.deepin-ports-installer`
  * 系统状态（如有）：`~/Library/Preferences/org.deepin.ports.deepin-ports-installer.plist`、`~/Library/Saved Application State/org.deepin.ports.deepin-ports-installer.savedState`

```bash
rm -rf "$HOME/Library/Application Support/deepin-community.deepin-ports-installer" \
       "$HOME/Library/Caches/deepin-community.deepin-ports-installer" \
       "$HOME/Library/Preferences/org.deepin.ports.deepin-ports-installer.plist" \
       "$HOME/Library/Saved Application State/org.deepin.ports.deepin-ports-installer.savedState"
```

## 补充

* **自定义缓存目录**：若修改过缓存路径（见 `config.toml`），请**仅删除该目录下的 `images` 子目录**，避免误删其他文件。
* **本地压缩包**：若刷写过本地 `.tar.*` 镜像包，同级目录下会留有同名解压文件夹，可按需删除。
