<div align="center">

# EggplantMarkdown

一款面向手机、平板与桌面的只读 Markdown 阅读器，默认深色沉浸排版，支持本地文档与 GitHub 仓库直读（目前已完成 Android 与 macOS 适配）。

![EggplantMarkdown macOS 阅读器与 Android 首页实机截图](docs/images/app-preview.webp)

</div>

## 特性

- **本地与 GitHub 直读**：打开本地文件夹或单篇文档，也可以粘贴 GitHub 链接浏览仓库。公开仓库免登录；私有仓库填写一次只读 Token（Contents: Read-only）即可安全保存。
- **VS Code 级排版与高亮**：复刻 VS Code 原生 Markdown 预览（Dark Purple）深色主题与代码高亮，同时提供浅色纸墨外观可选。
- **专为多章教程优化**：自动合并仅含 `README.md` 的目录、隐藏纯代码子目录，提取正文一级标题并按自然排序组织章节。
- **顺畅的阅读体验**：支持目录筛选、本文大纲、文内查找（含折叠区）、源码链接只读预览、访问历史与自动续读。
- **严格只读与离线可用**：渲染资源随包内置，不改动本地文件，也不向远端仓库写入任何内容。

## 文档

- [产品需求文档](docs/requirements.md)
- [整体 UI 设计规范](docs/ui-design.md)
- [应用图标说明](docs/app-icon.md)
- [交互式 UI 原型](docs/ui-prototype.html)

## 许可协议

本项目采用 [MIT + NO CLAUDE License (MITNC-1.0)](LICENSE)（`LicenseRef-MITNC-1.0`）。
