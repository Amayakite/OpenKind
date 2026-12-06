<img src="Assets/AppIcon.png" width="96" alt="OpenKind 图标">

# OpenKind

[English](README.en.md) · [更新日志](CHANGELOG.md)

一个原生的 macOS 默认应用管理工具。看清每种文件、每种链接由哪个应用打开，批量更改，随时撤销。

## 功能

- **文件类型**：按分类浏览常见扩展名，搜索扩展名、类型或应用；按“未设置 / 系统未登记 / 自定义”筛选；多选后一次更改默认应用。
- **检查器**：显示系统类型标识、共享同一系统类型的扩展名，以及 macOS 列出的全部打开方式，一键设为默认。
- **应用**：每个应用默认打开的类型和链接，以及“可以打开但不是默认”的类型；用“关联文件类型…”为一个应用批量勾选类型。
- **解除关联**：把某个应用默认打开的全部类型和链接一次交给其他应用。每项都有推荐的替代应用，也可以统一改为你自己的应用。
- **应用指南**：按用途介绍常用 Mac 应用适合打开什么文件，附选择建议；已安装的应用可一键设为推荐类型的默认应用。
- **拖放**：把文件拖进窗口即可为这种文件选择打开方式；拖入应用会加入应用列表。
- **链接协议**：`mailto:`、`http:`、`https:`、`ssh:`、`ftp:`、`tel:`、`facetime:` 等，也可以添加自定义协议。
- **变更记录与撤销**：每次更改都记下原来的应用；逐项或整批撤销。之后在别处又改过的项目会被跳过并说明原因。
- **备份与恢复**：导出为 JSON；导入时先列出差异，确认后再恢复。应用换了位置或在另一台 Mac 上，按 bundle identifier 找回。
- **应用内更新**：每天最多检查一次 GitHub 正式版本；下载后校验 SHA-256，由安装程序替换并重新打开 OpenKind。
- 回到 OpenKind 时自动读取在访达“显示简介”中作出的更改。
- **设置**：外观（跟随系统 / 浅色 / 深色）、语言（简体中文 / English，可立即重新打开生效）、启动页面、应用查找位置、测试版更新等。

### 快捷键

| 操作 | 快捷键 |
| --- | --- |
| 更改所选项目的默认应用 | ⌘E |
| 解除应用的默认关联 | ⌥⌘E |
| 撤销上次更改 | ⌥⌘Z |
| 添加文件类型 / 链接协议 / 应用 | ⌘N / ⇧⌘N / ⌥⌘N |
| 导入 / 导出备份 | ⌘O / ⇧⌘E |
| 重新读取 | ⌘R |
| 文件类型 / 应用 / 链接协议 / 应用指南 / 变更记录 | ⌘1 / ⌘2 / ⌘3 / ⌘4 / ⌘5 |
| 显示或隐藏检查器 | ⌃⌘I |
| 设置 | ⌘, |

在表格中双击一行也会打开应用选择器；右键可以在访达中显示应用、拷贝扩展名或移除自定义项目。

## 下载与安装

从 [GitHub Releases](https://github.com/Amayakite/OpenKind/releases) 下载 `OpenKind-vX.Y.Z-macOS-universal.dmg`，打开后双击“Install OpenKind”。安装程序会退出正在运行的旧版本、替换后重新打开。也可以下载 ZIP，把其中的 OpenKind.app 拖进“应用程序”。

- 要求 macOS 14 或更高版本，Apple 芯片与 Intel 通用。
- 应用使用临时签名，尚未经过 Apple 公证；首次打开如被拦截，请在访达中右键选择“打开”。
- 从 0.7.0 起，之后的版本可以在 OpenKind 中“检查更新…”直接安装。

## 须知

- 文件类型列表由内置常见扩展名和你添加的扩展名组成，**不是系统全部类型的清单**。应用页扫描常见的“应用程序”目录，加上已有默认关联和手动添加的应用，不会扫描整个磁盘。
- 多个扩展名可能共享同一个系统类型（如 `.jpg` 和 `.jpeg`），更改其中一个会一起改变，OpenKind 会提前提示并在记录中注明。
- macOS 无法“清除”默认应用，所以把原本未设置的类型设为某个应用后，这一项不能撤销；“解除关联”也是把类型交给另一个应用，而不是清空。
- 更改 `http` 或 `https` 时，macOS 会请你确认默认浏览器；拒绝后 OpenKind 会显示未完成。
- 应用能否真正打开某种文件取决于应用本身。选择 macOS 没有列出的应用时，OpenKind 会提醒你。
- 应用指南是一份精选清单，不代表推荐购买；价格和功能以各应用官网为准。

## 隐私

OpenKind 通过 `NSWorkspace` 和 `UTType` 读取、修改当前用户的默认应用，每次修改后重新读取确认。自定义类型、手动添加的应用和设置保存在本机偏好设置中；变更记录保存在 `~/Library/Application Support/OpenKind/history.json`。唯一的联网请求是检查更新（访问 GitHub API，可在设置中关闭），不会上传任何数据。

为保留早期版本的设置，bundle identifier 仍为 `local.default-app-manager`。

## 构建

需要 macOS 14 以及带 Swift 的 Xcode 或 Command Line Tools。

```sh
swift run OpenKindChecks        # 核心逻辑检查
./scripts/build-app.sh          # 构建 build/OpenKind.app 和 build/Install OpenKind.app
open build/OpenKind.app
```

通用版本、打包和发布见 [docs/RELEASING.md](docs/RELEASING.md)；设计说明见 [docs/REDESIGN-0.7.md](docs/REDESIGN-0.7.md)。

## 项目结构

- `Sources/OpenKindCore`：扩展名与协议目录、变更记录与撤销判断、备份与恢复计划、发布信息解析。不依赖界面，可单独检查。
- `Sources/OpenKindApp`：SwiftUI 界面（`Views/`）、数据模型与 Launch Services 读写（`Model/`）、更新（`Update/`）。
- `Sources/OpenKindInstaller`：“Install OpenKind”安装程序。
- `Sources/OpenKindChecks`：无需 Xcode 测试框架的核心逻辑检查。
- `scripts/`：构建、打包和图标生成；`.github/workflows/`：CI 与发布。

## 许可

仓库公开用于查看与维护，目前尚未选择开源许可证。未经版权人许可，公开仓库本身不等于授予复制、修改或再分发的许可。
