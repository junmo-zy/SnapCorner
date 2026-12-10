# SnapCorner for macOS

<img src="./SnapCorner/Resources/Assets.xcassets/AppIcon.appiconset/icon_128x128.png" width="96" alt="SnapCorner">

默认按 **F1** 开始截图，拖动鼠标框选矩形。可以在「设置 → 快捷键」把截屏改为 **⌘1**。选区开始前按 **空格** 可切换为窗口选择，再按一次切回矩形。「设置 → 截图 → 默认选区」可更改以后每次截图的起始模式。

每次开始截图，编辑工具栏「×」右侧都默认选中矩形。右键点击图标可选择椭圆、直线等工具，图标会随之改变。本次截图中，左键点击该图标即可使用它显示的工具。

*A native macOS screenshot, annotation, pin, OCR, scrolling-capture and recording tool.*

SnapCorner 是 sniplite 的原生 macOS 重写版。原版是 Windows 上用汇编和 C 写的小工具；这一版用 **Swift + SwiftUI + AppKit** 重写，不套壳、不依赖 Windows 程序。

它不是只有“截屏 + 贴图”两个按钮。选区完成之后，工具栏、属性栏、标注、OCR、长截图和录屏都已经在同一块画布上。

## 先看真实界面

<a href="./docs/images/capture-select.png"><img src="./docs/images/capture-select.png" width="100%" alt="选择窗口：放大镜显示像素与颜色，悬停窗口自动高亮"></a>
<p align="center"><sub>默认拖拽框选矩形。选区开始前按空格可切换到窗口选择，此时可用滚轮切换候选窗口。</sub></p>

<a href="./docs/images/capture-edit.png"><img src="./docs/images/capture-edit.png" width="100%" alt="标注编辑器：矩形、箭头、文字、序号、颜色、线宽与撤销都在选区下方"></a>
<p align="center"><sub>选区下方就是完整编辑器：12 种工具、颜色盘、线宽、填充、撤销/重做。</sub></p>

<details>
<summary><strong>更多界面：OCR、录屏、设置</strong></summary>
<br>

<table>
<tr>
<td width="50%"><img src="./docs/images/ocr.png" alt="OCR 面板：识别文字和表格，可复制为纯文本或 Markdown"></td>
<td width="50%"><img src="./docs/images/settings.png" alt="SnapCorner 设置窗口：语言、外观、启动、贴图、快捷键、录屏和 OCR"></td>
</tr>
<tr>
<td><sub>Vision 离线 OCR：文字、表格、Markdown。</sub></td>
<td><sub>设置：8 种语言、快捷键、录屏、OCR、权限。</sub></td>
</tr>
</table>

<p align="center"><img src="./docs/images/recording.png" width="100%" alt="录屏栏：MP4/GIF、帧率、声音、指针、点击高亮、倒计时、开始与取消"></p>
<p align="center"><sub>录屏栏：格式、帧率、声音、指针、点击高亮、倒计时。</sub></p>
</details>

## 截完之后

- **F1 就绪** — 冻结全部显示器，拖拽框选，或按空格后点击窗口，选完直接进入编辑。
- **完整标注** — 矩形、椭圆、直线、箭头、画笔、记号笔、马赛克、文字、序号、聚光灯、放大镜；撤销/重做、拖拽移动、调整选区。
- **贴图** — 把截图或剪贴板图片钉在最上层。滚轮缩放、`⌃`+滚轮调透明度、双击关闭、Space 直接编辑。
- **离线 OCR** — 用 macOS 内置的 Vision 识别文字；表格按列拆分，可复制成 TSV 或 Markdown。无需下载额外模型。
- **长截图** — 自动滚动页面、检测重叠、逐帧拼接；可暂停、手动滚、随时完成。
- **录屏** — MP4（H.264）或 GIF；系统声音/麦克风、鼠标指针、点击高亮、3 秒倒计时、暂停、录制边框。
- **取色器** — 全屏放大镜，点击复制 `#RRGGBB` 或 `R, G, B`，Shift 切换。
- **8 种语言** — 简体中文、繁體中文、English、日本語、한국어、Français、Deutsch、Español。
- **无广告，无遥测。** 快捷键、文件名模板、保存目录、调色盘、开机启动都能改。

## 截图历史与重复截取

菜单栏的 **截图历史** 保留最近 100 条本地记录。选中记录可以复制、重新贴到屏幕或删除。在设置的「截图」页可以关闭后续记录。图片贴图保留原图和标注，按空格重新编辑时可以移动原来的矩形、箭头或文字。复制和导出的 PNG 只包含最终画面。

**截取上次区域** 会在原来的显示器和位置框好选区，方便连续截取同一块内容。两项操作都可以在「设置 → 快捷键」绑定；原先的截图快捷键仍从自由框选开始，框完默认矩形标注。

## 命令行截图

```sh
snip='/Applications/SnapCorner.app/Contents/MacOS/SnapCorner'
"$snip" capture --once
"$snip" capture --rect 120,80,600,400 --out ./detail.png
"$snip" capture --rect 120,80,600,400 --clip --pin
```

