# Nib — macOS 本地输入助手 设计文档

**日期**：2026-04-22
**状态**：Design approved, pending implementation plan
**前身**：menubar-translator（macOS 本地翻译器）
**灵感来源**：Google AI Edge Eloquent（iOS 本地语音输入助手，2026-04-06 发布）

---

## 1. 背景与动机

### 1.1 原产品定位的问题

`menubar-translator` 在 Phase 0/1 跑通了 macOS 菜单栏翻译器的 MVP（Ollama + Gemma 4 E4B、全局快捷键、浮窗结果）。但"本地翻译器"作为品类已高度拥挤：DeepL / Google Translate / 大量 Mac 小工具都在抢这块。独立开发者用 4B 模型做翻译也是"牛刀杀鸡"——本地小模型能做的事比翻译多得多。

### 1.2 Eloquent 的启示

Google 2026-04-06 在 iOS 上静悄悄发布了 AI Edge Eloquent——本地 Gemma 驱动的语音输入助手。核心 insight：

- **产品方程**：捕获动作（speech）→ 原始脏输出（带 um/uh 的逐字稿）→ 本地模型 refine（清理+重塑）→ 多种 variant（formal/short/long/bullets）→ 替换系统级入口（系统 dictation）
- **关键认知**：本地小模型最适合的不是"从零生成"，而是"对已有内容做特定的变形"。Gemma 级别模型做 refine 层是甜区，做大段生成是浪费。
- **positioning**：offline-first + 免费无限 + 数据不离机 = 差异化壁垒

### 1.3 重定位的核心判断

**把 menubar-translator 重新设计为 macOS 本地输入助手 Nib**。翻译从产品核心降级为**一种 intent**，与 polish / formalize / shorter / key point / long 同级。

**为什么是"输入助手"而不是"写作助手"**：

| | 写作助手 | 输入助手（Nib 选这个） |
|---|---|---|
| 目标用户 | 写长文的人 | 所有 Mac 用户（邮件、Slack、微信、commit、评论） |
| 触发频次 | 每天几次 | 每天几十次 |
| 竞品密度 | 拥挤（Grammarly、Notion AI、Writing Tools） | 几乎空白 |
| 和 Eloquent 对齐度 | 中 | 高（Eloquent 本质就是语音输入助手） |

---

## 2. 产品定位

### 2.1 一句话定位

**Nib —— macOS 本地输入助手。选中文字 → 本地 AI 加工 → 插回光标。**

**核心价值主张**："在任何 Mac 应用的输入框里，快速把选中文字变成你想要的样子——全本地、不联网、免费无限额。"

### 2.2 核心心智

> "我选中的文字要变成另一种样子。"

不是"我要翻译"，不是"我要写作"，而是"已有的文字不对路，让 AI 帮我重塑一下"。

### 2.3 产品名

- App 显示名：**Nib**
- 含义：笔尖 —— 暗示"输入的最前端工具"，极简、工匠感、苹果风
- Bundle identifier 建议：`com.beemwork.nib`
- Git repo：保留 `menubar-translator`（改名成本高、无收益）
- Xcode project：改名为 `Nib`

### 2.4 承继 / 放弃

| 原有资产 | Nib v1 处理 |
|---|---|
| Ollama 本地推理链路 | ✅ 继承（v1 主 backend） |
| 全局快捷键机制 | ✅ 继承并扩展（支持多 hotkey） |
| 选区读取 | ✅ 继承 |
| 浮窗结果展示 | ⚠️ 重新设计（Pill 浮层替代） |
| 翻译 prompt 工程 | ✅ 迁移为 TranslateHandler 的模板 |
| 翻译作为产品核心 | ❌ 降级为一种 intent |
| 菜单栏翻译器叙事 | ❌ 全替换成输入助手叙事 |

---

## 3. 设计哲学

### 3.1 Eloquent 产品方程在 Nib 的映射

| Eloquent (iOS) | Nib (macOS) |
|---|---|
| 捕获：语音 | 捕获：**选区文字**（v1）/ 语音 + 其他（v2+） |
| 原始脏输出：逐字稿带 um/uh | 原始脏输出：风格不对 / 太长 / 外语看不懂 的选区 |
| refine 层：本地 Gemma 清理 | refine 层：本地 Gemma + intent handler |
| 多 variant：formal/short/long/bullets | 多 intent：translate/polish/formalize/shorter/keyPoint/long |
| 入口：取代系统 dictation | 入口：补 macOS Writing Tools 没覆盖的场景 |

