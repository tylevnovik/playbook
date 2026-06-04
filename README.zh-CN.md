# Playbook

Playbook 是一个基于 Flutter 开发的现代、响应式且功能丰富的应用程序，用于管理 AI 角色扮演角色、世界设定（世界书/World Books）以及聊天对话。它支持完全自定义的 API 配置，允许您连接到任何兼容 OpenAI 接口标准的 API 端点。

[English](./README.md) | [简体中文](./README.zh-CN.md)

---

## 核心功能

- 🎭 **角色管理**：轻松创建、配置和修改 AI 角色。定义角色名称、头像、性格特征、Prompt 上下文、开场白及系统提示词。支持独立的角色管理视图以实现职责隔离。
- 📚 **世界设定（世界书）管理**：创建和维护背景设定条目、名词解释及背景大纲。让您的 AI 角色在对话过程中动态引用背景知识。
- 💬 **沉浸式聊天室**：
  - 支持完整 **Markdown** 语法渲染的对话泡泡。
  - 支持 Token 估算和实时验证的输入区域，估算器支持根据不同的提供商 and 模型架构感应具体的 Tokenizer Profile（如 cl100k_base、o200k_base 等），并在 Prompt Preview 弹窗中提供当前模型与对比模型的 Token 计数。
  - 多会话并发管理与聊天历史记录列表。
  - 👥 **多角色群聊与 AI-DM 跑团模式**：支持在单个聊天室中与多个角色同时进行角色扮演。AI 将充当跑团主持人 (DM) 进行剧情叙事与环境描写（使用 `[DM]` 前缀），并根据上下文扮演不同的角色进行对话输出（使用 `[角色名]` 前缀）。
  - 🎭 **灵活的发言人切换与分身皮肤**：支持在发送消息前自由切换发言人身份，可以扮演默认玩家、旁白/DM（用于环境与场景描写）或角色库中的任意角色。
  - 📝 **空白会话与自由绑定**：支持创建不绑定任何角色的空白会话，可以用于普通闲聊，也可以在后续随时绑定角色和世界书。
  - 🏷️ **自动标题生成与重命名**：自动根据首条消息和参与角色智能生成对话标题，支持手动修改会话标题。
  - 🧹 **分支与消息递归删除**：删除单条消息时可递归清理后续所有分支回复，维护整洁的剧情线。
  - 🧠 **提示词缓存（Prompt Caching）友好型上下文优化**：调整上下文拼接顺序，将最静态的 System 和摘要 Summary 前置，动态的世界书上下文和历史消息后置。引入对话轮数级（锁定 4 轮）的世界书条目防抖/锁死机制，防止前缀抖动以极大提升缓存命中率、降低延迟与成本。
  - 🛠️ **丰富的消息交互操作**：支持以特定角色视角重写消息、局部选区续写、编辑消息以及锁定当前分支为主线。
- 🤝 **SillyTavern 生态系统兼容性**：支持导入/导出 SillyTavern 兼容的角色卡（嵌入 Exif 元数据的 PNG，或 JSON V1/V2 格式）、世界设定 JSON 配置文件、群组配置文件，以及聊天记录日志（JSONL/JSON 格式），完美融入第三方创作生态。
- 👤 **用户 Persona 与身份库**：支持创建和管理多个用户 Persona 卡片，支持上传自定义头像（便携式保存为 Data URI 格式）。可在输入框身份选择器中动态切换发送人身份。
- 🎯 **世界书高级触发与匹配机制**：
  - 支持二级关键字、Any/All 匹配逻辑、大小写敏感、全字匹配、常驻/选择性触发模式，以及触发概率配置。
  - 支持扫描深度限制、激活延迟、冷却抑制、自定义常驻轮数（Sticky Turns）以及自定义插入位置（在历史记录之前或之后）。
- 🔀 **群聊高级调度控制**：在群聊中配置发言人顺序与激活模式（自然发言、列表轮流、顺序发言）、自动回合延迟、队列管理以及深度级 System Prompt 注入。
- ⚙️ **大模型高级控制与采样器预设**：
  - 支持配置温度（Temperature）、`min_p`、`top_k`、`repetition_penalty`、`frequency_penalty`、`presence_penalty` 以及 `seed` 等高级参数。
  - 支持配置 Token 级 Logit Bias 映射、Reasoning Effort（推理倾向控制）以及 Logprobs/Top Logprobs（对数概率输出）。
  - 支持创建、保存和应用可复用的**采样器预设 (Sampler Presets)**。
