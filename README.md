# EyeBar

一个 macOS 顶部居中的黑色悬浮条：

- **默认**：显示当前时间 `HH:mm`（时:分）
- **鼠标移入**：浮框平滑放大，显示与 `Command + Tab` 相同的可切换应用列表；每个应用卡片主区域显示**窗口预览图**，应用图标**居中**叠放在预览图之上，左上角为顺序编号（1、2、3…）
- **点击卡片**：直接切换到对应应用
- **鼠标移出**：自动收起为时间胶囊
- **快捷键应用切换**：默认 `⌥Tab` 打开应用切换面板；按住 `⌥` 连按 `Tab` 依次向后选择（默认选中第 1 个），松开 `⌥` 立即切换；面板打开时按 `⌥+数字` 可直接切换
- **接管 `⌘Tab`**：用事件拦截（CGEventTap）在系统之前吞掉 `⌘Tab`，在**屏幕正中间**打开 EyeBar 自己的切换面板，**系统自带的应用切换器不再弹出**；按住 `⌘` 连按 `Tab` 依次向后选择，`⌘⇧Tab` 向前选择，松开 `⌘` 即切换，`⌘+数字` 直接切换。需要「辅助功能」权限（macOS 15 起还需「输入监控」），未授权时自动回退为只用 `⌥Tab`
- **排列方式**：设置里可分别选择「顶部浮框」和「⌘Tab 面板」的排列方式，默认横向。横向是一排预览卡片；纵向是每行「左侧预览缩略图（左上角编号 + 居中图标）+ 右侧应用名称」
- **登录自启**：首次启动自动注册为登录项（`SMAppService`），之后可在设置页面勾选 / 取消
- **悬停时数字键切换**：鼠标移入展开面板后，直接按数字 `1`–`9` 也能立即切换到对应编号的应用；面板收起（隐藏）时按数字不执行任何操作
- **预览卡片**：显示所有正在运行的普通应用（不再隐藏没有可见窗口的应用），最多显示 9 个，不显示应用名称；有可见窗口的应用显示窗口预览图（应用图标居中叠放其上），没有可见窗口 / 没有屏幕录制权限 / 抓取失败的应用卡片里只有应用图标
- **贴顶半透明样式**：紧贴屏幕顶部，左上 / 右上为直角、底部圆角，无描边、无阴影、无分隔线；背景默认 85% 不透明（略微透出桌面），可在设置中调整（30%–100%，100% 为纯黑）
- **可切换为“动态小眼睛”**：会眨眼、左右看、偶尔转圈、变成圆角长方形
- **设置页面**：按功能分为「界面外观」（显示内容 / 背景不透明度 / 顶部浮框展开内容 / 排列方式）、「快捷键」（顶部浮框快捷键 / ⌘Tab 接管）、「权限」（辅助功能 / 屏幕录制）、「通用」（登录自启）四组

`⌥Tab` 快捷键基于 Carbon 全局热键，不依赖辅助功能权限，也不会抢当前应用的焦点。**接管 `⌘Tab`** 需要“辅助功能”权限（macOS 15 起还需要“输入监控”）：启动时会弹出系统授权提示，也可在设置页面点击“打开系统设置”授权，授权后点“重新检查”即可生效；未授权时不会拦截按键，系统切换器照常工作，`⌥Tab` 不受影响。**应用预览**需要“屏幕录制”权限（macOS 14+）：首次展开面板时会弹出系统授权提示，也可在设置页面点击“打开系统设置”授权（授权后需重启 EyeBar）；未授权时卡片里只有应用图标。

## 界面预览

| 收起状态（默认 `HH:mm`） | 鼠标悬停展开（窗口预览 + 居中图标） |
| --- | --- |
| ![收起状态](docs/preview-collapsed-black.png) | ![展开状态](docs/preview-expanded-centered.png) |

| 动态小眼睛 | 设置页面 |
| --- | --- |
| ![动态小眼睛](docs/preview-eyes-black.png) | ![设置页面](docs/preview-settings-previews.png) |

## 使用

