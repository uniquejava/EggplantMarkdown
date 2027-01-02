<div align="center">

# EggplantMarkdown

一款支持 Android、macOS 和 Windows 的只读 Markdown 阅读器，适合阅读本地文档和 GitHub 上的多章节教程。

![EggplantMarkdown macOS 阅读器与 Android 首页实机截图](docs/images/app-preview.webp)

</div>

## 特性

- **打开本地文件、文件夹或 GitHub 链接**。公开仓库免登录，私有仓库支持只读 Token（`Contents: Read-only`）。
- **自动整理章节目录**，提取一级标题并按章节编号自然排序。仅含 `README.md` 的目录合并为一章，纯代码子目录自动隐藏；支持目录右键定位文件/复制路径与手动刷新。
- **通过目录、大纲和文内查找定位内容**，点击源码链接即可预览代码。重新打开文档时自动回到上次阅读的位置。
- **在深色和浅色主题之间切换**，默认采用 VS Code 风格的深色排版和代码高亮。宽屏下可分别收起目录和大纲，重启后保留设置。
- **离线阅读本地文档**时也能看到完整排版和代码高亮。应用不会修改源文件或向 GitHub 仓库写入内容。

![Windows 阅读器实机截图，左侧为章节目录，中间为带代码高亮的 Python 教程，右侧为本文大纲](docs/images/windows-reader.png)

## 文档

- [产品需求文档](docs/requirements.md)
- [整体 UI 设计规范](docs/ui-design.md)
- [应用图标说明](docs/app-icon.md)
- [交互式 UI 原型](docs/ui-prototype.html)
- [Windows 运行与构建](docs/windows.md)

## 许可协议

本项目采用 [MIT + NO CLAUDE License (MITNC-1.0)](LICENSE)（`LicenseRef-MITNC-1.0`）。
