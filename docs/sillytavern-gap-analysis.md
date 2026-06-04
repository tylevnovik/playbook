# SillyTavern 对照差距分析

日期：2026-06-02

参考源码：`reference_repos/SillyTavern`，当前浅克隆 commit `51ad27f`。该目录已通过 `.gitignore` 忽略。

许可提醒：SillyTavern 是 AGPL-3.0，当前 Playbook 是 MIT。后续可以把 SillyTavern 作为产品行为、数据格式和架构参考，但不要直接复制其源码到 Playbook，除非明确接受 AGPL 传播义务或重写为干净实现。

## 结论

Playbook 目前已经具备“角色卡 + 世界书 + 多角色聊天 + 本地持久化 + 基础 Provider 配置”的主线骨架，并且工作区当前版本已经有流式输出、消息树分支、重生成、选区改写、Prompt 预览、故事状态、世界书短期锁定和图片附件。

和 SillyTavern 的差距不主要是“有没有聊天页”，而是：

1. SillyTavern 有大量 power-user 控制面：提示词模板、instruct/context preset、宏、斜杠命令、采样器、stop strings、logit bias、模型目录、成本/路由、工具调用等。
2. SillyTavern 的资产和生态更完整：角色卡 PNG 元数据、世界书完整格式、聊天/群聊导入导出、背景、sprites/expressions、图库、TTS/STT、翻译、图像生成、扩展系统。
3. SillyTavern 的世界书和群聊调度更细：二级关键词、AND/OR 逻辑、深度扫描、sticky/cooldown/delay/probability、插入位置、vectorized entries、群聊成员激活策略和自动模式。
4. Playbook 当前更像“本地 Flutter 角色扮演聊天器”，SillyTavern 更像“带后端代理、插件系统和资产库的 LLM power-user 工作台”。

## Playbook 已经接近的能力

- 角色管理：`Character` 已有 name/avatar/description/greeting/exampleMessages/systemPrompt/tags/worldBookIds，支持一部分 SillyTavern/Character Card 字段导入。
- 聊天核心：`Chat` 支持多角色、世界书绑定、标题、摘要；`Message` 支持 parentId 消息树、senderId、attachments、isCanon。
- 分支与重生成：`MessageDao.delete` 会递归删除子消息；编辑和改写会创建同父级新消息，形成分支；聊天气泡有分支切换、主线 pin、重生成、继续、删除后续分支等入口。
- 流式输出和多角色解析：`StreamChatMessage` 会流式接收模型输出，并把 `[DM]`、`[角色名]` 块解析成独立消息。
- Prompt 组装：`BuildPrompt` 已按 System、Summary、Story States、World Context、Recent Messages 顺序组装，并对世界书做递归匹配、优先级排序、always/exclusion 关键词、短期锁定和 token 预算控制。
- 会话侧边栏：支持温度、max tokens、system prompt override、参与角色、世界书、故事状态。
- Provider：已有 Provider Profiles、默认 Provider、测试连接、发现模型；OpenAI-compatible、Anthropic、Gemini、Mimo、TokenPlan、DeepSeek 基本可用。
- 数据：SQLite 本地库，全库导入导出；独立角色/世界书导入导出；AI 设定提取器可从文本或聊天提取角色和世界书条目。

## 主要缺口

### P0：先补才像 SillyTavern 目标

1. 数据格式兼容

   Playbook 能导入一部分角色 JSON，但还没有完整 SillyTavern 兼容层：Character Card V2 PNG 元数据、SillyTavern 世界书格式、聊天 JSONL、群聊文件、预设文件、sprites/expressions、背景和扩展资产都还没系统支持。

   参考：`reference_repos/SillyTavern/src/endpoints/characters.js`、`reference_repos/SillyTavern/default/content/Eldoria.json`、`reference_repos/SillyTavern/src/png/`