1. 运行（见下方“构建与运行”）
2. 浮框出现在主屏幕顶部正中央：
   - 默认显示 `HH:mm`
   - 鼠标移到浮框上 → 放大并显示应用预览卡片（顺序与 `Command + Tab` 一致，最近使用的在最左）
   - 每个卡片主区域是该应用最前面可见窗口的预览图，应用图标居中叠放在预览图之上，左上角显示从 1 开始的顺序编号，不显示应用名称
   - 显示所有正在运行的普通应用，最多 9 个；没有可见窗口的应用不再隐藏，卡片里只有应用图标
   - 鼠标移到某个卡片上 → 卡片放大、出现白色高亮边框
   - 点击卡片 → 立即切换到该应用，浮框自动收起
   - 面板展开时直接按数字 `1`–`9` → 立即切换对应编号的应用；面板收起（隐藏）时数字键不生效
   - 若尚未授予“屏幕录制”权限：首次展开会弹出系统授权提示，卡片里只有应用图标；授权并重启 EyeBar 后显示窗口预览
3. 快捷键应用切换（默认 `⌥Tab`）：
   - 按 `⌥Tab` 打开应用切换面板，默认选中第 1 个
   - 保持按住 `⌥`，每按一次 `Tab` 向后切换一位（到末尾后循环回第 1 个）
   - 松开 `⌥` → 立即切换到当前选中的应用
   - 面板打开时直接按 `⌥` + 数字 `1`–`9` → 立即切换对应编号的应用，不需要松开 `⌥`
   - 面板打开时按 `Esc` 取消本次切换
   - 全局热键基于 Carbon Event HotKey，无需辅助功能权限
4. 接管 `⌘Tab`（默认开启，可在设置里关闭）：
   - 按 `⌘Tab` 在**屏幕正中间**打开 EyeBar 的切换面板（四角圆角、浮在所有窗口之上，与系统切换器位置一致），默认选中第 1 个；该按键被 EyeBar 吞掉，**系统自带的应用切换器不会弹出**
   - 保持按住 `⌘`，每按一次 `Tab` 向后切换一位（到末尾后循环回第 1 个）；`⌘⇧Tab` 向前切换
   - 松开 `⌘` → 立即切换到当前选中的应用
   - 面板打开时直接按 `⌘` + 数字 `1`–`9` → 立即切换对应编号的应用，不需要松开 `⌘`
   - 面板打开时按 `Esc` 取消本次切换
   - 需要「辅助功能」权限（macOS 15 起还需要「输入监控」）；未授权时不会拦截任何按键，系统切换器照常工作
   - 只接管 `⌘Tab` / `⌘⇧Tab`；带 `⌃` 或 `⌥` 的 Tab 组合、以及录制快捷键期间的 `⌘Tab` 都会原样放行
   - 浮框被隐藏（菜单栏“隐藏浮框”）时不拦截，`⌘Tab` 恢复为系统行为
5. 菜单栏会有一个 **眼睛图标**，菜单里可以：
   - 隐藏 / 显示浮框
   - 刷新应用列表
   - **设置…**（快捷键 `⌘,`）
   - 退出 EyeBar