整屏截图跟随鼠标。矩形坐标从主显示器左上角按原生像素计算。输出可以是新 PNG 文件或已有目录，加 `--json` 可取得结构化结果。命令会交给本机 SnapCorner 执行，共用菜单栏应用的屏幕录制权限。

## 从 F1 到成品

<p align="center">
  <img src="./docs/images/pipeline.svg" width="100%" alt="四步流程：截取、选择、标注、输出到剪贴板/文件/贴图/OCR/长截图/录屏">
</p>

截屏使用 `ScreenCaptureKit`；编辑器和标注由 Core Graphics/AppKit 绘制；OCR 使用 Vision；长截图通过重叠检测拼接；录屏使用 ScreenCaptureKit + AVFoundation。没有后台服务，没有上传。

## 安装

支持 macOS 14 及以上版本，兼容 Apple 芯片和 Intel Mac。

1. [下载 SnapCorner 的 Mac 安装包](https://github.com/junmo-zy/SnapCorner/releases/latest/download/SnapCorner-macOS.zip)。
2. 解压后将 `SnapCorner.app` 拖入「应用程序」文件夹。
3. 打开 SnapCorner，从菜单栏开始截图。

发布包使用本地代码签名，未经 Apple 公证。

### 第一次运行要开权限

1. **屏幕录制**：第一次截屏时 macOS 会请求。允许后重启 SnapCorner。
2. **辅助功能**（可选）：识别界面元素、录屏时高亮鼠标点击。
3. **麦克风**（可选）：录屏时录入你的声音。

权限都在 **设置 → 高级 → 权限** 里能看到状态。屏幕录制权限在系统设置 **隐私与安全性 → 屏幕录制** 里管理。

## 常用快捷键

| 快捷键 | 操作 |
| --- | --- |
| `F1` | 截屏 |
| `⇧F1` | 快速截屏：鼠标所在屏幕直接存到保存目录 |
| `F3` | 贴图剪贴板里的图片或文字 |
| `⇧F3` | 隐藏/显示所有贴图 |
| `F4` | 截屏并识别文字 |
| `⇧F4` | 截屏并复制文字 |
| `⌃⇧R` | 录屏 |
| `⌘,` | 设置 |

<details>
<summary><strong>选区里的快捷键</strong></summary>

| 快捷键 | 操作 |
| --- | --- |
| `空格` | 创建选区前切换矩形框选和窗口选择 |
| `↩` / `⌘C` | 复制 |
| `⌘S` | 保存 |
| `⌘T` | 贴图 |
| `⌘O` | 识别文字 |
| `⇧⌘C` | 复制文字 |
| `⌘L` | 长截图 |
| `⌘R` | 输入位置和大小 / 预设尺寸 |
| `⌃⇧R` | 录屏栏 |
| `⌃⇧G` | GIF 录屏栏 |
| `⌘Z` / `⇧⌘Z` | 撤销 / 重做 |
| `⌘1` … `⌘9` | 矩形、椭圆、直线、箭头、画笔、记号笔、马赛克、文字、序号 |
| `C` | 复制鼠标下的颜色（选择阶段） |
| 方向键 / `WASD` | 移动 1 像素；按住 `⇧` 移动 10 像素 |
| `Esc` | 取消 / 离开编辑 |
| 右键 | 离开编辑 |
| 中键 | 贴图 |
| 滚轮 | 切换鼠标下的窗口 |

</details>

## 设置

- 配置文件：`~/Library/Application Support/sniplite/config.json`
- 默认保存到桌面，可改保存位置、文件名格式、应用名前缀。
- 「复制或贴图时同时保存」可以给每次输出留一份文件。
- 录屏有独立的保存目录和格式设置。
- 贴图默认置顶、允许贴文字、开机启动都能在常规页改。
- 支持 8 种界面语言和 8 色调色盘。

## 和 Windows 原版有什么不同

| | 原版 sniplite | 这个 macOS 版 |
| --- | --- | --- |
| 实现 | x86-64 汇编 + C | Swift + SwiftUI + AppKit |
| 截屏 | DXGI / GDI | ScreenCaptureKit |
| OCR | PaddleOCR 可选模块 | 系统 Vision，内置离线 |
| 录屏 | MP4 / WMV / GIF | MP4（H.264）/ GIF；WMV 是 Windows 编码，macOS 不支持 |
| 长图 | 自动滚动 + 拼接 | 自动滚动 + 拼接；结果进入结果窗口，可再“Edit image”标注 |
| 安装 | EXE / 便携版 | 通用 App / ZIP，本机固定签名 |
| 更新 | 应用内检查 GitHub Release | 在本机重新构建并替换应用 |

这是**功能对齐**的 macOS 实现，不是逐像素复刻 Windows 界面。原版的视觉语言、工具栏顺序、快捷键习惯和语言文本被尽量保留；具体绘制换成原生 AppKit/SwiftUI。

## 源码与构建

应用源码位于 `SnapCorner/`，测试位于 `Tests/`。构建命令、固定签名和工程结构见[本机构建](./docs/构建.md)。

## License

[许可证](./LICENSE)
