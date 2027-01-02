# EggplantMarkdown · 整体 UI 设计规范

**版本：v1.0（移动端与平板优先 · 深紫暗墨融合主题）**

本规范定义 EggplantMarkdown 的视觉系统、响应式三端布局、组件状态与 WebView 正文桥接契约。它作为 Flutter 实现（含 Codex CLI 实施）的唯一设计真相源，所有色彩、字号、圆角、间距均须集中落地到 `lib/ui/theme/reader_theme.dart`。

---

## 一、设计理念

1. **正文即主角，壳层退后一步**：阅读界面不做花哨装饰或重阴影卡片堆叠；工具栏、侧栏、大纲均通过克制的 1px 细线与半档明度差建立秩序，把最大面积留给文字与代码。
2. **深色模式微紫暗墨一体化（默认）**：不拿纯中性炭黑外壳硬包一块 `#1D1D26` 正文，而是以 VS Code Dark Purple 的 `#1D1D26` 为视觉圆心，将顶栏、抽屉、卡片和细边框整体调谐到同一套微紫暗墨色阶，让正文与壳层浑然一体。
3. **手机与平板优先的触控人体工学**：所有触控交互不依赖悬停（Hover）；手机端单手可达、热区 ≥ `48×48dp`；大屏平板与 macOS 自动释放多栏空间，但视觉语言与交互心智完全一致。
4. **轻纸墨浅色备选**：浅色模式借鉴 EggplantDo 纸墨层次（`#F6F6F8` / `#F2F2F5` / `#FFFFFF` + `#5E43A8` 茄紫），重配高对比度浅色代码高亮，适合白天户外阅读。

---

## 二、色彩 Token（`ReaderColors` ThemeExtension）

| Token | Dark Purple（默认） | Paper Ink（浅色） | 用途 |
| --- | --- | --- | --- |
| `readerBg` | `#1D1D26` | `#FFFFFF` | 正文与源码画布背景 |
| `canvasBg` | `#16161E` | `#F6F6F8` | 启动页底布、空态底布 |
| `sidebarBg` | `#181822` | `#F2F2F5` | 左目录栏、右大纲栏、抽屉背景 |
| `toolbarBg` | `#1A1A24` (92%) | `#FAFAFC` (94%) | 顶部导航栏、浮动查找条 |
| `surfaceElevated` | `#22222E` | `#FFFFFF` | 卡片、Bottom Sheet、Popover、弹窗 |
| `surfaceSubtle` | `#262634` | `#EFEFF4` | 搜索输入框、药丸徽标、代码语言标签 |
| `hoverBg` | `#2A2A39` | `#EAEAEF` | 列表悬停与按压反馈（禁用透明黑渐变） |
| `selectedBg` | `#2B2542` | `#F2EEFA` | 当前目录项、当前大纲小节柔底 |
| `border` | `#2E2E3E` | `#E4E4EA` | 1px 主边框、栏间分割线、卡片外框 |
| `borderSoft` | `#252533` | `#EFEFF3` | 列表内部分割线 |
| `textPrimary` | `#E4E4EC` | `#1C1C1E` | 顶栏标题、活跃目录项、主按钮文字 |
| `textSecondary` | `#9D9DB0` | `#66666E` | 未选中目录项、大纲文字、工具栏图标 |
| `textMuted` | `#6E6E82` | `#94949E` | 路径摘要、章号、匹配总数、辅助说明 |
| `accent` | `#A58BF5` | `#5E43A8` | 选中左侧 2px 指示条、聚焦态、活跃进度 |
| `accentBg` | `#6E50C9` | `#5E43A8` | 主实心按钮底色（配 `#FFFFFF` 文字） |
| `accentSoft` | `#2B2542` | `#F2EEFA` | 轻强调胶囊底色 |
| `accentBorder` | `#4D3E7A` | `#D8CCF4` | 轻强调细边框 |
| `link` | `#4CA3FF` | `#2F6FED` | UI 链接与交互文字 |
| `success` | `#73C991` | `#1F8A4C` | 复制成功对勾反馈 |
| `warning` | `#E5B567` | `#B86E00` | 授权提示、文档更新提示 |
| `danger` | `#F47074` | `#D9383A` | 路径失效、错误提示 |
| `searchMatch` | `#5C4D22` | `#FFF0B3` | 文内查找命中高亮底 |
| `searchMatchActive` | `#9A6B1E` | `#FFD166` | 文内查找当前聚焦项高亮底 |

