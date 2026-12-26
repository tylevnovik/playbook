use super::*;
use editor::{Choices, Kind::*, options};
use serde_json::json;

pub const CATEGORIES: [(&str, &str, &str); 6] = [
    ("character", "人物状态", "Character"),
    ("location", "地点", "Location"),
    ("event", "事件与伏笔", "Event"),
    ("relationship", "人物关系", "Relationship"),
    ("taboo", "写作禁忌", "Boundaries"),
    ("style", "风格约束", "Style"),
];

pub fn escape_path(key: &str) -> String {
    key.replace('~', "~0").replace('/', "~1")
}

impl Studio {
    pub fn edit(&mut self, kind: Edit, key: &str, w: &mut Window, cx: &mut Context<Self>) {
        self.pager.dismiss();
        self.locate_item(kind, key);
        let tr = |zh, en| self.tr(zh, en);
        let lib = &self.lib;
        let prefs = &lib.settings;
        let id = if key.is_empty() {
            pb::id()
        } else {
            key.to_string()
        };
        let stamp = pb::now();
        let save = tr("保存", "Save");
        let standard = |kind, title, doc| Editor::new(kind, title, save, doc);
        let characters = || {
            lib.characters
                .iter()
                .map(|c| (c.id.clone(), c.name.clone()))
                .collect::<Choices>()
        };
        let worlds = || {
            lib.worlds
                .iter()
                .map(|b| (b.id.clone(), b.name.clone()))
                .collect::<Choices>()
        };
        let default = || ("".to_string(), tr("使用默认值", "Use default").to_string());
        let none = || ("".to_string(), tr("无", "None").to_string());
        let mut editor = match kind {
            Edit::Start | Edit::Chat => {
                let fresh = kind == Edit::Start;
                let value = lib.chat(key).cloned().unwrap_or_else(|| Chat {
                    id: id.clone(),
                    created_at: stamp,
                    ..Default::default()
                });
                let mut e = Editor::new(
                    kind,
                    if fresh {
                        tr("新建会话", "New chat")
                    } else {
                        tr("会话设置", "Chat settings")
                    },
                    if fresh { tr("开始", "Start") } else { save },
                    json!(value),
                );
                e.tab(tr("会话", "Chat"))
                    .add(
                        "title",
                        tr("会话标题", "Title"),
                        Text,
                        tr("留空自动命名", "Automatic if empty"),
                    )
                    .add(
                        "character_ids",
                        tr("参与角色", "Participants"),
                        Many(characters()),
                        tr(
                            "可多选组成群聊，留空开始普通对话",
                            "Choose several for group chat, or leave empty for a blank chat.",
                        ),
                    )
                    .add(
                        "world_book_ids",
                        tr("关联世界书", "World books"),
                        Many(worlds()),
                        tr(
                            "角色自带的世界书会自动参与匹配",
                            "Character lore is also matched.",
                        ),
                    )
                    .add(
                        "persona_id",
                        tr("玩家身份", "Identity"),
                        Choice(
                            std::iter::once(default())
                                .chain(
                                    prefs
                                        .personas
                                        .iter()
                                        .map(|v| (v.id.clone(), v.name.clone())),
                                )
                                .collect(),
                        ),
                        "",
                    )
                    .add(
                        "profile_id",
                        tr("模型配置", "Model profile"),
                        Choice(
                            std::iter::once(default())
                                .chain(
                                    prefs
                                        .provider_profiles
                                        .iter()
                                        .map(|v| (v.id.clone(), v.name.clone())),
                                )
                                .collect(),
                        ),
                        "",
                    )
                    .add(
                        "preset_id",
                        tr("提示词预设", "Prompt preset"),
                        Choice(
                            std::iter::once(default())
                                .chain(
                                    prefs
                                        .prompt_presets
                                        .iter()
                                        .map(|v| (v.id.clone(), v.name.clone())),
                                )
                                .collect(),
                        ),
                        "",
                    );
                e.tab(tr("上下文", "Context"))
                    .add(
                        "summary",
                        tr("前情摘要", "Summary"),
                        Area(6),
                        tr("记录需要长期保留的剧情", "Story so far"),
                    )
                    .add(
                        "system_override",
                        tr("系统提示词覆盖", "System prompt override"),
                        Area(7),
                        tr("留空使用角色和预设", "Leave empty to use your preset"),
                    )
                    .add("pinned", tr("置顶这段会话", "Pin this chat"), Bool, "");
                e.tab(tr("群聊", "Group"))
                    .add(
                        "group_chat_control/activation_mode",
                        tr("发言顺序", "Activation"),
                        Choice(options([
                            ("natural", tr("自然发言", "Natural")),
                            ("list", tr("列表轮流", "List")),
                            ("order", tr("依次发言", "Order")),
                        ])),
                        "",
                    )
                    .add(
                        "group_chat_control/generation_mode",
                        tr("生成方式", "Generation"),
                        Choice(options([
                            ("swap", tr("切换发言人", "Swap")),
                            ("append", tr("全员接续", "Append")),
                            ("appendDisabled", tr("禁言成员仅作背景", "Append disabled")),
                        ])),
                        "",
                    )
                    .add(
                        "group_chat_control/auto_mode_delay_seconds",
                        tr("回合间隔（秒）", "Turn delay (s)"),
                        Int(1, 3600),
                        "",
                    )
                    .required()
                    .add(
                        "group_chat_control/disabled_character_ids",
                        tr("禁言成员", "Muted speakers"),
                        Many(Vec::new()),
                        "",
                    )
                    .add(
                        "group_chat_control/queued_character_ids",
                        tr("发言队列", "Queue"),
                        Many(Vec::new()),
                        tr(
                            "按希望发言的顺序点选",
                            "Choose speakers in the desired order.",
                        ),
                    );
                e.tab(tr("画面", "Visuals")).add(
                    "visual/background_asset_id",
                    tr("聊天背景", "Background"),
                    Choice(self.art_options("background")),
                    "",
                );
                e
            }
            Edit::Character => {
                let character = lib
                    .character(key)
                    .cloned()
                    .unwrap_or_else(|| pb::Character {
                        id,
                        created_at: stamp,
                        ..Default::default()
                    });
                let mut e = standard(
                    kind,
                    if key.is_empty() {
                        tr("创建角色", "Create character")
                    } else {
                        tr("编辑角色", "Edit character")
                    },
                    json!(character),
                );
                e.tab(tr("人物", "Profile"))
                    .add("name", tr("角色名", "Name"), Text, "")
                    .required()
                    .add("avatar_path", tr("头像", "Portrait"), Picture, "")
                    .add(
                        "description",
                        tr("角色设定", "Description"),
                        Area(5),
                        tr("性格、经历、说话习惯…", "Personality, background, speech…"),
                    )
                    .add(
                        "tags",
                        tr("标签", "Tags"),
                        Tags,
                        tr("用逗号分隔", "Comma-separated"),
                    )
                    .add(
                        "world_book_ids",
                        tr("关联世界书", "World books"),
                        Many(worlds()),
                        "",
                    )
                    .tab(tr("对话", "Dialogue"))
                    .add(
                        "greeting",
                        tr("开场白", "Greeting"),
                        Area(5),
                        tr("当这名角色进入新会话时显示", "First message in a new chat"),
                    )
                    .add(
                        "example_messages",
                        tr("对话示例", "Examples"),
                        Area(6),
                        "<user>: …\n<char>: …",
                    )
                    .add(
                        "system_prompt",
                        tr("系统提示词", "System prompt"),
                        Area(5),
                        "",
                    );
                e
            }
            Edit::World => {
                let world = lib.world(key).cloned().unwrap_or_else(|| pb::World {
                    id,
                    created_at: stamp,
                    ..Default::default()
                });
                let mut e = standard(
                    kind,
                    if key.is_empty() {
                        tr("新建世界书", "New world book")
                    } else {
                        tr("编辑世界书", "Edit world book")
                    },
                    json!(world),
                );
                e.add("name", tr("世界书名称", "Name"), Text, "")
                    .required()
                    .add("description", tr("世界观简介", "Description"), Area(7), "");
                e
            }
            Edit::Entry => {
                let entry = lib.entry(key).cloned().unwrap_or_else(|| pb::Entry {
                    id,
                    world_book_id: self.world_key.clone(),
                    ..Default::default()
                });
                let mut doc = json!(entry);
                if let Some(keys) = entry
                    .metadata
                    .get("primary_keywords")
                    .filter(|v| v.is_array())
                {
                    doc["keywords"] = keys.clone()
                }
                let meta = &mut doc["metadata"];
                for (key, val) in [
                    ("scan_depth", 12),
                    ("delay", 0),
                    ("cooldown", 0),
                    ("sticky", 4),
                    ("probability", 100),
                ] {
                    if meta[key].is_null() {
                        meta[key] = json!(val)
                    }
                }
                if meta["selective"].is_null() {
                    meta["selective"] = json!(
                        meta["secondary_keywords"]
                            .as_array()
                            .is_some_and(|v| !v.is_empty())
                    )
                }
                meta["position"] = json!(if entry.after() { "after" } else { "before" });
                let mut e = standard(
                    kind,
                    if key.is_empty() {
                        tr("添加词条", "New entry")
                    } else {
                        tr("编辑词条", "Edit entry")
                    },
                    doc,
                );
                let logic = || {
                    Choice(options([
                        ("any", tr("任一匹配", "Any")),
                        ("all", tr("全部匹配", "All")),
                    ]))
                };
                e.tab(tr("词条", "Entry"))
                    .add("name", tr("词条名称", "Name"), Text, "")
                    .required()
                    .add("category", tr("分类", "Category"), Text, "")
                    .add(
                        "content",
                        tr("注入内容", "Content"),
                        Area(6),
                        tr("写入提示词的背景知识", "Background knowledge to include"),
                    )
                    .required()
                    .add(
                        "keywords",
                        tr("主关键词", "Keywords"),
                        Tags,
                        tr("用逗号分隔", "Comma-separated"),
                    )
                    .add(
                        "metadata/constant",
                        tr("常驻上下文", "Always include"),
                        Bool,
                        "",
                    )
                    .add("enabled", tr("启用", "Enabled"), Bool, "")
                    .tab(tr("触发规则", "Matching"))
                    .add(
                        "metadata/primary_logic",
                        tr("主关键词逻辑", "Primary logic"),
                        logic(),
                        "",
                    )
                    .add(
                        "metadata/selective",
                        tr("同时要求二级关键词", "Require secondary keywords"),
                        Bool,
                        "",
                    )
                    .add(
                        "metadata/secondary_keywords",
                        tr("二级关键词", "Secondary keywords"),
                        Tags,
                        tr("用逗号分隔", "Comma-separated"),
                    )
                    .add(
                        "metadata/secondary_logic",
                        tr("二级关键词逻辑", "Secondary logic"),
                        logic(),
                        "",
                    )
                    .add(
                        "metadata/case_sensitive",
                        tr("区分大小写", "Case sensitive"),
                        Bool,
                        "",
                    )
                    .add(
                        "metadata/match_whole_words",
                        tr("仅匹配完整单词", "Match whole words"),
                        Bool,
                        "",
                    )
                    .add(
                        "metadata/use_probability",
                        tr("使用触发概率", "Use probability"),
                        Bool,
                        "",
                    )
                    .add(
                        "metadata/probability",
                        tr("触发概率 (%)", "Probability (%)"),
                        Int(0, 100),
                        "",
                    );
                e.tab(tr("时机与位置", "Timing"))
                    .add(
                        "priority",
                        tr("优先级", "Priority"),
                        Int(-1000000, 1000000),
                        tr("数值越大优先级越高", "Higher values come first"),
                    )
                    .required()
                    .add(
                        "metadata/position",
                        tr("注入位置", "Location"),
                        Choice(options([
                            ("before", tr("历史消息之前", "Before history")),
                            ("after", tr("历史消息之后", "After history")),
                        ])),
                        "",
                    )
                    .add(
                        "metadata/scan_depth",
                        tr("扫描最近消息数", "Scan depth"),
                        Int(0, 200),
                        "12",
                    )
                    .add(
                        "metadata/sticky",
                        tr("保留轮数", "Sticky turns"),
                        Int(0, 10000),
                        "4",
                    )
                    .add(
                        "metadata/delay",
                        tr("延迟轮数", "Delay"),
                        Int(0, 10000),
                        "0",
                    )
                    .add(
                        "metadata/cooldown",
                        tr("冷却轮数", "Cooldown"),
                        Int(0, 10000),
                        "0",
                    );
                e
            }

            Edit::State => {
                let state = self
                    .thread
                    .states
                    .iter()
                    .find(|v| v.id == key)
                    .cloned()
                    .unwrap_or_else(|| pb::StoryState {
                        id,
                        chat_id: self.chat_key.clone(),
                        category: "event".into(),
                        is_active: true,
                        ..Default::default()
                    });
                let mut e = standard(kind, tr("故事状态", "Story state"), json!(state));
                e.add(
                    "category",
                    tr("类型", "Type"),
                    Choice(options(CATEGORIES.map(|(k, a, b)| (k, tr(a, b))))),
                    "",
                )
                .add(
                    "target_id",
                    tr("关联角色", "Character"),
                    Choice(std::iter::once(none()).chain(characters()).collect()),
                    "",
                )
                .add("content", tr("当前约束", "Constraint"), Area(5), "")
                .required()
                .add(
                    "is_active",
                    tr("写入下一轮提示词", "Include in prompt"),
                    Bool,
                    "",
                );
                e
            }
            Edit::Message => {
                let Some(message) = self.thread.message(key) else {
                    return;
                };
                let mut e = standard(kind, tr("编辑消息", "Edit message"), json!(message));
                e.add("content", tr("正文", "Message"), Area(12), "")
                    .required();
                e
            }
            Edit::Rewrite => {
                let Some(message) = self.thread.message(key) else {
                    return;
                };
                let mut e = Editor::new(
                    kind,
                    tr("改写为新分支", "Rewrite as a branch"),
                    tr("生成", "Generate"),
                    json!({"id":key,"speaker":"","text":message.content,"action":"rewrite"}),
                );
                e.add(
                    "action",
                    tr("操作", "Action"),
                    Choice(options([
                        ("rewrite", tr("改写选区", "Replace selection")),
                        ("append", tr("在选区后续写", "Continue after selection")),
                    ])),
                    "",
                )
                .add(
                    "speaker",
                    tr("改写视角", "Perspective"),
                    Choice(
                        std::iter::once(("".into(), tr("原发言人", "Original speaker").into()))
                            .chain(std::iter::once(("dm".into(), "DM".into())))
                            .chain(characters())
                            .collect(),
                    ),
                    "",
                )
                .add(
                    "instruction",
                    tr("改写要求", "Direction"),
                    Area(3),
                    tr(
                        "例如，让角色的语气更克制",
                        "For example, make the character more reserved",
                    ),
                )
                .add(
                    "text",
                    tr(
                        "可选中部分正文，未选择时作用于全文",
                        "Select a passage or use the entire message",
                    ),
                    Area(6),
                    "",
                )
                .required();
                e
            }
            Edit::Persona => {
                let persona = prefs
                    .personas
                    .iter()
                    .find(|v| v.id == key)
                    .cloned()
                    .unwrap_or_else(|| pb::Persona {
                        id,
                        ..Default::default()
                    });
                let mut e = standard(kind, tr("玩家身份", "Player identity"), json!(persona));
                e.add("name", tr("显示名称", "Display name"), Text, "")
                    .required()
                    .add("avatar_path", tr("头像", "Avatar"), Picture, "")
                    .add("description", tr("身份设定", "Description"), Area(6), "");
                e
            }
            Edit::Quick => {
                let item = prefs
                    .quick_replies
                    .iter()
                    .find(|v| v.id == key)
                    .cloned()
                    .unwrap_or_else(|| pb::QuickReply {
                        id,
                        ..Default::default()
                    });
                let mut e = standard(kind, tr("快捷回复", "Quick reply"), json!(item));
                e.add("title", tr("名称", "Name"), Text, "")
                    .required()
                    .add(
                        "content",
                        tr("内容", "Content"),
                        Area(7),
                        "{{user}}  {{char}}  {{characters}}  {{date}}  {{time}}",
                    )
                    .required();
                e
            }
            Edit::Rule => {
                let item = prefs
                    .text_replacement_rules
                    .iter()
                    .find(|v| v.id == key)
                    .cloned()
                    .unwrap_or_else(|| pb::Rule {
                        id,
                        enabled: true,
                        is_regex: true,
                        ..Default::default()
                    });
                let mut e = standard(kind, tr("文本替换", "Text replacement"), json!(item));
                e.add("name", tr("规则名", "Name"), Text, "")
                    .required()
                    .add("pattern", tr("查找", "Pattern"), Text, "")
                    .required()
                    .add(
                        "replacement",
                        tr("替换为", "Replace with"),
                        Area(3),
                        tr("留空删除匹配内容", "Leave blank to remove matches"),
                    )
                    .add("is_regex", tr("使用正则表达式", "Use regex"), Bool, "")
                    .add(
                        "case_sensitive",
                        tr("区分大小写", "Case sensitive"),
                        Bool,
                        "",
                    )
                    .add(
                        "enabled",
                        tr("在发送给模型的历史中启用", "Apply to outgoing history"),
                        Bool,
                        "",
                    );
                e
            }
            Edit::Preset => {
                let item = prefs
                    .prompt_presets
                    .iter()
                    .find(|v| v.id == key)
                    .cloned()
                    .unwrap_or_else(|| pb::PromptPreset {
                        id,
                        name: String::new(),
                        is_built_in: false,
                        ..Default::default()
                    });
                let mut e = standard(kind, tr("提示词预设", "Prompt preset"), json!(item));
                e.tab(tr("基础", "General"))
                    .add("name", tr("预设名称", "Name"), Text, "")
                    .required()
                    .add("description", tr("简介", "Description"), Text, "")
                    .add(
                        "system_prompt",
                        tr("系统提示词", "System prompt"),
                        Area(7),
                        "",
                    )
                    .tab(tr("模板", "Templates"))
                    .add(
                        "context_template",
                        tr("上下文模板", "Context"),
                        Area(10),
                        "{base_system_prompt}  {character_section}  {user}",
                    )
                    .required()
                    .add(
                        "instruct_template",
                        tr("发言模板", "Message"),
                        Area(3),
                        "[{speaker}]: {message}",
                    )
                    .required()
                    .tab(tr("变量", "Macros"))
                    .add(
                        "macros",
                        tr("自定义变量", "Macros"),
                        Map,
                        tr("每行写一个 名称=内容", "One name=value per line"),
                    )
                    .add(
                        "example_separator",
                        tr("示例分隔符", "Example separator"),
                        Text,
                        "<START>",
                    )
                    .add(
                        "stop_strings",
                        tr("停止词", "Stop strings"),
                        Lines,
                        tr("每行一个", "One per line"),
                    );
                e
            }
            Edit::Profile | Edit::Sampler => {
                let profile = kind == Edit::Profile;
                let mut e = if profile {
                    let item = prefs
                        .provider_profiles
                        .iter()
                        .find(|v| v.id == key)
                        .cloned()
                        .unwrap_or_else(|| pb::Profile {
                            id,
                            ..Default::default()
                        });
                    let mut e = standard(kind, tr("模型配置", "Model profile"), json!(item));
                    e.tab(tr("连接", "Connection"))
                        .add("name", tr("配置名称", "Name"), Text, "")
                        .required()
                        .add(
                            "provider_type",
                            tr("接口类型", "Protocol"),
                            Choice(options([
                                ("openai", tr("OpenAI 兼容", "OpenAI compatible")),
                                ("anthropic", "Anthropic"),
                                ("gemini", "Gemini"),
                                ("deepseek", "DeepSeek"),
                                ("mimo", "MiMo"),
                                ("tokenPlan", "MiMo Token Plan"),
                            ])),
                            "",
                        )
                        .add(
                            "base_url",
                            tr("接口地址", "Base URL"),
                            Text,
                            "https://api.openai.com/v1",
                        )
                        .required()
                        .add(
                            "api_key",
                            tr("API 密钥", "API key"),
                            Secret,
                            tr("仅本地免密服务可留空", "Optional for local servers"),
                        )
                        .add("model", tr("模型 ID", "Model ID"), Text, "gpt-4.1-mini")
                        .required()
                        .add(
                            "context_window",
                            tr("上下文上限", "Context tokens"),
                            Int(128, 16777216),
                            "",
                        )
                        .required()
                        .add(
                            "max_tokens",
                            tr("最长回复", "Output tokens"),
                            Int(1, 16777215),
                            "",
                        )
                        .required();
                    e.tab(tr("采样", "Sampling"));
                    e
                } else {
                    let item = prefs
                        .sampler_presets
                        .iter()
                        .find(|v| v.id == key)
                        .cloned()
                        .unwrap_or_else(|| pb::SamplerPreset {
                            id,
                            params: prefs.profile(None).params.clone(),
                            ..Default::default()
                        });
                    let mut e = standard(kind, tr("采样预设", "Sampler preset"), json!(item));
                    e.tab(tr("采样", "Sampling"))
                        .add("name", tr("预设名称", "Name"), Text, "")
                        .required();
                    e
                };
                let optional = tr("留空使用服务默认值", "Use service default");
                e.add(
                    "temperature",
                    tr("温度", "Temperature"),
                    Float(0., 2.),
                    optional,
                )
                .add("top_p", "Top P", Float(0., 1.), optional)
                .add("top_k", "Top K", Int(0, 100000), optional)
                .add("min_p", "Min P", Float(0., 1.), optional)
                .add(
                    "frequency_penalty",
                    tr("频率惩罚", "Frequency penalty"),
                    Float(-2., 2.),
                    optional,
                )
                .add(
                    "presence_penalty",
                    tr("存在惩罚", "Presence penalty"),
                    Float(-2., 2.),
                    optional,
                )
                .add(
                    "repetition_penalty",
                    tr("重复惩罚", "Repetition penalty"),
                    Float(0., 100.),
                    optional,
                )
                .add(
                    "seed",
                    tr("随机种子", "Seed"),
                    Int(i64::MIN, i64::MAX),
                    optional,
                )
                .tab(tr("高级", "Advanced"))
                .add(
                    "reasoning_effort",
                    tr("推理强度", "Reasoning effort"),
                    Choice(options([
                        ("", tr("服务默认", "Default")),
                        ("minimal", "Minimal"),
                        ("low", "Low"),
                        ("medium", "Medium"),
                        ("high", "High"),
                    ])),
                    "",
                )
                .add(
                    "logit_bias",
                    "Logit bias",
                    Bias,
                    tr(
                        "每行填写 Token ID=偏置，例如 50256=-100",
                        "One token=bias per line, e.g. 50256=-100",
                    ),
                )
                .add("logprobs", tr("返回对数概率", "Logprobs"), Bool, "")
                .add("top_logprobs", "Top logprobs", Int(0, 20), optional);
                if profile {
                    e.tab(tr("工具", "Tools"))
                        .add(
                            "tool_choice",
                            tr("工具策略", "Tool choice"),
                            Choice(options([
                                ("", tr("服务默认", "Default")),
                                ("auto", "Auto"),
                                ("none", "None"),
                                ("required", "Required"),
                            ])),
                            "",
                        )
                        .add(
                            "parallel_tool_calls",
                            tr("并行工具调用", "Parallel tool calls"),
                            Bool,
                            "",
                        )
                        .add(
                            "tools_json",
                            tr("工具定义 (JSON)", "Tools (JSON)"),
                            Json,
                            tr(
                                "仅发送定义，不在本机执行模型返回的工具调用",
                                "Definitions only. Returned calls are never executed locally.",
                            ),
                        );
                }
                e
            }
            Edit::Media => {
                let item = prefs.media(key).cloned().unwrap_or_else(|| pb::Media {
                    id,
                    kind: "gallery".into(),
                    created_at: stamp,
                    ..Default::default()
                });
                let mut e = standard(kind, tr("图片素材", "Image asset"), json!(item));
                e.add("title", tr("名称", "Name"), Text, "")
                    .required()
                    .add(
                        "type",
                        tr("用途", "Use"),
                        Choice(options([
                            ("gallery", tr("图库附件", "Gallery")),
                            ("background", tr("聊天背景", "Background")),
                            ("sprite", tr("角色立绘", "Sprite")),
                        ])),
                        "",
                    )
                    .add(
                        "data_uri",
                        tr("图片", "Image"),
                        Picture,
                        "PNG · JPEG · WebP · GIF",
                    )
                    .required();
                e
            }
        };
        editor.init(w, cx);
        self.editor = Some(editor);
        self.sync_cast(w, cx);
        cx.notify();
    }
}