6. 设置页面，按功能分为四组：
   - **界面外观**
     - **显示内容**：**时间**（默认显示 `HH:mm`；勾选“显示秒数”后显示 `HH:mm:ss`，胶囊宽度自动适配）或**动态小眼睛**（不显示时间，改为两个白色小眼睛：随机眨眼，偶尔单眼眨；目光左右 / 上下看，偶尔转一圈；偶尔歪头转动；小圆点会平滑变成圆角长方形的眼睛）
     - **背景不透明度**：滑块可调 30%–100%，默认 85%（略微透出桌面，100% 为纯黑）
     - **顶部浮框展开内容**：**后台应用** / **剪贴板**，默认剪贴板
       - **剪贴板**：鼠标悬停或按顶部浮框快捷键展开后显示最近 9 条剪贴板历史；顶部有「全部 / 文本 / 图像 / 文件」分类栏，点击切换过滤（序号按当前分类重新编号，窗口高度随之变化）；按顶部浮框快捷键打开时（`⌥Tab`），再按 Tab 可在四个分类之间循环切换。每条左侧是垂直居中的圆形序号徽章（17pt 等宽大号数字），标题 15pt、时间与字数小字提示。点击某条会写回系统剪贴板并自动粘贴到当前应用（模拟 `⌘V`，需要「辅助功能」权限，未授权时只复制）。历史只保存在内存里，退出 EyeBar 后清空，不落盘
       - **后台应用**：显示正在运行的应用；⌘Tab 面板始终显示后台应用，不受此项影响
     - **排列方式**
       - **顶部浮框**：鼠标悬停 / 快捷键展开的面板，横向 / 纵向，默认横向（仅后台应用模式显示）
       - **⌘Tab 面板**：屏幕正中间的面板，横向 / 纵向，默认横向
       - 横向：一排预览卡片（预览图 + 居中图标 + 左上角编号）；纵向：每行左侧是预览缩略图（左上角编号 + 居中图标），右侧是应用名称
       - 修改立即生效；面板已打开时按新样式重排
   - **快捷键**
     - **顶部浮框快捷键**（与 SnapBar 快捷键规则一致）
       - 点击录制按钮后按下组合键即可设置；普通按键需搭配至少一个修饰键（`⌘⌥⌃⇧`），`F1`–`F20` 支持单键
       - `Delete` 清除当前快捷键，`Esc` 取消录制，自动检测冲突
       - “清除”后关闭全局热键（仍可用鼠标悬停切换）；“恢复默认快捷键”还原为 `⌥Tab`
       - 配置保存到 `~/Library/Application Support/EyeBar/hotkeys.json`
     - **⌘Tab 接管**
       - 勾选“接管 ⌘Tab（用 EyeBar 代替系统应用切换器）”，默认开启
   - **权限**
     - **辅助功能权限**：显示“已授权，⌘Tab 已接管 / 已授权，点击‘重新检查’生效 / 未授权”；“打开系统设置”跳转到“隐私与安全性 → 辅助功能”，授权后点“重新检查”立即启用，无需重启
     - **屏幕录制权限**：显示“已授权 / 未授权”；“打开系统设置”跳转到“隐私与安全性 → 屏幕录制”，“重新检查”刷新状态（授权后需重启 EyeBar）
   - **通用**
     - **登录时自动启动 EyeBar**：勾选即注册 / 取消注册登录项（macOS 13+ `SMAppService`），状态以系统为准
     - 未授权时预览卡片里只有应用图标；授权后需重启 EyeBar 生效
   - 所有修改立即生效并自动保存，无需重启（屏幕录制权限变更除外）
   - 首次启动会自动开启“登录时自动启动”；从 `build/` 目录直接运行时不会注册登录项

> 普通屏幕的浮框紧贴屏幕最顶部（覆盖在菜单栏中间，纯黑无描边）；带刘海的 MacBook 会自动把浮框放到刘海下方，避免被刘海遮挡。

## 构建与运行

环境要求：macOS 13 及以上，已安装命令行工具（Xcode Command Line Tools，`xcode-select --install`）。应用窗口预览使用 ScreenCaptureKit（macOS 14+ API），并需要“屏幕录制”权限；macOS 13 上卡片里只有应用图标。`⌥Tab` 快捷键无需辅助功能权限；接管 `⌘Tab` 需要“辅助功能”权限（macOS 15 起还需要“输入监控”）。

```bash
# 编译并启动（开发用，会先结束旧的 EyeBar 进程）
./run.sh

# 只编译，产物在 build/EyeBar.app
./build.sh

# 安装到 /Applications 并启动
./install.sh
```

也可以直接双击 `build/EyeBar.app` 运行。

开机自动启动：首次从 `/Applications/EyeBar.app` 启动时会自动注册为登录项；也可以在 EyeBar 设置页面勾选“登录时自动启动 EyeBar”，或在“系统设置 → 通用 → 登录项与扩展”里手动添加。

## 实现说明

