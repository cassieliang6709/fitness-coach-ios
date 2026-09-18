# Vance 设计规范（依据 Apple Human Interface Guidelines）

来源：<https://developer.apple.com/design/human-interface-guidelines>
抓取日期：2026-09-18。Layout 一页标注的更新日期是 2026-09-09，已包含 Liquid Glass。

本文分两部分：第一部分是苹果原文怎么说，第二部分是 Vance 现在违反了哪几条、改成什么。
每一条规则都注明出处页面，没有出处的是我的判断，会写明。

---

## 一、现在这个 UI 为什么显得丑

不是配色问题，是三件事叠加：

1. **正文字号比 iOS 标准小 3pt，而且不跟随系统字号。** 苹果规定 iOS 正文默认 17pt，最小 11pt。Vance 的列表标题是 14pt，副文案 11.5pt，分区标签 11pt——全部用 `.system(size:)` 写死。结果就是：密、挤、像网页后台，不像 iPhone app。这是"丑"的主要来源。
2. **所有颜色写死成浅色。** 没有深色模式，没有提高对比度模式，分隔线是自己调的 `0xE2E2E4` 而不是系统 `separator`。
3. **导航、标签栏、列表全是手写的。** 自己画的返回箭头、自己画的胶囊标签栏、自己画的 44pt 固定行高。手写就拿不到系统的材质、动效、无障碍行为，于是每一处都差一点，加起来就是"像素级的不对劲"。

换句话说：现在这套 UI 是**一个模仿 iOS 的自定义设计系统**，而模仿永远比不过原件。

---

## 二、苹果原文（已核对）

### 2.1 字体 Typography

> Follow the recommended default and minimum text sizes for each platform — for both custom and system fonts.

| 平台 | 默认字号 | 最小字号 |
| --- | --- | --- |
| iOS / iPadOS | **17 pt** | **11 pt** |

> In general, avoid light font weights. […] prefer Regular, Medium, Semibold, or Bold font weights, and avoid Ultralight, Thin, and Light.

> Minimize the number of typefaces you use, even in a highly customized interface.

> Consider using the built-in text styles. […] Using text styles with the system fonts also ensures support for Dynamic Type.

**iOS Dynamic Type，Large（系统默认档）**：

| Style | Weight | Size | Leading | 强调时的字重 |
| --- | --- | --- | --- | --- |
| Large Title | Regular | 34 | 41 | Bold |
| Title 1 | Regular | 28 | 34 | Bold |
| Title 2 | Regular | 22 | 28 | Bold |
| Title 3 | Regular | 20 | 25 | Semibold |
| Headline | Semibold | 17 | 22 | Semibold |
| Body | Regular | 17 | 22 | Semibold |
| Callout | Regular | 16 | 21 | Semibold |
| Subhead | Regular | 15 | 20 | Semibold |
| Footnote | Regular | 13 | 18 | Semibold |
| Caption 1 | Regular | 12 | 16 | Semibold |
| Caption 2 | Regular | 11 | 13 | Semibold |

最大的无障碍档（AX5）里 Body 会涨到 53pt。所以：

> Keep text truncation to a minimum as font size increases.

> Consider adjusting your layout at large font sizes. […] consider using a stacked layout where text appears above secondary items.

### 2.2 颜色 Color

> Make sure all your app's colors work well in light, dark, and increased contrast contexts. […] **Even if your app ships in a single appearance mode, provide both light and dark colors** to support Liquid Glass adaptivity.

> Avoid using the same color to mean different things.

iOS 的动态背景色分两套：**system** 和 **grouped**，各有 primary / secondary / tertiary 三级。用 grouped 那套（`systemGroupedBackground` 等）当页面是分组列表；否则用 system 那套。

前景色：`label` / `secondaryLabel` / `tertiaryLabel` / `quaternaryLabel` / `placeholderText` / `separator` / `opaqueSeparator` / `link`。

### 2.3 材质 Materials（Liquid Glass）

> Liquid Glass forms a distinct functional layer for controls and navigation elements — like tab bars and sidebars — that floats above the content layer.

> **Don't use Liquid Glass in the content layer.** […] Instead, use standard materials for elements in the content layer.

> Use Liquid Glass effects sparingly. Standard components from system frameworks pick up the appearance and behavior of this material automatically.

