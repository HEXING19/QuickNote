# QuickNote

原生 macOS 随手记录工具。一张随时续写的草稿纸，支持自动保存、图片、撕纸留档和本机备份。

## 构建与安装

当前工程版本为 1.1.0。运行 `./scripts/build-app.sh` 生成应用，或运行 `./scripts/package-release.sh` 生成 Universal DMG、ZIP 和 SHA256SUMS.txt。发布后的安装包会放在 [GitHub Releases](https://github.com/HEXING19/QuickNote/releases/latest)。

支持 macOS 13 及以上。Universal 2 包含 Apple Silicon 与 Intel。当前使用 ad-hoc 签名，未经过 Apple 开发者证书签名与公证，首次打开可能受到 macOS 安全检查限制。

## 使用

首次启动打开单张草稿纸。右侧折角纸条可上下拖动，悬停预览，点击进入编辑。设置中心可将纸条和草稿纸吸附到屏幕左侧或右侧。可用全局快捷键或菜单栏打开、收起 QuickNote。

- 输入自动保存。右上角可临时置顶，Esc 或点击关闭按钮收起；关闭时置顶自动复位。
- 纸面提供素白棉纸和淡雅横线两种底纹，以及落笔墨润、细痕和纸笔声音设置。中文输入法组词期间保留系统组合输入体验。
- 回车可续写 `1、`、`1.`、`- ` 和 `• ` 列表，点击行首可标记已完成项。
- 截图或复制文件后按 `⌘V` 插入图片。设置可选紧凑缩略或适中预览。点击图片打开独立查看窗口，可缩放、切换图片、复制或存储原图。纯文本导出按原位置写入 `[图片]`。
- 点击「撕纸换新」可将当前纸张封存到「撕纸留档」。留档支持预览、复制、删除和放回。放回前会保留当前纸张。
- 菜单栏提供设置、检查更新和退出。设置中心分为通用、纸面与交互、数据与备份、关于。
- 编辑器支持撤销、重做、全选和系统中文输入。按 Command + 加号放大字体，Command + 减号缩小字体。有选区时调整选中文字，否则调整整篇笔记。

## 数据保护

默认数据目录：`~/Library/Application Support/QuickNote/`。

- `scratchpad.json`：带 SHA-256 校验的主文件，原子写入并同步。
- `previous.json`：上次成功内容，主文件异常时用于恢复。
- `Backups/`：自动快照，留档列表同时显示历次快照。
- `Tears/`：撕纸留档的完整草稿快照，不受自动快照保留数量影响。
- `Images/`：保存原始图片。备份引用此目录，迁移时请复制整个 QuickNote 数据目录。删除图片不会立即清理原文件，以便撤销或恢复。
- 无法读取的主文件会复制为 `unreadable-*.json` 保留；没有可恢复内容时，应用会阻止覆盖。
- 保存失败时保留内存文字并自动重试，阻止正常收起与退出；仍可导出纯文本。

纯文本导出以 `[图片]` 代替图片，不包含原图。可用 Time Machine 备份完整数据目录。

## 构建与测试

需要 macOS 13+ 与 Swift 6 / Xcode。

```sh
swift test
./scripts/build-app.sh
open dist/QuickNote.app
```

构建脚本输出 Universal 2 App（arm64 + x86_64），以 ad-hoc 方式签名。运行 `./scripts/package-release.sh` 可在 `dist/release/` 生成 DMG、ZIP 和 SHA256SUMS.txt。

隔离交互检查示例：

```sh
dist/QuickNote.app/Contents/MacOS/QuickNote --data-dir /tmp/quicknote-paper-check --paper-preview
```

此模式使用独立草稿和偏好设置，输出界面截图与交互检查结果。它不能替代实际设备上的多屏、全屏空间、登录启动和中文输入法检查。

## 在线更新

菜单栏和「设置 → 关于」提供「检查更新」。正常启动后自动检查正式 Release。更新窗口支持预览发布内容、稍后提醒或跳过当前版本。确认后下载并校验 GitHub 发布提供的 SHA-256，再验证包内应用标识、版本和签名。

发布标签可使用 `v1.2.3` 或 `1.2.3`。更新包需命名为 `QuickNote-1.2.3-universal.zip`，内部包含版本一致的 `QuickNote.app`。安装前会保存笔记，保存失败会阻止安装。当前为 ad-hoc 签名，不支持从磁盘映像或 App Translocation 位置直接更新。