---

## 三、字体、间距与圆角 Token

### 1. 字体栈
- Windows 界面使用 Segoe UI Variable Text 和 Microsoft YaHei UI，正文中文使用微软雅黑，代码使用 Consolas。下列原有字体栈适用于 macOS 与 Android。
- **UI 字体**：`PingFang SC`, `.SF Pro Text`, `Noto Sans CJK SC`, `sans-serif`
- **等宽字体**：`Maple Mono NF`, `JetBrains Mono`, `SF Mono`, `Menlo`, `Consolas`, `monospace`
- **数字等宽**：章号徽标、查找计数（`3 / 12`）、字号读数（`15px`）、源码行号必须开启 `FontFeature.tabularFigures()`，避免数字跳动。

### 2. UI 排版梯度
- Windows 顶栏文章标题为 `16px`，左侧目录为 `15px`，右侧大纲按层级分别为 `14px`、`13.5px` 和 `13px`，辅助文字为 `13px`。
- macOS 和 Android 保持以下字号。
- 首页主标题：`22px` · `w600` · `height: 1.3`
- 顶栏当前文章标题：`14.5px` · `w600` · `height: 1.3` · 单行省略
- 目录项 / 大纲 H2 / 卡片标题：`13.5px` · `w500` · `height: 1.4`
- 大纲 H3 / 搜索输入 / 菜单项：`13px` · `w400` · `height: 1.4`
- 大纲 H4 / 路径摘要 / 胶囊标签：`11.5px` · `w400` · `height: 1.35`

### 3. 正文排版（WebView 内）
- 默认字号为 Windows `17px`、手机 `15px`、平板与 macOS `14px`。各平台均支持 `12px–22px`，步长 `1px`。
- Windows 行高为 `1.7`，手机为 `1.65`，平板与 macOS 为 `1.6`。
- Windows 水平内边距由正文栏可用宽度决定。宽度从 `600px` 增至 `856px` 时，每侧留白从 `16px` 逐步增至 `48px`，超出该区间时保持相应端点值。
- 其他平台水平内边距为手机竖屏 `16px`，手机横屏（`shortestSide < 600`）`20px`，平板竖屏 `32px`，平板横屏与 macOS `48px–52px`。
- 列表与代码块：列表缩进统一为 `--md-list-indent: 1.25em`；一、二级非任务列表内嵌套的代码块自动向左负缩进以最大化横向阅读宽度，小屏/横屏手机下代码块内边距收紧为 `12px 38px 12px 12px`
- 版心最大宽度：
  - 手机：100% 占宽（配合 `16px` 边距）
  - Windows「舒适居中」按每行约 60 个汉字计算正文宽度，左右留白另计。默认字号下正文最多 `1020px`，空间不足时按可用宽度收窄。
  - 平板/macOS 默认「舒适居中」：`max-width: 840px; margin: 0 auto;`
  - 平板/桌面可选「铺满窗口」：`max-width: none;`（便于与 VS Code 预览等宽对照）

### 4. 圆角与间距
- 按钮 / 输入框 / 列表选中项圆角：`8px`
- 卡片 / Popover 圆角：`12px`
- 手机 Bottom Sheet 顶部圆角：`16px`
- 栏间分隔线：统一 `1px` 实线（`border`），禁止粗边框与重阴影。

---

## 四、响应式三端布局骨架