### 3.2 设计原则

1. **选区是最成熟的捕获 primitive**：macOS 上用户天然会 Cmd+A / Cmd+C / Shift+箭头，不需要创造新习惯。
2. **反馈必须可见**：本地推理有延迟（首次加载模型秒级），用户按下快捷键后**必须**立刻有视觉反馈，否则会怀疑"它跑了没"。
3. **错误不破坏用户状态**：失败不碰原选区、不污染剪贴板、超时主动放弃。
4. **隐私是卖点不是附赠**：无联网路径、无埋点上传用户输入内容、可审计。
5. **YAGNI**：v1 严格聚焦选中后加工，生成模式 / 语音 / OCR / 个性字典全部 v2+。

---

## 4. 核心交互：三层渐进

三层共用同一个选区捕获源和同一个 IntentEngine，差别只在 UI 呈现粒度。用户按场景挑不同入口。

### 4.1 第 1 层：Instant Mode（极速替换，~80% 使用量）

**用户流（按下到完成 ≤ 1.5 秒）**：

1. 用户在任意 app 内选中文字
2. 按绑定到某 intent 的 hotkey（例：⌥⇧T = Translate）
3. 模型跑完 → 直接替换选区
4. 反馈：菜单栏 Nib 图标脉冲 3 次 + 可选完成音

**配置**：
- 每个 intent 可独立绑定一个 hotkey
- 默认只给 Translate 预置 ⌥⇧T，其他 intent 由用户在 Settings 配置
- 未绑定 hotkey 的 intent 只能通过胶囊/面板触发

**错误保护（关键）**：
- 模型失败 → 原选区不动、剪贴板不改
- 超时 10s → 主动放弃、菜单栏图标红色闪 1s
- 用户可在 Settings 改结果交付方式：replace 选区 / copy 到剪贴板 / 两者

### 4.2 第 2 层：胶囊浮层（Pill，~15% 使用量）

**用户流**：

1. 用户选中文字
2. 按主快捷键（默认 ⌥⇧Space）
3. 屏幕上浮出一个胶囊窗口（宽 420 × 高 56，初始大小，可展开）
4. 胶囊显示状态流：`listening → thinking → ready`
5. Ready 后显示结果预览 + intent 切换 pills + 键盘 hint
6. Enter 插入 / Esc 关闭 / Tab 切换 intent / Cmd+C 复制

**胶囊视觉结构**：

```
┌───────────────────────────────────────────────────────┐
│ ◉ Thinking…                                            │ ← 处理中状态
└───────────────────────────────────────────────────────┘

┌───────────────────────────────────────────────────────┐
│ ✓ "Your polished text appears here, truncated if…"    │ ← Ready，结果预览
│ [Translate] [Polish] [Formal] [Shorter] [KP] [Long]   │ ← intent pills
│ ↵ Insert    ⎋ Close    ⌘C Copy                         │ ← 键盘 hint
└───────────────────────────────────────────────────────┘
```

**定位策略（智能跟随鼠标）**：

- **判断**：按下快捷键瞬间读 `NSEvent.mouseLocation`
- **如果鼠标落在当前 key window frame 内** → 胶囊出现在鼠标右下 20px 处
- **如果鼠标不在 key window 内**（多屏幕、鼠标漂在别处）→ fallback 到 key window 底部中央
- **边缘 clamp**：胶囊离屏幕边缘 <20px 自动反向
- **位置在快捷键瞬间定格**，不追随鼠标后续移动（避免晕屏）

**状态反馈（胶囊内）**：

| 状态 | 视觉 |
|---|---|
| `listening` | 左侧圆点蓝色呼吸（0.8s 周期） |
| `thinking` | 圆点蓝色快速脉冲（0.4s 周期）+ "Thinking…" 文字 |
| `ready` | 圆点绿色稳态 + 结果文字渐入（0.2s） |
| `error` | 胶囊整体红色边框 + 水平抖动 1 次 + 1s 后复位 |

### 4.3 第 3 层：展开面板（Panel，~5% 使用，品牌脸面）

**触发**：
- 胶囊右上角点"展开"按钮
- 或独立快捷键（默认 ⌥⇧Return）

