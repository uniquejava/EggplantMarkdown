# EggplantMarkdown

面向手机、平板（及 macOS 同源运行）的只读 Markdown 阅读器，使用 Flutter 构建。可以打开本地文件夹或单个文件，也可以粘贴 GitHub 链接直接阅读仓库：公开仓库无需登录，私有仓库填写一次只读 Token 即可。默认深色模式，复刻 VS Code 原生 Markdown 预览（Dark Purple - Webstorm）排版与语法高亮。

![EggplantMarkdown macOS 阅读器与 Android 首页实机截图](docs/images/app-preview.webp)

- [产品需求文档（v1）](docs/requirements.md)
- [整体 UI 设计规范](docs/ui-design.md)
- [应用图标说明](docs/app-icon.md)
- [交互式 UI 原型](docs/ui-prototype.html)

项目已包含提取自 VS Code 预览效果的 [CSS](assets/markdown-preview.css) 与 [JavaScript](assets/markdown-preview.js)。已完成首版 Android / macOS 应用实现，并启用自定义 **A2 正方折角 M↓** 应用图标（可通过 `python3 scripts/generate_app_icons.py` 重新导出）。