两个变体：**regular**（模糊并调整底层亮度，保证可读性，大多数系统组件用它）和 **clear**（高透明，只给浮在照片/视频上的组件用；底图偏亮时加 35% 的暗色压底）。

### 2.4 布局 Layout

> Differentiate controls from content. […] **Instead of applying a solid or semi-opaque background color beneath controls, use a scroll edge effect** to visually elevate controls above content.

> Group related items […] you might use negative space, container shapes, or separator lines.

> Use progressive disclosure to make layouts cleaner.

> Order content by relative importance. People […] view content in reading order.

> Determine layout based on size classes, not device type or orientation.

> Respect system-defined safe areas, margins, and guides.

### 2.5 标签栏 Tab bars

> Use a tab bar to support navigation, not to provide actions. […] If you need to provide controls that act on elements in the current view, use a toolbar instead.

> Make sure the tab bar is visible when people navigate to different sections.

> Include tab labels […] Use single words whenever possible.

> Consider using SF Symbols […] **Prefer filled symbols or icons for consistency with the platform.**

> Use a badge to indicate that critical information is available.

---

## 三、Vance 逐条对照与改法

### 3.1 字号：整体上调到系统档，并接入 Dynamic Type

`Theme.swift` 现在这样：

| 现在 | 值 | 对应的苹果 style | 应该是 |
| --- | --- | --- | --- |
| `rowTitle` | 14 medium | Body | **17 Regular** (`.body`) |
| `rowMeta` | 11.5 regular | Footnote | **13 Regular** (`.footnote`) |
| `sectionLabel` | 11 semibold | Footnote 强调 | **13 Semibold** (`.footnote.weight(.semibold)`) |
| `chipLabel` | 11 regular | Caption 1 | **12 Regular** (`.caption`) |
| `cardTitle` | 17 semibold | Headline | 17 Semibold (`.headline`) ✅ 已经对了 |
| `pageTitle` | — | Large Title | `.largeTitle` |

写法从 `.font(.system(size: 14, weight: .medium))` 换成 `.font(.body)`。
需要固定视觉大小的地方（比如数字进度）用 `.font(.body)` + `.monospacedDigit()`，不要退回写死 pt。

**连带必须改的**：`FineRow` 的 `.frame(height: 44)` 和 `.lineLimit(1)` 要去掉。
44pt 固定高度装不下 17pt 两行，苹果明确说了大字号下要让行长高、要避免截断。改成 `.padding(.vertical, 11)`，高度由文字决定。

### 3.2 颜色：换成语义色，补深色模式

| 现在 | 换成 |
| --- | --- |
| `Theme.mainText` (写死深灰) | `Color.primary` / `.label` |
| `Theme.secondaryText` | `Color.secondary` |
| `Theme.hairline` `0xE2E2E4` | `Color(uiColor: .separator)` |
| `Theme.background` (写死白) | `Color(uiColor: .systemBackground)` |
| `Theme.surface` | `Color(uiColor: .secondarySystemBackground)` |
| `Theme.border` | `Color(uiColor: .tertiaryLabel)` |

橙色 `0xF2560F` 保留，但**只作为 accent（可点的东西）**。现在它同时是：可点按钮、不可点的分区标签（今天）、装饰图标、选中态底色。苹果原话是"Avoid using the same color to mean different things"。

改法：
- 可交互 → 橙色
- 分区标签 → `.secondary`
- 动作示意图标 → `.secondary`，除非那一行可点

放进 Asset Catalog 做成 Color Set，配 Any / Dark 两组值。苹果说即使只发浅色也要补深色。

### 3.3 导航：换成系统 NavigationStack

删掉 `PageHeader`。它手写了标题、副标题、灰圆返回按钮，还要在每个页面 `.toolbar(.hidden, for: .navigationBar)` 把系统导航栏关掉。

换成：

```swift
.navigationTitle("今天")
.navigationBarTitleDisplayMode(.large)   // 根页面
.toolbar { ToolbarItem(placement: .topBarTrailing) { … } }
```

拿到的东西：滚动时大标题自动收成小标题、Liquid Glass 滚动边缘效果、系统返回手势、返回按钮长按显示层级、VoiceOver 的正确朗读顺序。这些全是现在手写版本没有的。

### 3.4 标签栏：换成 TabView

`CapsuleTabBar` 是自己画的浮动胶囊，`minWidth: 104`，选中填橙。