- **纯原生 AppKit**：无第三方依赖，`swiftc` 直接编译打包。
- **不激活应用**：浮框使用 `NSPanel`（`.nonactivatingPanel`、`canBecomeKey = false`），悬停/点击都不会让 EyeBar 抢走当前应用焦点。
- **悬停检测**：定时读取全局鼠标位置（`NSEvent.mouseLocation`）判断进出，避免了透明控件、窗口动画过程中的事件丢失问题。悬停判断基于动画的最终目标区域，并带 0.2 秒离开宽限期，避免展开/收起时往复抖动。
- **卡片悬停高亮**：鼠标坐标先用 `NSWindow.convertPoint(fromScreen:)` 转成窗口坐标，再转成内容视图坐标，然后命中对应卡片（`iconIndex`，两个卡片交界处带 3pt 缓冲避免高亮来回跳）；命中的卡片会轻微放大并显示白色描边，鼠标移出卡片后高亮立即清除。
- **稳定不闪动**：展开/收起使用无过冲缓动曲线；窗口帧量化为偶数宽度、整数高度并以顶部中点固定锚点对齐，时钟文字横向铺满居中，消除逐帧取整带来的像素跳动。
- **贴顶半透明样式**：窗口顶部锚定在屏幕最上沿；内容层背景为黑色加可调透明度（`NSColor.black.withAlphaComponent`，默认 0.85），不绘制描边，`maskedCorners` 只保留底部圆角，展开/收起时底部圆角随高度自适应。同时关闭窗口阴影（`hasShadow = false`），避免贴顶时系统阴影在顶部露出一条 1pt 灰线。收起态高度 24pt、时钟字号 13pt。悬停判断包含屏幕最上沿边界，鼠标顶到屏幕顶部也能触发展开。
- **应用列表与数量上限**：`currentApps()` 返回所有正在运行的普通应用（`NSWorkspace.runningApplications` 中 `activationPolicy == .regular` 的进程），按 MRU 排序后最多保留 9 个，正好对应编号 1–9 与 `⌥数字` 快速选择；不再隐藏没有可见窗口的应用。同时通过 `CGWindowListCopyWindowInfo(.optionOnScreenOnly)` 记录每个应用最前面的可见窗口 ID（layer 0、非透明、尺寸合理），仅用于抓取预览图。
- **窗口预览卡片**：`WindowPreviewProvider` 使用 ScreenCaptureKit（`SCShareableContent` + `SCScreenshotManager`，macOS 14+）按窗口 ID 异步抓取缩略图（按比例缩放至最大 264×176 px），按窗口 ID 在内存中缓存，展开面板时先显示缓存再刷新；`AppIconView` 重写为预览卡片：主区域为预览图（没有可见窗口 / 未就绪 / 未授权时只有应用图标），40pt 应用图标居中叠放在预览图之上并带阴影（亮色预览上也能看清），左上角为顺序编号，悬停时卡片轻微放大并显示白色描边。需要“屏幕录制”权限：通过 `CGPreflightScreenCaptureAccess()` 检查，未授权时调用 `CGRequestScreenCaptureAccess()` 触发一次系统提示。
- **应用顺序**：系统没有公开 API 直接读取 `Command + Tab` 的 MRU 顺序，这里通过 `NSWorkspace` 的“应用激活”通知维护最近使用列表（并持久化到 UserDefaults），启动时结合当前屏幕可见窗口顺序做种子排序。日常使用下与系统 `Command + Tab` 基本一致。
- **切换应用**：macOS 14+ 使用 `NSWorkspace.openApplication(configuration.activates = true)`，旧系统回退到 `NSRunningApplication.activate(options:)`。
- **快捷键应用切换**：使用 Carbon `RegisterEventHotKey` 注册全局热键（默认 `⌥Tab`，无需辅助功能权限）；面板打开期间临时注册 `⌥数字 1–9` 与 `ESC` 热键，关闭后立即注销；通过 `CGEventSource.flagsState` 轮询物理修饰键状态，松开 `⌥` 即提交所选应用。快捷键配置与 SnapBar 一致：录制按钮、`Delete` 清除、`ESC` 取消、修饰键校验（普通键需带修饰键，`F1`–`F20` 可单键）、冲突检测、恢复默认、JSON 持久化。
- **接管 ⌘Tab**：`CommandTabInterceptor` 用 `CGEvent.tapCreate`（`.cgSessionEventTap` + `.headInsertEventTap` + `.defaultTap`）在系统之前拦截键盘事件，命中 `⌘Tab` / `⌘⇧Tab` 时**返回 `nil` 把事件吞掉**，因此系统自带的应用切换器不会弹出；回调里只把“按下 / 松开”派发到主队列，不做界面操作（避免回调超时被系统禁用 tap），并在 `tapDisabledByTimeout` / `tapDisabledByUserInput` 时立即重新启用。切换会话与 `⌥Tab` 共用同一套状态机（`openSwitcherSession`，用 `target` 区分显示在顶部浮框还是屏幕正中间），松开 `⌘` 即提交，临时数字热键带 `⌘` 修饰键。权限用 `AXIsProcessTrusted()` / `CGPreflightListenEventAccess()` 检查，未授权时调用 `AXIsProcessTrustedWithOptions` 与 `CGRequestListenEventAccess()` 触发一次系统提示，授权后点“重新检查”即启动，无需重启。浮框隐藏、开关关闭、录制快捷键期间都会放行按键。
- **悬停数字键切换**：鼠标悬停展开面板期间，额外通过 `RegisterEventHotKey` 临时注册无修饰键的数字 `1`–`9`，按下即切换到对应编号应用；收起 / 隐藏时立即注销，因此隐藏状态下按数字不产生任何操作。进入 `⌥Tab` 快捷键会话时会先注销这组悬停数字键，改由 `⌥数字` 接管。
- **剪贴板面板**：`ClipboardStore` 每 0.35 秒轮询 `NSPasteboard.general.changeCount`，把每次复制的内容（文本 / 图片 / 文件 / 其他）按原始 pasteboard 类型整体保存为内存条目（最多 9 条，去重时移到最前）。`ClipboardListView` 顶部是四等分分类栏，下面按条目类型渲染文本行或图片预览行；每行左侧是圆形序号徽章（`17pt` 等宽数字、白色描边），正文从徽章右侧开始。按顶部浮框快捷键打开的是剪贴板时，会话内的 Tab 不再切换条目，而是调用 `cycleClipboardCategory()` 在「全部 → 文本 → 图像 → 文件 → 全部」之间循环，切分类后重建可见列表、重置选中第 1 条、按新数量重新注册数字热键并动画调整窗口高度。
- **动态小眼睛**：两个 `CALayer` 由 30fps `Timer` 驱动状态机，只在“小眼睛”模式可见时运行；时间模式下定时器关闭，不额外占用 CPU。
- **屏幕正中间面板**：`CenterSwitcherPanel` 是一个独立的 `NSPanel`（无边框、不激活、层级与顶部浮框一致），按内容尺寸在主屏幕正中居中；`SwitcherListView` 负责条目布局（横向一排卡片 / 纵向「缩略图 + 应用名」列表），顶部浮框与居中面板共用。⌘Tab 会话期间鼠标在面板里移动会跟随高亮（鼠标不动时不覆盖键盘选择），鼠标点击卡片同样直接切换。
- **设置持久化**：显示模式、“显示秒数”、“背景不透明度”、“是否接管 ⌘Tab”以及顶部 / 中间两个排列方式保存在 UserDefaults，并通过 `NotificationCenter` 通知浮框实时刷新；快捷键配置保存在 `~/Library/Application Support/EyeBar/hotkeys.json`；登录自启状态由系统（`SMAppService.mainApp.status`）保存。
- **多显示器**：浮框固定显示在主屏幕顶部居中。