布局由 `MediaQuery.sizeOf(context).width` 驱动，触控目标由平台输入类型驱动。Windows 沿用下表的断点，正文使用第三节的动态版心。窄窗顶栏固定在正文上方以避免遮挡标题。窗口从 `1400dp` 增至 `1800dp` 时，左侧目录从 `260dp` 逐步扩展至 `320dp`，右侧大纲从 `256dp` 逐步扩展至 `304dp`，之后保持该宽度。

Windows 的标题栏与阅读工具栏合并为一行，高度固定为 `44dp`。右侧依次放置最小化、最大化或还原、关闭按钮，每个按钮宽 `46dp`，窄于 `600dp` 时缩至 `36dp`。首页顶部空白、文章标题和源码路径均可拖动窗口或双击切换最大化。抽屉与弹窗内容避开窗口控件。

Windows 首次启动或没有有效窗口记录时，以鼠标所在显示器的可用工作区为准，避开任务栏并居中。宽高分别取可用尺寸的 `85%`，按系统缩放将首选宽度限制在 `1280–1760dp`、高度限制在 `720–1200dp`。小屏优先保证窗口宽高不超过相应可用尺寸的 `94%`。

之后启动时优先恢复上次普通窗口的位置和尺寸。最大化关闭会恢复最大化，点击还原可回到之前的普通窗口。最小化关闭按最小化前的状态重开。显示器、工作区或缩放变化时，按当前缩放调整原有布局，确保窗口仍可操作。

| 断点 | 典型设备 | 顶栏高度 | 左侧目录 | 中间正文 | 右侧大纲 | 外观设置 |
| --- | --- | --- | --- | --- | --- | --- |
| **Compact** `< 600dp` | 手机竖屏/小屏 | `48dp`（阅读下滑可收起，轻点/上滑显） | 左侧滑出抽屉（宽 `82%`，上限 `320dp`） | 100% 宽度，`16px` 边距 | 底部抽屉 Bottom Sheet（高 `62%`） | 底部抽屉 Bottom Sheet |
| **Medium** `600–1023dp` | 平板竖屏 / 窄窗 | `46dp`（常驻） | 可一键切入的侧边抽屉或折叠栏（`260dp`） | 舒适居中（max `840px`） | 右侧滑出抽屉或 Bottom Sheet（`310dp`） | `ShadPopover` 浮层 |
| **Expanded** `>= 1024dp` | 平板横屏 / macOS | `44dp`（macOS 左侧预留 `76dp` 红黄绿安全区） | 常驻可收起左栏（`260dp`） | 舒适居中（默认）或铺满窗口 | 可独立开关右栏（`256dp`，`>= 1440dp` 时 `276dp`） | `ShadPopover` 浮层 |

> **触控与指针规范**：
> - 手机/平板触控端，顶栏图标与开关视觉大小 `18–20px`，透明点击热区 ≥ `48×48dp`。
> - 桌面端悬停采用 `MouseRegion` + 直接背景色切换，禁止 Material `InkWell` 水波纹与 `Colors.transparent` 渐变黑闪。

---

## 五、核心页面与交互细节

### 1. 首页与最近打开（HomeScreen）
当尚未打开文档、或用户点击「首页 / 切换工作区」时进入：
- **顶部品牌区**：极简书本图标（`LucideIcons.bookOpen`）+ 「EggplantMarkdown」标题 + 一句副标题（本地只读 Markdown 阅读器）。
- 首页右上角放置齿轮和问号，分别打开「设置」和「关于」。
- **双主操作入口**：
  - 主按钮（实心茄紫 `accentBg`）：`打开文件夹`（`LucideIcons.folderOpen`）
  - 次按钮（描边 `surfaceElevated` + `1px border`）：`打开单个文件`（`LucideIcons.fileText`）
  - 手机端纵向并排或两列均分（高度 `48dp`），平板/桌面端居中卡片（最大宽 `560dp`）。