**用户流**：
- 弹出 640×480 NSWindow（不是全屏、可拖动）
- 上半：原选区 / 输入区 + intent 选择器
- 下半：结果区（可编辑、可重 roll、可对比上一次）
- 侧边：最近历史（本地 SQLite / 文件，最多 50 条）

**V1 Panel 最小功能**：
- 看当前选区
- 选 intent 出结果
- 重 roll 按钮
- 最近 20 条历史列表
- 不做：多 variant 并排、草稿编辑、prompt 自定义

### 4.4 三层共享的 Intent 体系

| Intent | 中文 | 默认 hotkey | v1 必做 |
|---|---|---|---|
| Translate | 翻译 | ⌥⇧T | ✅ |
| Polish | 清理润色 | 用户配 | ✅ |
| Formalize | 改正式 | 用户配 | ✅ |
| Shorter | 压缩 | 用户配 | ✅ |
| Key Point | 提炼要点 | 用户配 | ✅ |
| Long | 扩写 | 用户配 | ✅ |

**共 6 个 intent**。每个 intent = prompt 模板 + 参数 schema + 后处理规则。

### 4.5 跨层反馈的统一语言

所有层使用同一组状态名和视觉语汇：

| 状态 | Instant（菜单栏图标） | 胶囊（左侧圆点） | 面板（结果区） |
|---|---|---|---|
| `idle` | 灰色常态 | 不可见 | 空 |
| `listening` | — | 蓝色呼吸 | — |
| `thinking` | 灰色脉冲 0.6s | 蓝色脉冲 0.4s | 骨架屏 |
| `ready` | 绿色闪 0.3s | 绿色稳态 | 结果渐入 |
| `error` | 红色 1s | 抖+红边 1s | 红色 banner |

音效（可在 Settings 关闭）：`ready.aiff`（短叮）、`error.aiff`（低哒）。

---

## 5. 架构设计

### 5.1 核心抽象：三层解耦

现有 `TranslationEngine` protocol 将"推理后端"和"翻译任务"耦合。重定位要求解耦，否则每加一个 intent 就改一次后端。

```
┌──────────────────────────────────────────────────┐
│  IntentEngine                                     │  ← 协调层
│  IntentRequest → IntentHandler → InferenceBackend│
│                                 → IntentResult   │
└────────────┬───────────────┬─────────────────────┘
             │               │
    ┌────────▼────────┐  ┌───▼─────────────────┐
    │ IntentHandler   │  │  InferenceBackend   │
    │  prompt 模板    │  │  裸推理，prompt 进  │
    │  后处理规则     │  │  文本出             │
    └─────────────────┘  └─────────────────────┘
    Translate / Polish    Ollama / MLX / LlamaCpp
    Formalize / Shorter
    KeyPoint / Long
```

**好处**：
- 加 intent 只写新 handler，不碰 backend
- 换 backend（Ollama → MLX → XCFramework）不碰任何 handler
- 单元测试：Mock backend + 每个 handler 独立测 prompt 正确性

### 5.2 核心类型定义（示意）

```swift
// Services/Intent/Intent.swift
enum Intent: String, Codable, CaseIterable {
    case translate, polish, formalize, shorter, keyPoint, long
}

// Services/Intent/IntentRequest.swift
struct IntentRequest {
    let intent: Intent
    let input: String
    let sourceLanguage: String?       // 翻译等场景用
    let targetLanguage: String?
    let targetStyle: String?          // Formalize 场景用
    let deliveryMode: DeliveryMode    // replace/insert/copy
    let contextApp: String?           // 前台 app bundle id，v2 感知用
}

// Services/Intent/IntentResult.swift
struct IntentResult {
    let intent: Intent
    let output: String
    let latencyMs: Int
    let backend: String               // "ollama:gemma4:e4b"
    let tokenCount: Int?
}

// Services/Intent/Handlers/IntentHandler.swift
protocol IntentHandler {
    var intent: Intent { get }
    func buildPrompt(for request: IntentRequest) -> InferencePrompt
    func postprocess(raw: String, for request: IntentRequest) -> String
}

// Services/Inference/InferenceBackend.swift
protocol InferenceBackend {
    var identifier: String { get }    // "ollama:gemma4:e4b"
    func infer(prompt: InferencePrompt) async throws -> InferenceRawResult
}

// Services/Intent/IntentEngine.swift
protocol IntentEngine {
    func execute(_ request: IntentRequest) async throws -> IntentResult
}
```

