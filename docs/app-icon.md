# 应用图标说明

当前启用方案：**A2 · 正方折角 M↓**（暗墨深紫渐变底 + 1:1 正方圆角折角白卡 + 茄紫 `M` 与天蓝 `↓`）。

## 重新导出图标

默认源图：`tools/app-icon-preview/candidates/A2-square-folded-M-1024-raw.png`

```sh
python3 scripts/generate_app_icons.py
```

脚本仅做缩放、macOS 光学边距遮罩与 Android 自适应前景羽化，不重绘插画；如需切换其他已保留的候选方案，传入 `--src` 即可：

```sh
python3 scripts/generate_app_icons.py \
  --src tools/app-icon-preview/candidates/C-hash-glass-1024-raw.png
```

需要 Python `Pillow`。

## 导出产物

| 平台 | 路径 | 说明 |
| --- | --- | --- |
| macOS | `macos/Runner/Assets.xcassets/AppIcon.appiconset/` | 预烘约 10% 光学边距（`824/1024`）+ `22.37%` squircle 圆角；`app_icon_1024.png` opaque span ≈ `0.805`（不额外放未分配文件，避免 `actool` 告警） |
| Android（传统） | `android/app/src/main/res/mipmap-*/ic_launcher.png` | `48–192px` 全幅方图 |
| Android（Adaptive） | `mipmap-anydpi-v26/` + `drawable/ic_launcher_background.xml` + `drawable/ic_launcher_foreground.png` | 背景为与母图四角匹配的斜向渐变（`#2C2449 → #221F38 → #15151D`），前景按圆角矩形 SDF 平滑羽化边缘，确保圆形/圆角矩形启动器均无接缝 |
| macOS（菜单栏托盘） | `macos/Runner/AppDelegate.swift`（`makeTrayIconImage()`） | 运行时绘制的 `18×18pt` 单色矢量模板图标（`isTemplate = true`），呼应正方折角文档与 `M↓` 标识，自动适配深浅色菜单栏与 Retina 分辨率 |

`AndroidManifest.xml` 已同步声明 `android:roundIcon="@mipmap/ic_launcher_round"`。

## 已保留的候选方案

均存放于 `tools/app-icon-preview/candidates/`（不在 `assets/` 下，不会打进 App 安装包）：

- `A2-square-folded-M-1024-raw.png`（当前启用）
- `A3-square-tile-M-1024-raw.png`
- `B-open-book-1024-raw.png`
- `C-hash-glass-1024-raw.png`

对比图：[tools/app-icon-preview/comparison.png](../tools/app-icon-preview/comparison.png)

## 校验 macOS 光学边距

重新构建 `.app` 后，可对真实产物执行尺寸校验：

```sh
python3 ~/.agents/skills/macos-app-icon/scripts/verify_macos_icon.py \
  build/macos/Build/Products/Release/EggplantMarkdown.app \
  --peer /System/Applications/Notes.app
```