- **最近打开列表**：
  - 仅在有记录时显示，分组标题「最近打开」。
  - 每条卡片包含：类型图标（文件夹 / 单文件）、工作区或文档主标题、上次读到的章节名（如 `上次读到：09 · 给同一本书换运费`）、简短路径与相对时间、尾部删除按钮（`LucideIcons.x`，需防误触热区隔离）。
  - 点击直接恢复该工作区上次的阅读文档、段落和折叠状态。

### 2. 阅读主视图（ReaderScreen）
- **顶部导航栏**：
  - **手机端（Compact）**：
    - 左侧：`目录`按钮（`LucideIcons.panelLeft`，仅文件夹模式显示；单文件模式换为`首页`） + `后退`按钮（`LucideIcons.chevronLeft`，历史栈可退时显示）。
    - 中间：当前文档一级标题（单行省略，点击可快速拉起大纲或回到顶部）。
    - 右侧依次放置大纲、查找、阅读设置（T）和关于（问号）按钮。手机屏幕过窄时，通过点击标题打开大纲，省去单独的大纲按钮。若标题仍不足 48dp 宽，问号移至阅读设置右上角。
    - 顶栏下沿附一条 `2px` 极细紫光阅读进度条（`accent` @ 70%），无数字干扰。
  - **平板/桌面端（Medium / Expanded）**：
    - 左侧（macOS 自动避让交通灯）：`左栏开关`、`首页/最近`、`后退`、`前进`。
    - 中间仅显示当前文档标题，工作区名称显示在目录栏。
    - 右侧依次放置文内查找、阅读设置（T）、专注模式、右栏大纲开关和关于（问号）按钮。
- **手机端顶栏自动收起**：
  - 向下滚动正文超过 `72px` 时顶栏柔和上移隐藏，释放完整阅读屏；向上轻滑或轻点正文空白处立即淡入；当查找条打开时锁定不隐藏。

### 3. 目录抽屉 / 左侧栏（DirectoryPanel）
- **顶部区域**：
  - 当前工作区名称（如 `learn-blood`）+ 右侧「刷新」（`LucideIcons.refreshCw`）与「切换工作区」（`LucideIcons.folderSync`）图标按钮。
  - 轻量过滤框（`34dp` 高，内嵌 `LucideIcons.search` + 清空按钮），输入即实时过滤树节点并高亮匹配。
- **节点样式**：
  - 高度 `38dp`（手机 `48dp`），圆角 `8px`，水平内边距 `10px`。
  - **合并后的单章节点**（如 `09-injection/README.md`）：若一级标题含前置编号（如 `09 · 给同一本书换运费`），整体以清晰主文字展示；常规目录若为文件夹嵌套则左侧展示 `LucideIcons.chevronRight` 旋转折叠箭头。
  - **选中态**：背景 `selectedBg`，左侧 `2.5px` 圆角竖条（`accent`），文字 `textPrimary` + `w600`。
  - **空过滤结果**：温和居中提示「没有匹配的文档」+ 清除筛选按钮。
- **上下文菜单（`ReaderContextMenu`）**：
  - 桌面端右键节点或目录空白区、触控端长按节点弹出；浮层采用 `surfaceElevated` + `1px border` + `12px` 圆角，支持方向键、`Enter`、`Esc` 操作，断点尺寸变化导致侧栏卸载时自动收起。
  - 桌面端菜单项高 `32dp`（字号 `13px`），触控端菜单项高 `48dp`（字号 `14px`），满足最小 `48×48dp` 触控热区要求。
  - 本地桌面项提供「在访达中显示 / 在文件资源管理器中显示」「复制路径」「复制相对路径」及分隔线下的「刷新」；GitHub 项提供「在 GitHub 中打开」「复制 GitHub 链接」「复制相对路径」与「刷新」；目录空白区右键仅展示「刷新」。
  - 手机/平板抽屉模式下执行复制、跳转外部或刷新前先收起抽屉，确保底部状态提示与失败重试按钮可见。