- 🛠️ **OpenAI 兼容的 Tool Calling**：直接集成大模型原生函数调用功能。支持配置 Tool Choice、并行工具调用开关，并可手动输入原始 Tools JSON 负载。
- 📊 **聊天统计与自动备份**：查看单次会话内每个角色和每个回合的 Token 详细使用统计。在消息发送或重新生成完成后，在后台自动执行本地聊天 JSON 日志备份。
- 🖼️ **媒体资产库**：上传和组织自定义背景图片、角色 Sprite 立绘以及画廊附件。支持为单个聊天会话配置特定的背景图像，并可在对话泡泡上渲染对应的角色立绘。
- ⚡ **快捷回复与变量扩展**：快捷回复按钮支持运行时宏变量扩展（如 user, character 等），实现自动格式化和高效交互。
- 🔮 **AI 设定提取器**：支持手动粘贴大段背景故事文本或选择分析已有对话历史，利用 AI 自动提取结构化的角色卡设定及世界观百科词条，并支持一键导入现有或新建的世界书中。
- 📌 **故事状态与追踪**：在聊天侧边栏配置面板中动态添加、编辑和开关 6 类故事状态约束（人物状态、地点状态、事件/伏笔、角色关系、写作禁忌、风格约束），确保 AI 在生成后续剧情时严格遵循世界观现状与逻辑现状。
- 🎨 **现代化自适应 UI**：
  - 采用 Material 3 设计规范与 **Dynamic Color** 动态取色（支持与系统主题色同步）。
  - 完美支持 **深色模式 (Dark Mode)** 和浅色模式。
  - **自适应布局**：在移动端（底部导航/抽屉路由）与桌面端（展开/折叠侧边栏）之间无缝切换。
- 💾 **Data 独立性与移植**：可将整个数据库（角色、世界书、聊天记录、所有配置）或配置快照一键导出为单个文件，并支持在任意设备上随时导入恢复。
- 📡 **离线监测**：集成实时网络连接检测，在失去网络连接时提供顶部横幅警告，避免 API 请求失效。

---

## 技术栈

