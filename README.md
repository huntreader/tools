<p align="center">
  <img src="Resources/AppIcon.png" width="128" height="128" alt="QuickNewFile Logo" />
</p>

<h1 align="center">QuickNewFile (macOS Finder 右键新建文档工具)</h1>

<p align="center">
  轻量、免费、纯原生的 macOS Finder 右键新建文档扩展，支持二级文档类型菜单、生成即重命名、自定义模板与极低内存占用。
</p>

---

## 核心功能

- **Finder 右键二级文档菜单**：在桌面或访达（Finder）任意目录空白处、文件夹/文件上右键，通过 **「新建文档 ▸」** 二级菜单一键生成文件：
  - **常用文档**：`.txt`、`.md`、`.docx`（标准 OpenXML Word 文档）、`.xlsx`（Excel 表格）、`.pptx`（PowerPoint 演示）、`.rtf`
  - **开发与配置**：`.js`、`.ts`、`.py`、`.json`、`.html`、`.css`、`.sh`（自动赋予 `0755` 可执行权限）、`.yml`
  - **自定义文件名**：支持任意文件名与后缀（含 `.env` 等点文件）
- **生成后立即重命名**：
  - **免权限即时重命名浮窗（默认）**：文件生成瞬间自动弹出聚焦输入框（仅选中文件名主体，安全锁定后缀），直接打字回车即可改名；
  - **Finder 原地重命名（可选）**：在菜单栏授予一次「辅助功能」权限后，可直接在 Finder / 桌面进入蓝色原地重命名框。
- **自定义模板热同步**：
  - 将自定义文件放入 `~/Library/Application Support/QuickNewFile/Templates/`，通过 `dispatch_source`（`DISPATCH_SOURCE_TYPE_VNODE`）与 `NSDistributedNotificationCenter` 事件驱动自动同步到右键菜单（放入 `template.<ext>` 可覆盖内置模板）。
- **极致轻量化与低内存**：
  - 纯 Objective-C + AppKit 原生编写，无 Electron / Chromium / WebView 依赖；
  - 二进制代码极小，常驻内存仅约 **20–25 MB**，空闲时 **0% CPU**。

## 开源参考与架构致谢

本项目基于苹果公开系统框架（`Cocoa`、`FinderSync`、`ApplicationServices`、`UniformTypeIdentifiers`）独立编写，并参考借鉴了 GitHub 上成熟开源项目的架构设计思路：

1. **[nikgrbn/finder-menu](https://github.com/nikgrbn/finder-menu)** (MIT License) — 沙盒 `FIFinderSync` 扩展与轻量后台宿主 App 通过自定义 URL Scheme 协同工作的架构模式。
2. **[mariusgm/newfile](https://github.com/mariusgm/newfile)** (MIT License) — 模板驱动生成与重名自动递增命名（如 `新建Word文档 2.docx`）。
3. **[weaiw/QuickRightMenu](https://github.com/weaiw/QuickRightMenu)** — Objective-C + AppKit 原生无依赖实现与办公/开发文件模板组织思路。
4. **[tjansn/NewFileCreator](https://github.com/tjansn/NewFileCreator)** — 一级菜单 + 二级类型子菜单交互体验。

## 构建与安装

本机只需 macOS Command Line Tools（无需安装完整的 Xcode.app）：

```bash
# 1. 编译并打包 QuickNewFile.app（含 FinderSync 扩展与图标）
./scripts/build.sh

# 2. 安装到 ~/Applications 并自动注册启用 Finder 扩展
./scripts/install.sh
```

> 如需排查或手动开启权限：请打开 **系统设置 -> 隐私与安全性 -> 扩展 -> 已添加的扩展**，确认勾选 **QuickNewFile 新建文档**。

## 许可证与合规声明

本项目所有代码、图标资源与模板均在本地独立编写/生成，未包含任何第三方闭源商业代码或受保护商标，采用 **[MIT License](LICENSE)** 开源。