### 5.3 现有代码迁移映射

| 现有 | 重命名/重构后 | 动作类型 |
|---|---|---|
| `TranslationEngine` (protocol) | 拆成 `IntentEngine` + `IntentHandler` + `InferenceBackend` | 重写 |
| `TranslationRequest` | `IntentRequest`（加 intent 字段） | 改名+扩展 |
| `TranslationResult` | `IntentResult` | 改名 |
| `OllamaTranslationEngine` | `OllamaBackend`（只做裸推理，不懂翻译） | 降级+瘦身 |
| `MockTranslationEngine` | `MockBackend` | 改名 |
| `EngineFactory` | 拆成 `BackendFactory` + `IntentRegistry` | 拆 |
| `TranslationTriggerCoordinator` | `IntentTrigger`（按 hotkey 路由到 intent） | 改名+扩展 |
| `TranslationModels.swift` | `IntentModels.swift` + `InferenceModels.swift` | 拆 |
| `LlamaCppTranslationEngine.swift` | `LlamaCppBackend.swift`（仍不编译，保留） | 改名 |
| 当前翻译行为 | `TranslateHandler` + `OllamaBackend` 串起来 | 行为等价 |

**原则**：重构不改变用户能感知到的翻译功能。现有翻译路径是新架构的一个 instance，行为保持 100% 等价。

### 5.4 目标目录布局

```
app/Sources/
├── App/
│   └── AppModel.swift
├── Features/
│   ├── MenuBar/
│   │   └── MenuBarContentView.swift        (改菜单文案)
│   ├── Pill/                                ★ NEW
│   │   ├── PillWindow.swift                 (NSWindow 子类, borderless floating)
│   │   ├── PillView.swift                   (SwiftUI 内容)
│   │   ├── PillPositioner.swift             (智能定位)
│   │   └── PillState.swift                  (状态机)
│   ├── Panel/                               ★ NEW (v1 简版)
│   │   └── PanelView.swift
│   └── Settings/
│       └── SettingsView.swift               (加 intent hotkey 配置区)
├── Services/
│   ├── Hotkey/
│   │   ├── HotkeyManager.swift              (扩展支持多 intent 绑定)
│   │   └── IntentTrigger.swift              (原 TranslationTriggerCoordinator)
│   ├── Selection/
│   │   └── SelectionReader.swift
│   ├── Intent/                              ★ NEW
│   │   ├── Intent.swift                     (enum)
│   │   ├── IntentRequest.swift
│   │   ├── IntentResult.swift
│   │   ├── IntentEngine.swift               (protocol + default impl)
│   │   ├── IntentRegistry.swift             (intent → handler 映射)
│   │   └── Handlers/
│   │       ├── IntentHandler.swift
│   │       ├── TranslateHandler.swift
│   │       ├── PolishHandler.swift
│   │       ├── FormalizeHandler.swift
│   │       ├── ShorterHandler.swift
│   │       ├── KeyPointHandler.swift
│   │       └── LongHandler.swift
│   ├── Inference/
│   │   ├── InferenceBackend.swift           ★ NEW protocol
│   │   ├── OllamaBackend.swift              (原 OllamaTranslationEngine 瘦身)
│   │   ├── MockBackend.swift                (原 MockTranslationEngine)
│   │   ├── LlamaCppBackend.swift            (保留文件, 不编译)
│   │   └── BackendFactory.swift             (原 EngineFactory)
│   ├── Feedback/                            ★ NEW
│   │   ├── FeedbackCoordinator.swift        (统一状态源)
│   │   └── MenuBarIconState.swift
│   └── Telemetry/                           ★ NEW (承诺项)
│       └── TelemetryClient.swift
└── Resources/
    ├── IntentPrompts.json                   (6 intent 的 prompt 模板)
    └── Sounds/
        ├── ready.aiff
        └── error.aiff
```

### 5.5 Pill 窗口技术实现要点

- **类型**：`NSPanel` 子类（`.nonactivatingPanel`，不抢焦点）
- **风格**：borderless, floating level, translucent material (`.hudWindow` or `.popover`)
- **生命周期**：按快捷键触发时创建，关闭时销毁；避免常驻内存
- **键盘响应**：尽管不抢焦点，需要在 panel 内部装 local monitor 捕获 Enter/Esc/Tab/Cmd+C
- **动画**：状态切换用 SwiftUI `.animation(.easeInOut(duration: 0.2))`
- **位置算法**：`PillPositioner.place(at mouseLocation, keyWindow, screen)` → `CGRect`

