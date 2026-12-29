# Windows 运行与构建

## 开发环境

项目在 Windows 11 x64 上使用以下工具完成了构建验证。

- Flutter 3.47.5
- Visual Studio 2022 Build Tools，包含「使用 C++ 的桌面开发」、CMake、Windows SDK 和 C++ ATL
- Microsoft Edge WebView2 Runtime，用于显示 Markdown 正文

## 从源码运行

在项目根目录打开 PowerShell，运行[启动脚本](../scripts/run-windows.ps1)。脚本会安装依赖并启动应用。

```powershell
.\scripts\run-windows.ps1
```

## 构建发布版

在项目根目录执行以下命令。`-PrepareOnly` 只准备依赖，`--no-pub` 让构建复用这一步的结果。

```powershell
.\scripts\run-windows.ps1 -PrepareOnly
flutter build windows --release --no-pub
```

构建完成后，运行 `build\windows\x64\runner\Release\eggplant_markdown.exe`。复制应用时请保留整个 `Release` 目录，包括其中的 DLL 和 `data` 文件夹。

## 常见问题

### Flutter 提示 `requires symlink support`

改用上面的启动脚本。系统不允许创建符号链接时，脚本会为缺失的插件链接创建目录联接，然后离线重试，无需开启开发者模式。

### 编译时找不到 ATL 头文件或库

确认已安装与当前 MSVC 工具集匹配的 C++ ATL。若 ATL 安装在独立目录，在当前 PowerShell 会话中将 `EGGPLANT_ATL_DIR` 设为包含 `include` 和 `lib\x64` 的目录，再重新运行或构建。

## 窗口与排版

阅读工具栏与标题栏合为一行。拖动文章标题可以移动窗口，双击可以最大化或还原。开启 Windows 11 贴靠布局后，将鼠标悬停在最大化按钮上即可选择布局。

「舒适居中」模式根据字号和窗口大小调整正文宽度，每行最多约 60 个汉字。阅读宽表格时，可以在外观设置中切换到「铺满窗口」。