2. Prompt preset / template engine

   Playbook 现在是代码内固定 prompt 组装；SillyTavern 有 context preset、instruct preset、system prompt、story string、example separator、stop strings、宏替换等一整套可配置系统。要接近 SillyTavern，需要把 prompt 结构从“固定 usecase”提升为“可保存、可切换、可预览、可导入导出”的模板系统。

   参考：`reference_repos/SillyTavern/default/content/presets/context/Default.json`、`reference_repos/SillyTavern/default/content/presets/instruct/ChatML.json`、`reference_repos/SillyTavern/public/scripts/macros.js`

3. 消息候选与分支体验

   Playbook 的消息树能表达分支，但 SillyTavern 的 swipe 是每条回复的核心交互：候选生成、候选切换、候选删除、swipe picker、auto swipe、重生成候选等。Playbook 需要把现有分支从“能用”升级成“高频创作体验好用”。

   参考：`reference_repos/SillyTavern/public/script.js`、`reference_repos/SillyTavern/public/scripts/swipe-picker.js`

4. Provider power-user 配置

   Playbook 当前 Provider Profiles 偏基础。SillyTavern 支持更多连接类型和大量生成参数：sampler preset、top_p/top_k/min_p/repetition penalty、seed、stop strings、logit bias、logprobs、reasoning、tool calling、OpenRouter 模型元数据/价格/路由、Kobold/TextGen/NovelAI/Horde 等。

   参考：`reference_repos/SillyTavern/public/scripts/openai.js`、`reference_repos/SillyTavern/public/scripts/textgen-settings.js`、`reference_repos/SillyTavern/public/scripts/nai-settings.js`

### P1：核心体验增强

5. 世界书高级触发

   Playbook 已有关键词、优先级、启用、always/exclusion 和短期锁定，但 SillyTavern 世界书还支持：二级关键词、AND_ANY/AND_ALL 等选择逻辑、每条 entry 独立 scan depth、case/whole-word 覆盖、constant/selective、插入位置 before/after/depth、sticky/cooldown/delay、probability、group scoring、recursion 防护、vectorized entries。

   参考：`reference_repos/SillyTavern/public/scripts/world-info.js`

6. Persona / 用户分身库

   Playbook 现在有 username/userDescription 和发送前切换 speaker 身份，但 SillyTavern 有 personas、默认 persona、persona avatar、persona description 注入位置、通知和 per-chat 元数据。建议补成“用户身份/分身库”，而不是只保留一个用户描述。

   参考：`reference_repos/SillyTavern/public/scripts/personas.js`

7. 群聊调度策略

   Playbook 现在主要靠系统提示让模型输出 `[DM]` 和 `[角色名]`，还没有 SillyTavern 的群聊成员管理策略：natural/list/order activation、generation mode swap/append、disabled members、auto mode delay、group queue、group depth prompts、群聊文件导入导出。

   参考：`reference_repos/SillyTavern/public/scripts/group-chats.js`、`reference_repos/SillyTavern/src/endpoints/groups.js`

8. 资产系统

   Playbook 有头像和消息图片附件，但缺少 SillyTavern 的背景库、sprites/expressions、图库、缩略图、图片元数据文件夹、角色头像裁切/处理、媒体附件管理。若目标是“像 SillyTavern 一样可布景”，这块需要单独做资产中心。

   参考：`reference_repos/SillyTavern/src/endpoints/backgrounds.js`、`reference_repos/SillyTavern/src/endpoints/sprites.js`、`reference_repos/SillyTavern/public/scripts/extensions/gallery/`

9. 快捷操作、宏和斜杠命令

   Playbook 有 director chips 和部分消息菜单，但 SillyTavern 有 Quick Reply、Slash Commands、STscript、变量、宏、regex 替换、action loader。要追 power-user 体验，建议做一个轻量命令层：先实现 quick replies + slash command parser + variables，再考虑脚本化。

   参考：`reference_repos/SillyTavern/public/scripts/slash-commands.js`、`reference_repos/SillyTavern/public/scripts/extensions/quick-reply/`、`reference_repos/SillyTavern/public/scripts/extensions/regex/`

### P2：平台化能力

10. 扩展系统（建议不做）

    SillyTavern 有 extension manifest、启停、依赖、hook、安装/更新/分支切换。Playbook 目前没有插件/扩展架构。短期不建议直接追完整扩展系统，可以先抽“内置模块注册点”：Prompt 注入、消息菜单动作、设置页模块、资产处理器。

    参考：`reference_repos/SillyTavern/public/scripts/extensions.js`、`reference_repos/SillyTavern/src/endpoints/extensions.js`