## 目录结构

```
EyeBar/
├── Sources/
│   ├── main.swift                     # 程序入口（accessory 模式，无 Dock 图标）
│   ├── AppDelegate.swift              # 菜单栏图标与菜单
│   ├── BarPanel.swift                 # 浮动窗口（不激活、置顶、全屏可见）
│   ├── BarController.swift            # 定位、时钟、悬停/展开/收起、窗口帧动画、快捷键切换、设置联动
│   ├── BarContentView.swift           # 浮框内容布局（时钟、动态小眼睛、预览卡片行）
│   ├── EyesView.swift                 # 动态小眼睛（眨眼、目光、变形、歪头）
│   ├── AppIconView.swift              # 单个应用条目（卡片 / 纵向行两种样式，预览图、居中图标、编号、悬停高亮）
│   ├── AppListProvider.swift          # Cmd+Tab 顺序的 MRU 应用列表 + 可见窗口 ID
│   ├── WindowPreviewProvider.swift    # ScreenCaptureKit 窗口预览图抓取 / 缓存 / 权限检查
│   ├── AppActivator.swift             # 前台应用切换
│   ├── ClipboardStore.swift           # 剪贴板历史（轮询变化、只存内存、最多 9 条）
│   ├── ClipboardListView.swift        # 剪贴板面板（顶部分类栏 + 文本行 / 图片预览行）
│   ├── ClipboardPaster.swift          # 模拟 ⌘V 粘贴到当前应用
│   ├── HotKey.swift                   # 快捷键配置/录制校验/冲突检测/持久化/Carbon 全局热键
│   ├── CommandTabInterceptor.swift    # 事件拦截接管 ⌘Tab（吞掉按键，阻止系统切换器）
│   ├── CenterSwitcherPanel.swift      # 屏幕正中间的 ⌘Tab 切换面板
│   ├── SwitcherListView.swift         # 应用条目列表（横向卡片 / 纵向缩略图 + 应用名）
│   ├── SwitcherMetrics.swift          # 卡片与纵向行的几何常量
│   ├── AppSettings.swift              # 接管 ⌘Tab 开关 + 排列方式 + 顶部展开内容 + 登录自启（SMAppService）
│   ├── DisplaySettings.swift          # 显示模式 / 显示秒数 / 背景不透明度设置与持久化
│   └── SettingsWindowController.swift # 设置窗口（界面外观 / 快捷键 / 权限 / 通用 四组）
├── Resources/
│   ├── Info.plist
│   └── AppIcon.icns
├── Tools/
│   └── make_icon.swift                # 生成应用图标的脚本
├── docs/                              # 界面预览截图
├── build.sh / run.sh / install.sh
└── README.md
```

