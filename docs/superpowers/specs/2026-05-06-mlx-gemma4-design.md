# Nib — MLX Gemma 4 默认本地推理设计

**日期**：2026-05-06
**状态**：Design approved, pending implementation plan
**目标版本**：Nib vNext

---

## 1. 目标

把当前基于 Ollama 的本地推理链路替换为基于 `mlx-swift-lm` 的原生 MLX 链路，使 Nib 在 Apple Silicon 上直接下载、缓存、加载并运行 Hugging Face 上的 MLX 模型。

本次设计确认以下产品决策：

- `MLX` 成为默认且唯一的本地推理 backend
- 放弃 `Ollama`
- 首版默认模型为 `Gemma 4 E2B`
- 首版支持从 Hugging Face 自动下载并本地缓存 MLX 模型
- 首版支持通过环境变量切换模型 ID
- 首版不做 Settings 内模型切换 UI

---

## 2. 背景

当前仓库的推理层已经抽象为：

- `IntentEngine` 负责任务编排
- `InferenceBackend` 负责实际模型推理
- `BackendFactory` 负责按运行环境选择 backend

这套结构意味着替换 backend 不需要改 Intent 层、Pill 层和大部分 App 入口逻辑。

当前问题在于：

- 现有默认 backend 是 `Ollama`
- 运行依赖外部服务和单独的模型管理链路
- 环境变量和状态文案仍然围绕 `MENUBAR_TRANSLATOR_OLLAMA_*`
- `Settings` 中的 Model 区块仍是占位文案

用户希望改为：

- Nib 直接用 MLX 原生运行本地模型
- 默认使用 `Gemma 4 E2B`
- 首次使用时自动从 Hugging Face 下载并缓存
- 后续可以通过配置切换到其他兼容的 MLX 模型

---

## 3. 非目标

本次不做以下内容：

- `Pill` 内模型快速切换
- `Settings` 内模型选择器
- 流式 token 级输出
- 多模型并存下载管理界面
- 视觉模型 / tool calling / embedding
- 云端 fallback
- 兼容非 Apple Silicon 的推理路径

---

## 4. 方案比较

### 方案 A：App 内原生接入 `mlx-swift-lm`

做法：

- 通过 SwiftPM 将 `mlx-swift-lm` 引入 `Nib`
- 在 `InferenceBackend` 下新增 `MLXBackend`
- 由 App 直接完成模型下载、缓存、加载和推理

优点：

- 产品形态最干净，符合“放弃 Ollama”
- 后续扩展模型切换最自然
- 不依赖额外守护进程或 Python 环境

缺点：

- 首次接入成本最高
- 需要处理模型状态、首次加载等待、下载失败等本地生命周期问题

### 方案 B：包一层外部 `mlx_lm` CLI

做法：

- App 调外部 CLI 或 Python 环境完成下载和推理

优点：

- 接入更快

缺点：

- 依赖链条脏
- 安装体验差
- 不符合产品定位

### 方案 C：只支持本地目录模型

做法：

- 不接下载能力，只 load 用户本地已准备好的模型

优点：

- 实现简单

缺点：

- 首版体验明显变差
- 不满足已确认需求

### 结论

采用 **方案 A**。

---

## 5. 总体设计

### 5.1 Backend 策略

`MLX` 将成为 `BackendFactory` 的唯一默认 backend。

系统行为如下：

1. App 启动时构建 `BackendFactory.makeDefaultBackend(...)`
2. `BackendFactory` 读取 `NIB_*` 环境变量
3. 若配置合法，则返回 `MLXBackend`
4. `MLXBackend` 首次推理前确保模型已下载并可加载
5. 若模型尚未缓存，则自动下载并更新 `ModelManager` 状态
6. 下载或加载失败时，将错误映射为 `InferenceError` 并反映到 `ModelManager`

`OllamaBackend`、相关工厂逻辑和旧环境变量将整体移除。

### 5.2 默认模型

首版默认模型为 Hugging Face 上的 `Gemma 4 E2B` 的 MLX 仓库 ID。

设计要求：

- 工厂层内置一个稳定默认值
- 用户可通过环境变量覆盖为任意兼容的 MLX 模型 ID
- 模型 ID 不在 Intent 层传播，只在 backend 配置层存在