### 5.6 Intent Prompt 模板管理

所有 6 个 intent 的 prompt 模板集中在 `Resources/IntentPrompts.json`：

```json
{
  "translate": {
    "system": "You are a professional translator.",
    "template": "Translate the following text from {source} to {target}. Preserve tone. Output only the translation.\n\n{input}"
  },
  "polish": {
    "system": "You improve text clarity and correctness without changing meaning.",
    "template": "Clean up typos, punctuation, and awkward phrasing in this text. Keep the original language, tone, and length.\n\n{input}"
  },
  "formalize": { ... },
  ...
}
```

好处：
- 改 prompt 不重编
- 可在 Settings 里让高级用户查看 / 导出（后续）
- 便于多语言 prompt 变体管理

---

## 6. V1 Scope

### 6.1 必做

- ✅ 架构重构（三层解耦）
- ✅ 6 个 intent handlers（Translate / Polish / Formalize / Shorter / Key Point / Long）
- ✅ Instant Mode（带图标反馈）
- ✅ 胶囊浮层（智能跟随鼠标 + 完整状态反馈）
- ✅ 展开面板简版（看选区 + 选 intent + 重 roll + 最近历史）
- ✅ 多 hotkey 绑定 UI（Settings）
- ✅ Telemetry（TelemetryDeck 接入 + 核心事件）
- ✅ 品牌落地（App 名、icon、文案全改 Nib）

### 6.2 不做（v1 明确排除）

- ❌ 语音输入（Whisper.cpp）→ v2
- ❌ OCR 截图输入 → v2（承诺项保留）
- ❌ XCFramework / MLX 原生推理 → v2+（仍用 Ollama）
- ❌ 生成模式（选中前输入）→ v2
- ❌ 个性字典 / 记忆 → v2
- ❌ 系统音频捕获 / 会议纪要 → 未来
- ❌ 多 variant 并排展示 → v2
- ❌ 自定义 prompt / rewrite intent → v1.5
- ❌ Ghost Text / Copilot 模式 → 可能永远不做
- ❌ App Store 上架 → 仍依赖 Ollama 外部进程，v2+
- ❌ 云端 escape valve（optional cloud polish）→ v2+

### 6.3 承诺项处理

| 承诺项 | v1 内处理 |
|---|---|
| Telemetry / 埋点 | **v1 必做**，单独 Phase 7。TelemetryDeck 集成，埋点事件见 §7 |
| OCR (Vision-first) | **降级为 v2 feature**。承诺仍在，不阻塞 v1。OCR 在 v2 作为 capture source 加入 IntentRequest.input |
| XCFramework / 原生 llama.cpp | **不变**。v1 继续 Ollama，v2+ 启动原生迁移。`LlamaCppBackend.swift` 文件保留但不编译 |

---

## 7. Telemetry 埋点

### 7.1 埋点原则

- **不上传用户输入内容**（隐私红线）
- **只上传结构化元数据**：intent 类型、延迟、成功/失败、backend 标识、app bundle id（可选）
- 事件通过 `TelemetryClient` 抽象层，传输实现是 TelemetryDeck
- 可在 Settings 一键关闭（默认开启，带隐私声明）

### 7.2 V1 事件清单

| 事件名 | 触发时机 | Payload |
|---|---|---|
| `app_launched` | App 启动 | version, backend_available |
| `intent_triggered` | 用户按下 hotkey 或点击 intent | intent, entry_point (instant/pill/panel), text_length_bucket |
| `intent_succeeded` | 成功返回结果 | intent, latency_ms, backend, tokens_bucket |
| `intent_failed` | 失败 | intent, error_type, latency_ms |
| `intent_result_used` | 用户点 Insert / Copy / dismiss | intent, action |
| `pill_opened` | Pill 浮层弹出 | entry_point |
| `settings_changed` | 关键设置变更（hotkey 绑定等） | setting_key（不带 value） |

### 7.3 隐私声明

- App 首次启动展示一次隐私弹窗
- Settings 里永久可见：开关 + 详细说明 + 收集事件列表

---

## 8. 里程碑（V1）

单人工程量估算，单位 = 工作日（1 日 = 6 小时编码）。