## 调试环境变量

仅开发验证时使用：

| 变量 | 作用 |
| --- | --- |
| `EYEBAR_DEBUG=1` | 向 stderr 输出展开/收起调试日志 |
| `EYEBAR_DEBUG_HOLD_EXPANDED=1` | 强制保持展开状态（截图用） |
| `EYEBAR_DEBUG_HOVER=n` | 配合上一项，强制高亮第 n 个图标 |
| `EYEBAR_DEBUG_OPEN_SETTINGS=1` | 启动后自动打开设置窗口（截图用） |
| `EYEBAR_DEBUG_SWITCHER_TEST=cycle` | 自动打开应用切换面板，循环选择两次后取消（验证键盘切换状态） |
| `EYEBAR_DEBUG_SWITCHER_TEST=digit` | 自动打开应用切换面板并模拟按数字键 3 立即切换 |
| `EYEBAR_DEBUG_SWITCHER_TEST=hoverdigit` | 鼠标悬停展开后模拟按数字键 2 立即切换（验证悬停数字键路径） |
| `EYEBAR_DEBUG_SWITCHER_TEST=cmdtab` | 模拟 `⌘Tab` 打开居中面板，向后 2 次、向前 1 次后取消（验证 ⌘Tab 会话逻辑） |
| `EYEBAR_DEBUG_SWITCHER_TEST=centerhold` | 打开居中面板并保持（截图用，不自动取消） |
| `EYEBAR_DEBUG_SWITCHER_TEST=clipdigit` | 等 4 秒（期间可手动复制内容）后打开剪贴板面板并按数字键 3 |
| `EYEBAR_DEBUG_SWITCHER_TEST=cliptab` | 等 6 秒后打开剪贴板面板并模拟按 2 次 Tab 循环分类，保持展开（截图用） |
| `EYEBAR_DEBUG_CLIP_CATEGORY=text\|image\|file` | 启动 5 秒后把剪贴板面板切到指定分类（截图用） |
| `EYEBAR_DEBUG_SKIP_PERMISSION_PROMPT=1` | 启动时不弹出辅助功能 / 输入监控授权提示（调试副本用，避免污染授权列表） |

## 卸载

- 删除 `/Applications/EyeBar.app`（或 `build/` 目录）即可；
- 清理偏好：`defaults delete com.eyebar.EyeBar`（会同时清除显示设置与最近应用历史）；
- 清理快捷键配置：删除 `~/Library/Application Support/EyeBar/hotkeys.json`；
- 关闭登录自启：在 EyeBar 设置页面取消勾选，或在“系统设置 → 通用 → 登录项与扩展”里移除；
- 如已授权屏幕录制 / 辅助功能 / 输入监控，可在“系统设置 → 隐私与安全性”对应条目中移除 EyeBar；
- 也可以用命令重置授权：`tccutil reset ScreenCapture com.eyebar.EyeBar`、`tccutil reset Accessibility com.eyebar.EyeBar`、`tccutil reset ListenEvent com.eyebar.EyeBar`。