### 4. 本文大纲（OutlinePanel / OutlineSheet）
- 顶部标题「本文大纲」+ 当前章节名副标题（手机 Bottom Sheet 顶部带拖拽指示条）。
- 平板和 macOS 的 H2、H3、H4 字号依次为 `12.5px / 12px / 11.5px`，每级缩进 `10px`，行高为 `1.32`。手机端 Bottom Sheet 使用 `13.5px / 13px / 12px`。Windows 在相应布局下各增加 `1.5px`。
- 滚动联动高亮当前所在小节（背景 `selectedBg` + 左侧 `2px` 竖线 `accent`）。
- 点击任意条目平滑滚动到正文对应标题，手机端自动收起 Sheet。
- 若文章无二级及以上标题，显示单行柔和空态「本文暂无章节大纲」。

### 5. 应用内只读源码视图（SourceViewerScreen / Sheet）
当读者点击正文中指向源码文件的相对链接（如 `starter/main.blood`、`solution/main.blood`、`verify.sh`）：
- 以全屏视图（手机）或推入/大尺寸面板（平板/桌面）展示，写入访问历史栈，支持「后退」直接回到原文章原段落。
- **顶栏**：左侧「返回文章」（`LucideIcons.arrowLeft`） + 中间等宽路径（如 `09-injection/starter/main.blood`） + 语言小徽标（如 `blood` / `rust`） + 右侧「复制全文」按钮（`LucideIcons.copy` → `LucideIcons.check`）。
- **内容区**：复用同一套 WebView + `highlight.js`（对 `.blood` 等无内建语法的语言可按扩展名映射合理近似高亮或纯等宽展示，绝不报错），左侧附低对比度等宽行号，支持横向滚动与自由选中。

### 6. 阅读设置与关于

首页的齿轮和阅读页的 T 按钮打开同一组设置。手机使用底部抽屉，平板和桌面在首页使用居中弹窗，在阅读页使用浮层。

1. **外观主题**：两张可视化迷你预览卡并排——「深色 · Dark Purple」（深紫底 + 亮蓝/橙代码微缩条，默认选中带 `accent` 边框）与「浅色 · 纸墨」（纯白底 + 茄紫微缩条）。
2. **正文字号**：左侧 `A-` 按钮、中间等宽读数（如 `15px`）、右侧 `A+` 按钮，旁边附「恢复默认」文字按钮（非默认值时显示）。
3. **版心宽度**（仅平板/桌面显示）：双段切换（`舒适居中` / `铺满窗口`）。
4. **启动时继续上次阅读**默认开启，关闭后下次启动进入首页。

右上角的问号直接打开「关于 EggplantMarkdown」。标题旁显示 Flutter 构建时写入的版本号和构建号。没有构建号时仅显示版本号。下方展示作者的版权署名和项目仓库地址，点击地址可在浏览器打开，旁边提供复制按钮。

### 7. 文内查找浮条（FindBar）
- 紧贴顶栏下方浮出，单行紧凑布局：搜索输入框 + 等宽计数（如 `2 / 9`，无命中时 `0 / 0` 呈淡红）+ 上一个（`LucideIcons.chevronUp`）+ 下一个（`LucideIcons.chevronDown`）+ 关闭（`LucideIcons.x`）。
- 若命中位于未展开的 `<details>` 折叠区内，自动展开该 `<details>` 并平滑居中滚入视野。

---

## 六、WebView 正文 CSS 增强规范

在严格保留 [markdown-preview.css](../assets/markdown-preview.css) 深色 VS Code 排版基因的基础上，补齐以下 5 项样式升级：

1. **主题变量化（`[data-theme="dark"]` / `[data-theme="light"]`）**：
   - `dark`：保持原 `#1D1D26` / `#D4D4D4` / `#3794FF` 与 VS2015 Dark 全部语法色值不变。
   - `light`：正文 `#FFFFFF`、墨色 `#1C1C1E`、链接 `#2F6FED`、行内代码 `#5E43A8` on `#F2EEFA`、代码块底 `#F6F6F9` + `1px solid #E6E6EB`、引用块底 `#F6F6F9` + `4px solid #5E43A8`，并配一套高对比度浅色 `hljs-*` 配色（关键字 `#5E43A8`、字符串 `#A31515`、注释 `#6A737D`、类型 `#0B7285`、数字 `#098658`）。