### 5.3 自动下载与缓存

首版直接支持 Hugging Face 自动下载与缓存。

设计要求：

- 下载与缓存交给 `mlx-swift-lm` 的集成能力处理，不自建下载器
- 缓存目录使用库默认策略，避免自定义路径逻辑
- 若 Hugging Face 需要鉴权，则透传 `HF_TOKEN`
- 下载应在首次真实使用时触发，而不是 App 启动时抢占资源

### 5.4 模型切换

首版不提供交互式模型切换 UI，但架构必须支持切换。

首版切换入口：

- 环境变量 `NIB_MLX_MODEL_ID`

后续扩展方向：

- `Settings` 中加入模型输入框或下拉
- 预置候选模型列表
- 模型切换后的缓存复用和状态展示

本次设计不实现这些后续能力，但不得阻塞它们。

---

## 6. 配置设计

### 6.1 环境变量

本次采用新的 `NIB_*` 命名，移除旧的 `MENUBAR_TRANSLATOR_OLLAMA_*`。

首版配置：

- `NIB_MLX_MODEL_ID`
  - 可选
  - 未设置时使用默认 `Gemma 4 E2B`
- `NIB_MLX_REQUEST_TIMEOUT`
  - 可选
  - 控制一次推理允许的最长等待时间
- `HF_TOKEN`
  - 可选
  - 仅在访问受限模型或需要认证时使用

不再保留：

- `MENUBAR_TRANSLATOR_OLLAMA_MODEL`
- `MENUBAR_TRANSLATOR_OLLAMA_URL`
- `MENUBAR_TRANSLATOR_OLLAMA_TIMEOUT`

### 6.2 配置对象

新增 `MLXConfiguration`，负责承载：

- `modelID`
- `requestTimeout`
- 鉴权信息访问入口

配置对象只服务于 `MLXBackend`，不泄漏到 Intent 层。

---

## 7. 状态与用户反馈

### 7.1 ModelManager 状态机

当前 `ModelManager.Status` 只有：

- `notConfigured`
- `ready`
- `unavailable(reason:)`

这已经不够表达下载与加载过程。首版扩展为：

- `idle`
- `downloading`
- `loading`
- `ready`
- `unavailable(reason:)`

语义如下：

- `idle`：backend 尚未开始准备模型
- `downloading`：正在从 Hugging Face 下载或恢复缓存
- `loading`：模型文件已就绪，正在加载到 MLX
- `ready`：模型可以接受请求
- `unavailable(reason:)`：当前无法提供推理

### 7.2 UI 反馈

首版只要求现有 UI 正确反映状态，不要求新增复杂控件。

要求：

- [SettingsView.swift](/Users/zhangyang/github/menubar-translator/app/Sources/Features/Settings/SettingsView.swift) 的 Model 区块显示真实状态
- 去掉“Model download and lifecycle management will land later”这类占位文案
- 当 `Pill` 或全局热键首次触发推理时，如果模型尚未准备好，应显示明确错误或等待反馈，不能静默失败

---

## 8. 代码结构设计

### 8.1 保留的抽象

以下抽象保持不变：

- [InferenceBackend.swift](/Users/zhangyang/github/menubar-translator/app/Sources/Services/Inference/InferenceBackend.swift)
- `IntentEngine`
- `IntentHandler`
- `DefaultIntentEngine`

这样可以确保所有 intent 无需感知 backend 从 `Ollama` 切到 `MLX`。

### 8.2 新增文件

建议新增以下文件：

- `app/Sources/Services/Inference/MLXConfiguration.swift`
- `app/Sources/Services/Inference/MLXBackend.swift`
- `app/Sources/Services/Inference/MLXModelLoader.swift`

职责划分：

- `MLXConfiguration.swift`
  - 读取并表达 MLX backend 配置
- `MLXModelLoader.swift`
  - 负责模型下载、缓存命中、加载生命周期
- `MLXBackend.swift`
  - 负责把 `InferencePrompt` 转为实际推理调用，并映射结果和错误

### 8.3 修改文件

重点修改：

- `app/Sources/Services/Inference/BackendFactory.swift`
- `app/Sources/Services/Model/ModelManager.swift`
- `app/Sources/App/AppModel.swift`
- `app/Sources/Features/Settings/SettingsView.swift`
- `project.yml`