- **框架**：[Flutter](https://flutter.dev/) (SDK ^3.12.0)
- **状态管理**：[flutter_bloc](https://pub.dev/packages/flutter_bloc) (BLoC 模式)
- **本地数据库**：[sqflite](https://pub.dev/packages/sqflite) (在桌面端及 Web 端支持 FFI)
- **依赖注入**：[get_it](https://pub.dev/packages/get_it) & [injectable](https://pub.dev/packages/injectable)
- **路由**：[go_router](https://pub.dev/packages/go_router)
- **网络请求**：[dio](https://pub.dev/packages/dio)
- **主题化**：[dynamic_color](https://pub.dev/packages/dynamic_color)
- **富文本渲染**：[flutter_markdown](https://pub.dev/packages/flutter_markdown)

---

## 快速上手

### 环境准备

确保您的系统已安装了 [Flutter SDK](https://docs.flutter.dev/get-started/install)（推荐使用 Stable 稳定分支）。

### 安装与运行

1. **克隆仓库**：
   ```bash
   git clone https://github.com/tylevnovik/playbook.git
   cd playbook
   ```

2. **获取依赖包**：
   ```bash
   flutter pub get
   ```

3. **运行代码生成**：
   本项目使用 `build_runner` 和 `injectable` 进行依赖注入和序列化代码自动生成。请运行以下命令生成必要的代码文件：
   ```bash
   flutter pub run build_runner build --delete-conflicting-outputs
   ```

4. **启动应用**：
   - 运行到连接的设备（移动端、桌面端或 Web 浏览器）：
     ```bash
     flutter run
     ```
   - 编译 Release 版本：
     ```bash
     flutter build apk  # 编译 Android 安装包
     flutter build windows  # 编译 Windows 桌面程序
     flutter build web  # 编译 Web 应用
     ```

---

## 上下文构造机制与工作流

为了在长文本对话中保持角色的设定一致性、世界观完整性并符合当前的故事状态，Playbook 采用了一套精细的上下文动态组装与 Token 预算管理机制。每次向 AI 发起对话请求时，系统都会实时运行以下上下文构建流程：

```mermaid
graph TD
    Start["1. 用户发送新消息 (Trigger SendChatMessage)"] --> InitBudget["2. 初始化 Token 预算<br/>budget = contextWindow - maxTokens"]
    
    InitBudget --> GenSystem["3. 构建 System Prompt<br/>(支持 systemPromptOverride 或角色提示词预设)"]
    GenSystem --> SubSystemBudget["扣减预算: budget -= TokenEstimator(systemPrompt)"]
    
    SubSystemBudget --> FetchSummary{"4. 是否有对话摘要 (Summary)?"}
    FetchSummary -- 是 --> BuildSummary["生成 summary 系统消息"]
    BuildSummary --> SubSummaryBudget["扣减预算: budget -= TokenEstimator(summary)"]
    SubSummaryBudget --> FetchStoryState
    
    FetchSummary -- 否 --> FetchStoryState{"5. 是否有激活的故事状态 (Story States)?"}
    
    FetchStoryState -- 是 --> FormatStoryState["按人物/地点/事件/关系/禁忌/风格分类拼接"]
    FormatStoryState --> BuildStateContext["生成 story_states_context 系统消息"]
    BuildStateContext --> SubStateBudget["扣减预算: budget -= TokenEstimator(statesContext)"]
    SubStateBudget --> FetchWorldBook
    
    FetchStoryState -- No --> FetchWorldBook{"6. 是否关联世界书 (worldBookIds)?"}
    
    FetchWorldBook -- 是 --> ExtractRecent["根据 scan_depth 扫描最近的消息"]
    ExtractRecent --> MatchEntries["匹配关键字与触发逻辑 (any/all)"]
    MatchEntries --> ScoreEntries["算分、排序，并应用延迟 (delay) 与冷却 (cooldown) 过滤"]
    ScoreEntries --> LockEntries["锁定与常驻机制<br/>(应用自定义常驻轮数 sticky、延迟与冷却)"]
    LockEntries --> SplitPos["按插入位置拆分<br/>(历史记录前 vs. 历史记录后)"]
    SplitPos --> AddBefore["格式化并加入“历史前”条目 (world_context)"]
    AddBefore --> SubWbBudget["扣减预算: budget -= TokenEstimator(worldContext)"]
    SubWbBudget --> FillRecentMessages
    
    FetchWorldBook -- 否 --> FillRecentMessages["7. 反向遍历填充历史消息 (Recent Messages)"]
    
    FillRecentMessages --> FormatSpeaker["应用正则替换规则与发言人前缀"]
    FormatSpeaker --> FitMessages{"预算 budget 是否足够?"}
    FitMessages -- 是 --> AddMessage["加入发送队列，更新 budget"]
    AddMessage --> NextMessage{"还有更早的消息?"}
    NextMessage -- 是 --> FormatSpeaker
    NextMessage -- 否 --> CheckAfterWorldBook
    FitMessages -- 否 --> CheckAfterWorldBook{"8. 是否有“历史后”世界书条目?"}
    
    CheckAfterWorldBook -- 是 --> AddAfter["格式化并加入“历史后”条目 (world_context_after)"]
    AddAfter --> SubWbAfterBudget["扣减预算: budget -= TokenEstimator(worldContextAfter)"]
    SubWbAfterBudget --> OutputList
    
    CheckAfterWorldBook -- No --> OutputList["9. 组装最终有序消息列表并发起 API 请求 (携带采样器控制、Logit Bias 与 Tool Calling 设置)"]
```

---

## 项目目录结构

```text
lib/
├── app.dart                               # 应用程序主入口 Widget
├── main.dart                              # 应用程序启动入口 main()
├── core/                                  # 公共与核心模块
│   ├── constants/                         # 全局常量及配置键值映射
│   ├── di/                                # 依赖注入配置 (injectable)
│   ├── error/                             # 异常与 Failures 定义
│   ├── localization/                      # 多语言本地化翻译逻辑
│   ├── theme/                             # 主题及调色板配置
│   └── utils/                             # 工具类 (Token 估算器、文件保存器、网络检测器)
├── data/                                  # 数据层实现
│   ├── datasources/                       # 本地数据库、SharedPreferences 和数据导入导出服务
│   ├── models/                            # 数据实体模型及序列化反序列化逻辑
│   └── repositories/                      # 数据仓库实现
├── domain/                                # 领域层 (抽象接口与纯实体)
│   ├── entities/                          # 纯实体模型类 (Character, Chat, Message, StoryState, WorldBook, LlmConfig)
│   └── repositories/                      # 仓库契约抽象类
└── presentation/                          # 表现层 (UI 界面与状态)
    ├── common/                            # 通用 UI 组件 (响应式组件、侧边栏、骨架组件)
    ├── router/                            # 路由配置 (go_router)
    └── features/                          # 具体业务功能页面
        ├── character/                     # 角色创建/编辑页面及 BLoC
        ├── chat/                          # 聊天会话页面、气泡、输入框、侧边栏(Drawer)及 BLoC
        ├── extractor/                     # AI 设定提取器页面及 BLoC
        ├── home/                          # 主页网格列表及 BLoC
        ├── settings/                      # 配置面板、主题设置、数据管理及 BLoC
        └── splash/                        # 闪屏加载页面
```

---

## 未来路线图 / 待办事项 (Roadmap / TODO)

- [x] **大模型提示词缓存（Prompt Caching）友好型上下文重构**：
  - [x] 调整 `BuildPrompt` 的上下文拼接顺序，将最静态的核心设定（`System`）和历史摘要（`Summary`）前置，将频繁变动的动态世界书（`World Context`）和最近聊天记录（`Recent Messages`）后置，确保长文本对话的高缓存命中率（Cache Hit Rate），降低延迟与费用。
  - [x] 引入世界书条目防抖/锁死机制，防止短轮数内频繁插拔导致前缀失效。
- [x] **SillyTavern 兼容性与高级 LLM 调度**：
  - [x] 完整支持 SillyTavern 角色卡（V1/V2 PNG/JSON）及世界设定导入/导出。
  - [x] 构建带自定义头像上传的用户 Persona 身份库。
  - [x] 升级世界书触发引擎（支持二级关键字、扫描深度、延迟、冷却、常驻轮数及插入位置控制）。
  - [x] 提供高级采样器配置、自定义采样器预设、Logit Bias 映射和 OpenAI 兼容的工具调用。
  - [x] 引入群聊高级调度控制（发言顺序、回合延迟、队列管理与深度 prompt 注入）。
  - [x] 支持感应模型 Profile 的 Token 估算、正则文本替换规则、媒体资产库和聊天记录后台自动备份。

---

## 开源协议

本项目基于 MIT 协议开源 - 详情请参阅 LICENSE 文件。