2. **触屏友好代码块复制按钮**：
   - 默认常驻右上角轻透可见（`opacity: 0.65`），悬停或点击升至 `opacity: 1`；按钮视觉 `28×28px`，触控热区扩大到 `36×36px`；复制成功变为 `#73C991` 对勾 2 秒。
3. **横向滚动保护**：
   - `pre` 改为 `white-space: pre; overflow-x: auto; -webkit-overflow-scrolling: touch;`，保护长代码与 ASCII 树图不折行变形。
   - 渲染时为每个 `<table>` 自动包裹 `.table-wrap { overflow-x: auto; -webkit-overflow-scrolling: touch; margin-bottom: 1em; }`，保证手机与桌面都不撑宽整页。
4. **`<details>/<summary>` 折叠区样式**：
   - 外框 `1px solid var(--md-border)`、圆角 `8px`、轻底色 `var(--md-surface-subtle)`、`summary` 内边距 `10px 14px`、`cursor: pointer`，展开后内文留 `12px 14px` 舒适间距。
5. **文内查找高亮样式**：
   - `mark.em-find` 使用 `searchMatch` 底色；当前聚焦项 `mark.em-find-active` 使用 `searchMatchActive` 底色 + `1px` 柔框，保证深浅两套主题均一眼可辨。

---

## 七、Flutter 实现与 JS Bridge 契约（供实施阶段对齐）

### Flutter 工程约束
- 使用 `ShadApp.custom` 包裹 `MaterialApp`，全局配置 `disableSecondaryBorder: true`，所有控件优先使用 `shadcn_ui` + `LucideIcons`。
- 主题 Token 集中定义在 `lib/ui/theme/reader_theme.dart`（`ReaderColors`、`ReaderTypography`、`buildReaderShadTheme`）。
- 保持渲染核心与存储解耦：
  - `lib/domain/`：文档树模型、自然排序、H1 标题提取、路径解析器、历史栈状态机、续读进度模型（纯 Dart，高覆盖单测）。
  - `lib/services/`：跨平台文件系统访问、本地相对路径图片读取、持久化存储。
  - `lib/ui/`：严格按本规范实现的响应式界面与 WebView 壳层。

### WebView ↔ Flutter JS Bridge 协议
- **Flutter → WebView**：
  - `renderDocument({ markdown, baseDirId, theme, fontSize, maxWidth, restoreState, targetAnchor })`
  - `renderSourceCode({ code, language, fileName, theme, fontSize })`
  - `setAppearance({ theme, fontSize, maxWidth })`
  - `scrollToHeading(id)`
  - `findInPage(query)` / `findNext()` / `findPrev()` / `clearFind()`
  - `captureReadingState()` → 返回 `{ anchorHeadingId, paragraphIndex, scrollRatio, openDetailsIndexes }`
- **WebView → Flutter**：
  - `onReady`
  - `onHeadingsExtracted(headings)`
  - `onActiveHeadingChanged(headingId)`
  - `onLinkTapped({ href, kind })`（前端拦截点击，由 Flutter 统一裁决页内锚点 / 文档跳转 / 源码查看 / 外链 / 越权引导）
  - `onScrollDirectionChanged(direction, progress)`（供手机顶栏自动显隐与顶部进度线使用）
  - `onFindResult({ current, total })`
  - `onReadingStateChanged(state)`（防抖回传持久化）
  - `onCopyText(text)`（由 Flutter 原生剪贴板兜底，确保移动/桌面 WebView 复制 100% 可靠）
  - `refresh`（WebView 聚焦时拦截 `F5`、`Ctrl+R`、`Cmd+R`，阻止内置重载并交由 Flutter 执行工作区刷新）
