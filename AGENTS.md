# 开发指引

- 修改文档读取、缓存或续读逻辑时，保持本地文档和 GitHub 仓库只读。将阅读状态保存在应用侧，不在用户文档目录生成附加文件。
- 调整阅读布局时，按 [UI 设计规范](docs/ui-design.md) 核对手机、平板和桌面断点。Windows 专属排版改动应保留 Android 与 macOS 的字号和正文宽度。
- 在 Windows 上运行、打包或排查插件链接与 ATL 问题时，按 [Windows 运行与构建](docs/windows.md) 使用项目脚本。
- 修改 Windows 标题栏时，按[产品需求中的验收清单](docs/requirements.md)检查窗口拖动、双击缩放后的正文选区和贴靠布局。