### 8.4 删除文件

本次将删除：

- `app/Sources/Services/Inference/OllamaBackend.swift`

相关测试也会同步删除或替换。

---

## 9. 推理行为设计

### 9.1 请求模型

首版保持当前 `InferencePrompt` 结构：

- `systemMessage`
- `userMessage`
- `temperature`
- `maxOutputTokens`

这意味着：

- 不改 intent handler 的 prompt 构造方式
- 不引入 streaming 接口
- 不引入复杂会话态

### 9.2 响应模型

首版保持当前 `InferenceRawResult`：

- `output`
- `rawResponse`

`rawResponse` 可由 `MLXBackend` 保存为原始生成文本或调试摘要，优先保证行为兼容，而不是和 Ollama 响应结构完全一致。

### 9.3 错误映射

`MLXBackend` 需要把底层错误映射到现有 `InferenceError`：

- 下载失败 -> `.backendUnavailable` 或 `.failed(...)`
- 模型 ID 无效 -> `.failed(...)`
- 模型加载失败 -> `.backendUnavailable`
- 超时 -> `.timeout`
- 生成内容为空或异常 -> `.invalidResponse`

原则：

- 上层 UI 看到的是稳定错误域
- 下层细节通过 `reason` 文本保留下来

---

## 10. 依赖与工程配置

### 10.1 SwiftPM 依赖

在 [project.yml](/Users/zhangyang/github/menubar-translator/project.yml) 中加入 `mlx-swift-lm` 及所需集成包依赖。

原则：

- 只引入完成下载、缓存、LLM 推理所需的最小产品集合
- 不顺带引入视觉、训练、embedding 等无关模块

### 10.2 平台约束

本次功能面向 Apple Silicon macOS。

若运行环境不满足 MLX 基础条件，系统应：

- 在 `ModelManager` 中标记为 `unavailable`
- 给出明确错误说明
- 不尝试 fallback 到 Ollama

---

## 11. 测试策略

### 11.1 不变的测试边界

现有大量 intent 测试和 integration 测试继续使用 `MockBackend`，不依赖真实模型下载。

这是必须保留的，因为：

- 单测不能依赖网络
- 单测不能依赖大型模型文件
- intent 行为验证不应该耦合 backend 实现

### 11.2 新增测试重点

新增测试重点应放在：

- `BackendFactory` 对 `NIB_*` 环境变量的解析
- `ModelManager` 状态流转
- `MLXConfiguration` 默认值与覆盖值
- `MLXBackend` 的错误映射

### 11.3 不做的自动化测试

本次不做：

- CI 内真实 Hugging Face 下载集成测试
- 真实 Gemma 4 模型端到端推理快照测试

原因是这些测试成本高、波动大、对本仓库当前阶段收益低。

---

## 12. 迁移策略

迁移顺序应是：

1. 先引入 `MLX` backend 和配置对象
2. 再切 `BackendFactory` 默认实现
3. 再扩展 `ModelManager` 和 `Settings` 状态
4. 最后删除 `Ollama` 文件和旧测试

这样可以保证迁移过程中仓库始终可编译、可测试。

---

## 13. 风险与取舍

### 13.1 首次下载较慢

这是可接受的。因为：

- 这是本地模型产品的自然成本
- 只要状态反馈明确，用户能理解

### 13.2 MLX 接口升级较快

这是现实风险。应对方式：

- 锁定稳定版本
- 把 MLX 适配逻辑集中在 `Inference` 子目录，不向上扩散

### 13.3 Gemma 4 不同变体资源占用差异大

因此默认值用 `E2B`，并把模型 ID 保持可配置，而不是写死。

---

## 14. 最终决策

Nib 的下一个推理版本采用以下方案：

- 原生接入 `mlx-swift-lm`
- 默认 backend 为 `MLX`
- 移除 `Ollama`
- 默认模型为 Hugging Face 上的 `Gemma 4 E2B` MLX 模型
- 首版支持自动下载与缓存
- 首版通过环境变量切换模型
- 首版不做模型切换 UI

这份设计的目标不是“一次做完完整模型管理系统”，而是以最小改动把 Nib 从外部 Ollama 依赖迁移到原生本地 MLX 推理，并给后续模型切换留出正确边界。
