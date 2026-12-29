<div align="center">

# EggplantMarkdown

一款面向手机、平板与桌面的只读 Markdown 阅读器，默认深色沉浸排版，支持本地文档与 GitHub 仓库直读。现有 Android、macOS 和 Windows 桌面预览版。

![EggplantMarkdown macOS 阅读器与 Android 首页实机截图](docs/images/app-preview.webp)

</div>

## 特性

- **本地与 GitHub 直读**：打开本地文件夹或单篇文档，也可以粘贴 GitHub 链接浏览仓库。公开仓库免登录；私有仓库填写一次只读 Token（Contents: Read-only）即可安全保存。
- **VS Code 级排版与高亮**：复刻 VS Code 原生 Markdown 预览（Dark Purple）深色主题与代码高亮，同时提供浅色纸墨外观可选。
- **专为多章教程优化**：自动合并仅含 `README.md` 的目录、隐藏纯代码子目录，提取正文一级标题并按自然排序组织章节。
- **顺畅的阅读体验**：支持目录筛选、本文大纲、文内查找（含折叠区）、源码链接只读预览、访问历史与自动续读。
- **严格只读与离线可用**：渲染资源随包内置，不改动本地文件，也不向远端仓库写入任何内容。

## 在 Windows 上运行

本项目在 Windows 11 x64 上使用 Flutter 3.47.5、Visual Studio 2022 Build Tools（C++ 桌面开发、CMake、Windows SDK 和 C++ ATL）及 WebView2 Runtime 验证过。若 ATL 安装在独立目录，可通过 `EGGPLANT_ATL_DIR` 指向包含 `include` 和 `lib` 的目录。

在项目根目录用 PowerShell 运行 `.\scripts\run-windows.ps1`。脚本会先安装依赖。若系统不允许创建符号链接，会改用目录联接，无需开启开发者模式。

要构建发布版，先运行 `.\scripts\run-windows.ps1 -PrepareOnly`，再运行 `flutter build windows --release --no-pub`。启动 `build\windows\x64\runner\Release\eggplant_markdown.exe`，并保留同目录的 DLL 和 `data` 文件夹。

## 文档

- [产品需求文档](docs/requirements.md)
- [整体 UI 设计规范](docs/ui-design.md)
- [应用图标说明](docs/app-icon.md)
- [交互式 UI 原型](docs/ui-prototype.html)

## 许可协议

本项目采用 [MIT + NO CLAUDE License (MITNC-1.0)](LICENSE)（`LicenseRef-MITNC-1.0`）。