11. 向量、长期记忆和搜索（这个感觉对本地应用来说有点太重了，可以不做）

    SillyTavern 有 vectors endpoints、多个 embedding provider、memory extension、web search/visit endpoints。Playbook 目前是 summary + world book + story state，没有语义检索记忆和网页检索。

    参考：`reference_repos/SillyTavern/src/endpoints/vectors.js`、`reference_repos/SillyTavern/src/vectors/`、`reference_repos/SillyTavern/src/endpoints/search.js`

12. 多模态工具（暂时不做）

    Playbook 支持图片作为用户附件输入，但 SillyTavern 还覆盖 caption、TTS/STT、翻译、Stable Diffusion / OpenAI / Google / Horde / NovelAI 图像生成、视频生成等。可按“创作场景”逐步补，不必一次性平台化。

    参考：`reference_repos/SillyTavern/src/endpoints/speech.js`、`reference_repos/SillyTavern/src/endpoints/translate.js`、`reference_repos/SillyTavern/src/endpoints/stable-diffusion.js`

13. 多用户、安全和服务端（暂时不做）

    SillyTavern 是 Node/Express 本地服务，支持账号、basic auth、SSO、IP whitelist、host whitelist、CSRF、rate limiting、数据备份。Playbook 是 Flutter 本地应用，这些不一定都需要；如果未来要做 Web/共享部署，才应纳入路线图。

    参考：`reference_repos/SillyTavern/default/config.yaml`、`reference_repos/SillyTavern/src/endpoints/users-admin.js`

14. 统计、快照和备份

    Playbook 有全库导入导出，但 SillyTavern 有自动聊天备份、设置快照、stats、tokenizer endpoints、多模型 token 计数。Playbook 后续至少应补：会话级导出、自动备份、Prompt token 明细、每轮消耗统计。

    参考：`reference_repos/SillyTavern/src/endpoints/backups.js`、`reference_repos/SillyTavern/src/endpoints/settings.js`、`reference_repos/SillyTavern/src/endpoints/tokenizers.js`

## 建议路线

1. 第一阶段：兼容和 Prompt 系统

   - 支持 SillyTavern Character Card V2 JSON/PNG 导入导出。
   - 支持 SillyTavern World Info JSON 导入导出，先映射 Playbook 已有字段，再保留高级字段。
   - 新增 Prompt Preset 实体：context template、instruct template、system prompt、stop strings、宏变量。
   - Prompt Preview 改成可分段查看 token、来源和最终 payload。

2. 第二阶段：聊天创作体验

   - 把当前消息树包装成 swipe/branch UI：候选列表、快速切换、比较、重命名、删除候选。
   - 做 Persona 库和 per-chat persona。
   - 群聊加入 generation mode、成员启停、目标角色发言、auto mode。
   - 世界书补二级关键词、触发逻辑、sticky/cooldown/delay/probability 和插入位置。

3. 第三阶段：Provider 与资产

   - Provider profile 增加 sampler preset、stop strings、seed、top_p/top_k/min_p、penalty、logit bias、reasoning/tool-calling 开关。
   - 做模型目录缓存和 OpenRouter/OpenAI-compatible 模型元数据展示。
   - 做资产中心：背景、角色表情/sprites、图库、缩略图。

4. 第四阶段：生态能力

   - 轻量命令系统：quick replies、slash commands、variables。
   - 内置模块注册点，先服务 Prompt 注入、消息动作、设置页和资产处理。
   - 语义记忆/向量检索、搜索、TTS/STT、翻译、图像生成按实际用户场景增量加入。

## 当前最小下一步

最建议先做一个“兼容导入 + Prompt Preset”专项。理由是它能最快缩短和 SillyTavern 的实际使用差距：用户可以拿现有 SillyTavern 角色卡、世界书、预设迁移到 Playbook，而且不会过早陷入插件、语音、图像生成这些外围模块。