| Phase | 内容 | 工作量 | 依赖 | 可并行 |
|---|---|---|---|---|
| **P1** | 架构重构（Intent/Handler/Backend 三层） | 5 日 | — | — |
| **P2** | 6 个 intent handler + prompt 模板 | 3 日 | P1 | 否 |
| **P3** | Pill 浮层（NSPanel 子类 + SwiftUI + 定位） | 8 日 | P1 | 否 |
| **P4** | FeedbackCoordinator 统一反馈 | 3 日 | P3 | 否 |
| **P5** | Instant Mode 完善 + Settings 多 hotkey 配置 | 3 日 | P2 | ✅ 与 P3 并行 |
| **P6** | Panel 简版 | 3 日 | P2 | ✅ 与 P3/P5 并行 |
| **P7** | Telemetry 接入 + 事件埋点 | 3 日 | P2 | ✅ 与 P3/P5/P6 并行 |
| **P8** | 品牌落地（改名 + icon + 文案 + README + 介绍页） | 3 日 | 独立 | ✅ 全程可并行 |

**总工作量**：31 个工日 ≈ **5-6 周** 单人全职。

**关键路径**：P1 → P3 → P4（推荐先走完 P1，然后 P3 和其他并行）。

---

## 9. 风险与对策

| 风险 | 影响 | 对策 |
|---|---|---|
| Gemma 4 E4B 对部分 intent（Key Point / Long）效果不够好 | UX 不达预期 | Prompt 模板调优 + v1.5 允许用户在 Settings 选模型（gemma3:4b 等 fallback） |
| Pill 窗口在某些全屏 app（游戏、视频播放器）不显示 | 少数场景坏 | 用 `.floating` + `.screenSaver` level 兼容；极端场景 fallback 到菜单栏提示 |
| Accessibility API 读选区不稳 | v2 考虑"选中前"模式时才是问题 | v1 不依赖选区坐标（胶囊跟鼠标），规避 |
| 首次推理冷启动 2-5 秒 | 用户按了快捷键半天没反应 | listening/thinking 状态必须立刻可见；考虑启动时预热 Ollama 一次 |
| Ollama 没安装 / 没跑 | App 无法使用 | 首次启动做 Ollama 健康检查 + 安装引导（仍走 Phase 0/1 debt） |
| 多屏幕鼠标追踪错位 | Pill 出现在错误屏幕 | PillPositioner 兜底到 active window 所在屏 |
| 选区里有敏感内容 | 用户担心 | 首启隐私弹窗 + Settings 强调本地路径 + telemetry 不传 payload |

---

## 10. 未来方向（Out of Scope for V1）

V1 后明确考虑：

- **V1.5**：自定义 prompt intent（用户可存自己的指令模板）、多模型选择
- **V2**：生成模式（选中前在 Pill 里输入意图）、OCR 截图输入、语音输入（Whisper.cpp）
- **V2.5**：XCFramework 原生推理 / MLX 迁移（去 Ollama 依赖，为 App Store 铺路）
- **V3**：多 variant 并排（模型推理提速后）、会议音频输入、个性字典 / 用户词典学习
- **可能永不做**：Ghost Text / Copilot 模式（工程复杂 × 收益未验证）

---

## 11. 开放问题（待定）

1. Pill 浮层的具体尺寸、圆角、material 风格 —— 实现时做 2-3 个 variant 对比定稿
2. App icon 具体设计（笔尖造型的视觉探索）
3. Ollama 未安装时的引导流程细节（直接弹引导 vs 菜单栏红点）
4. Intent 在设置里的排序策略（频率 vs 字母序 vs 用户自定义）
5. 历史记录的保留策略（条数、过期、是否可导出）
6. 中英 UI 双语策略（跟系统语言 vs 用户手动选）

---

## 12. 下一步

- [ ] 用户 review 本设计文档
- [ ] 批准后 invoke `writing-plans` skill 生成 V1 实施计划
- [ ] 第一个 PR：Phase 1 架构重构（翻译行为等价保持）

---

**附录：Eloquent 参考资料**

- App Store: https://apps.apple.com/us/app/google-ai-edge-eloquent/id6756505519
- Google AI for Developers: https://ai.google.dev/edge/eloquent
- 9to5Google 报道（2026-04-06）: https://9to5google.com/2026/04/06/google-ai-edge-eloquent-app/