换成原生 `TabView`，SF Symbols 用填充版（`flame.fill` / `list.bullet.rectangle.fill` 已经是了）。

同时解决一个现在的结构问题：**开练按钮和标签栏叠在同一块底部区域**。按苹果的说法，标签栏管导航，动作要放 toolbar。所以：

- 标签栏 = 今天 / 我的计划（原生 TabView，自动 Liquid Glass）
- 开练 = 今天页内容区底部的 toolbar 按钮，或者内容流里的一个大按钮

### 3.5 底部栏：去掉实色垫底

`BottomBar` 现在是 `Divider()` + `Theme.background` 实色。苹果 Layout 页原话就是不要这么做——要用 scroll edge effect 让控件浮在内容之上。

```swift
.safeAreaInset(edge: .bottom) { … }   // 系统自动处理边缘效果
```

或者直接用 `.toolbar` 放主按钮。

### 3.6 列表：换成 List

`FineList` + `FineRow` 手写了分隔线、行高、点击区域，还修过一个"分隔线画在容器上、点第一行触发第二行"的 bug。

换成 `List` + `.listStyle(.insetGrouped)`：分隔线、缩进、滑动删除、选中高亮、Dynamic Type 自动长高、键盘导航，全部免费，而且和系统设置 app 长得一样。

器材清单尤其应该是 `List` + `Section`，每行一个 `Toggle` 或 `.selectionDisabled(false)` 的多选。现在是手写的圆圈 + "没有"文字。

### 3.7 图片区

动作插画是这个 app 唯一的差异化资产，保留并放大。在 HIG 的框架里它属于 content layer，用 `Color(uiColor: .secondarySystemBackground)` 垫底，不要用 Liquid Glass。

---

## 四、改动顺序与状态

全部已完成（2026-09-18）。

1. ✅ **Theme 换字号 + 语义色**。所有 `Font.system(size:)` 换成系统 text style，所有写死的 hex 换成语义色或 `Color.dynamic(light:dark:)`。`FineRow` 去掉 `frame(height: 44)` 和 `lineLimit(1)`，改成 `padding(.vertical, 11)` + `minHeight`。
2. ✅ **NavigationStack + navigationTitle**。`PageHeader` 仍然是个 view、16 个调用点一行没改，但它现在不画任何东西，只挂 `.navigationTitle` / `.toolbar` / `.navigationBarTitleDisplayMode`。`MobileAppShell` 不再 `.toolbar(.hidden, for: .navigationBar)`。
   - 踩到一个坑：modifier 挂在没有内容的 `Group` 上会被 SwiftUI 丢掉。表现是页面有返回按钮但没有标题。解决办法是挂在 `Color.clear.frame(height: 0)` 上。
3. ✅ **TabView 替换 CapsuleTabBar**。开练挪到今天页自己的 `.safeAreaInset(edge: .bottom)`，标签栏只管导航。
   - 第二个坑：`TabView` 里面的 `.navigationTitle` 不会传到外层 `NavigationStack`。导航栏配置要挂在 `TabView` 本身上。
4. ✅ **List + insetGrouped**。器材清单整页换成真 `List` + `Section`（header 带计数、footer 带说明）。`FineList` 保留，但改成画 inset grouped 的样子（`secondarySystemGroupedBackground` 卡片 + 缩进分隔线）——它被用在 `PageScroll` 里面，`List` 不能嵌在 `ScrollView` 里。
5. ✅ **深色模式**。`Info.plist` 的 `UIUserInterfaceStyle` 从 `Light` 改成 `Automatic`，`RootView` 去掉 `.preferredColorScheme(.light)`。锁死浅色正是 Theme 里能塞满浅色字面量而没人发现的原因。

---

## 五、这份文档没有覆盖的

- **具体的间距数值**。苹果不公布通用 8pt 网格，它给的是 layout guide 和 safe area，让系统算。所以规则是"用 `.padding()` 不带参数、用 `Spacer()`、用 `List` 自带的边距"，而不是背一套数字。
- **Liquid Glass 的自定义用法**。原文说得很清楚：系统组件自动就有，自定义控件要克制。所以这份方案的策略是尽量用系统组件，而不是自己实现玻璃效果。
- **动效**。HIG 的 Motion 一页没抓，现在 app 里的动画（0.18~0.25s easeInOut）没有明显问题，优先级低。
