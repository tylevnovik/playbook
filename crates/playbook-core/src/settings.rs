use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

#[derive(Default, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Sampler {
    pub temperature: Option<f64>,
    pub top_p: Option<f64>,
    pub top_k: Option<i64>,
    pub min_p: Option<f64>,
    pub frequency_penalty: Option<f64>,
    pub presence_penalty: Option<f64>,
    pub repetition_penalty: Option<f64>,
    pub seed: Option<i64>,
    pub logit_bias: BTreeMap<String, f64>,
    pub logprobs: Option<bool>,
    pub top_logprobs: Option<i64>,
    pub reasoning_effort: Option<String>,
}

#[derive(Default, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct SamplerPreset {
    pub id: String,
    pub name: String,
    #[serde(flatten)]
    pub params: Sampler,
    pub is_built_in: bool,
}

#[derive(Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Profile {
    pub id: String,
    pub name: String,
    pub provider_type: String,
    pub base_url: String,
    pub api_key: String,
    pub model: String,
    pub context_window: usize,
    pub max_tokens: usize,
    #[serde(flatten)]
    pub params: Sampler,
    pub tool_choice: Option<String>,
    pub parallel_tool_calls: Option<bool>,
    pub tools_json: Option<String>,
    pub is_built_in: bool,
}

impl Default for Profile {
    fn default() -> Self {
        Self {
            id: crate::id(),
            name: String::new(),
            provider_type: "openai".into(),
            base_url: String::new(),
            api_key: String::new(),
            model: String::new(),
            context_window: 32768,
            max_tokens: 2048,
            params: Sampler::default(),
            tool_choice: None,
            parallel_tool_calls: None,
            tools_json: None,
            is_built_in: false,
        }
    }
}

pub fn providers() -> Vec<Profile> {
    [
        (
            "openai",
            "OpenAI",
            "https://api.openai.com/v1",
            "gpt-4.1-mini",
            1047576,
            32768,
        ),
        (
            "deepseek",
            "DeepSeek",
            "https://api.deepseek.com",
            "deepseek-chat",
            1000000,
            4096,
        ),
        (
            "anthropic",
            "Anthropic",
            "https://api.anthropic.com/v1",
            "claude-sonnet-4-6",
            1000000,
            64000,
        ),
        (
            "gemini",
            "Gemini",
            "https://generativelanguage.googleapis.com/v1beta",
            "gemini-2.5-flash",
            1048576,
            65536,
        ),
        (
            "mimo",
            "MiMo",
            "https://api.xiaomimimo.com",
            "mimo-v2.5-pro",
            1000000,
            4096,
        ),
        (
            "tokenPlan",
            "MiMo Token Plan",
            "https://token-plan-cn.xiaomimimo.com/v1",
            "mimo-v2.5-pro",
            1000000,
            4096,
        ),
    ]
    .into_iter()
    .map(
        |(kind, name, url, model, context_window, max_tokens)| Profile {
            id: format!(
                "official_{}",
                if kind == "tokenPlan" {
                    "token_plan"
                } else {
                    kind
                }
            ),
            name: name.into(),
            provider_type: kind.into(),
            base_url: url.into(),
            model: model.into(),
            context_window,
            max_tokens,
            is_built_in: true,
            ..Profile::default()
        },
    )
    .collect()
}

#[derive(Default, Clone, PartialEq, Serialize, Deserialize, Debug)]
#[serde(default)]
pub struct Model {
    pub id: String,
    pub display_name: Option<String>,
    pub context_window: Option<usize>,
    pub prompt_price_per_million: Option<f64>,
    pub completion_price_per_million: Option<f64>,
    pub provider_name: Option<String>,
}

#[derive(Default, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Catalog {
    pub provider_profile_id: String,
    pub provider_type: String,
    pub base_url: String,
    pub fetched_at: String,
    pub entries: Vec<Model>,
}

#[derive(Default, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Persona {
    pub id: String,
    pub name: String,
    pub description: String,
    pub avatar_path: Option<std::sync::Arc<str>>,
    pub is_built_in: bool,
}

#[derive(Default, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct QuickReply {
    pub id: String,
    pub title: String,
    pub content: String,
    pub is_built_in: bool,
}

#[derive(Default, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Rule {
    pub id: String,
    pub name: String,
    pub pattern: String,
    pub replacement: String,
    #[serde(alias = "isRegex")]
    pub is_regex: bool,
    #[serde(alias = "caseSensitive")]
    pub case_sensitive: bool,
    pub enabled: bool,
    pub is_built_in: bool,
}

#[derive(Default, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Media {
    pub id: String,
    pub title: String,
    #[serde(rename = "type")]
    pub kind: String,
    pub data_uri: std::sync::Arc<str>,
    pub mime_type: String,
    pub created_at: String,
}

#[derive(Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct PromptPreset {
    pub id: String,
    pub name: String,
    pub description: String,
    #[serde(alias = "contextTemplate")]
    pub context_template: String,
    #[serde(alias = "instructTemplate")]
    pub instruct_template: String,
    #[serde(alias = "systemPrompt")]
    pub system_prompt: String,
    #[serde(alias = "exampleSeparator")]
    pub example_separator: String,
    #[serde(alias = "stop")]
    pub stop_strings: Vec<String>,
    pub macros: BTreeMap<String, String>,
    pub is_built_in: bool,
}

impl Default for PromptPreset {
    fn default() -> Self {
        Self {
            id: "playbook_default".into(),
            name: "Playbook".into(),
            description: "角色扮演与多人叙事".into(),
            context_template: include_str!("../data/roleplay.txt").trim().into(),
            instruct_template: "[{speaker}]: {message}".into(),
            system_prompt: String::new(),
            example_separator: "<START>".into(),
            stop_strings: vec![],
            macros: BTreeMap::new(),
            is_built_in: true,
        }
    }
}

#[derive(Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Preferences {
    pub theme_mode: String,
    pub surface: String,
    pub motion: String,
    pub language: String,
    pub text_size: u8,
    pub accent: String,
    pub auto_backup: bool,
    pub enter_to_send: bool,
    pub personas: Vec<Persona>,
    pub default_persona_id: String,
    pub provider_profiles: Vec<Profile>,
    pub default_provider_profile_id: String,
    pub model_catalog_snapshots: Vec<Catalog>,
    pub sampler_presets: Vec<SamplerPreset>,
    pub prompt_presets: Vec<PromptPreset>,
    pub default_prompt_preset_id: String,
    pub quick_replies: Vec<QuickReply>,
    pub text_replacement_rules: Vec<Rule>,
    pub media_assets: Vec<Media>,
}

impl Default for Preferences {
    fn default() -> Self {
        Self {
            theme_mode: "system".into(),
            surface: "glass".into(),
            motion: "system".into(),
            language: "zh".into(),
            text_size: 16,
            accent: "jade".into(),
            auto_backup: true,
            enter_to_send: false,
            personas: vec![Persona {
                id: "default_user".into(),
                name: "玩家".into(),
                is_built_in: true,
                ..Persona::default()
            }],
            default_persona_id: "default_user".into(),
            provider_profiles: providers(),
            default_provider_profile_id: "official_openai".into(),
            model_catalog_snapshots: vec![],
            sampler_presets: [
                ("balanced", "均衡", 0.7, 0.95),
                ("creative", "自由创作", 1.0, 0.98),
                ("precise", "严谨", 0.2, 0.9),
            ]
            .into_iter()
            .map(|(key, name, temp, p)| SamplerPreset {
                id: format!("builtin_{key}"),
                name: name.into(),
                params: Sampler {
                    temperature: Some(temp),
                    top_p: Some(p),
                    ..Sampler::default()
                },
                is_built_in: true,
            })
            .collect(),
            prompt_presets: vec![
                PromptPreset::default(),
                PromptPreset {
                    id: "playbook_chatml".into(),
                    name: "ChatML".into(),
                    description: "ChatML 角色扮演".into(),
                    context_template: include_str!("../data/chatml.txt").trim().into(),
                    instruct_template: "<|im_start|>{speaker}\n{message}<|im_end|>".into(),
                    stop_strings: vec!["<|im_end|>".into()],
                    ..PromptPreset::default()
                },
            ],
            default_prompt_preset_id: "playbook_default".into(),
            quick_replies: [
                (
                    "continue",
                    "继续故事",
                    "请自然续写上一段，保持当前节奏和人物状态。",
                ),
                (
                    "narrate",
                    "场景旁白",
                    "/dm 请推进场景，只写旁白、环境变化和行动后果。",
                ),
                (
                    "character_beat",
                    "角色反应",
                    "请让 {{char}} 根据当前情境做出一小段自然回应。",
                ),
            ]
            .into_iter()
            .map(|(key, title, content)| QuickReply {
                id: format!("builtin_{key}"),
                title: title.into(),
                content: content.into(),
                is_built_in: true,
            })
            .collect(),
            text_replacement_rules: vec![],
            media_assets: vec![],
        }
    }
}

impl Preferences {
    pub fn normalize(&mut self) {
        let defaults = Self::default();
        if self.personas.is_empty() {
            self.personas = defaults.personas
        }
        if self.provider_profiles.is_empty() {
            self.provider_profiles = defaults.provider_profiles
        }
        if self.prompt_presets.is_empty() {
            self.prompt_presets = defaults.prompt_presets
        }
        self.text_size = self.text_size.clamp(13, 24);
        self.default_persona_id = self.persona(None).id.clone();
        self.default_provider_profile_id = self.profile(None).id.clone();
        self.default_prompt_preset_id = self.preset(None).id.clone();
    }

    pub fn profile(&self, key: Option<&str>) -> &Profile {
        select(
            &self.provider_profiles,
            key,
            &self.default_provider_profile_id,
            |x| &x.id,
        )
    }

    pub fn persona(&self, key: Option<&str>) -> &Persona {
        select(&self.personas, key, &self.default_persona_id, |x| &x.id)
    }

    pub fn preset(&self, key: Option<&str>) -> &PromptPreset {
        select(
            &self.prompt_presets,
            key,
            &self.default_prompt_preset_id,
            |x| &x.id,
        )
    }

    pub fn media(&self, key: &str) -> Option<&Media> {
        self.media_assets.iter().find(|x| x.id == key)
    }
}

fn select<'a, T>(
    items: &'a [T],
    key: Option<&str>,
    default: &str,
    id: impl Fn(&T) -> &str,
) -> &'a T {
    key.and_then(|key| items.iter().find(|v| id(v) == key))
        .or_else(|| items.iter().find(|v| id(v) == default))
        .unwrap_or(&items[0])
}

pub fn compile_rule(rule: &Rule) -> anyhow::Result<regex::Regex> {
    let pattern = if rule.is_regex {
        rule.pattern.clone()
    } else {
        regex::escape(&rule.pattern)
    };
    Ok(regex::RegexBuilder::new(&pattern)
        .multi_line(true)
        .case_insensitive(!rule.case_sensitive)
        .size_limit(2 * 1024 * 1024)
        .build()?)
}

impl Profile {
    pub fn validate(&self) -> anyhow::Result<()> {
        use anyhow::{Context as _, ensure};
        let url = reqwest::Url::parse(self.base_url.trim()).context("接口地址无效")?;
        ensure!(
            matches!(url.scheme(), "http" | "https") && url.host_str().is_some(),
            "请输入完整的 HTTP 或 HTTPS 接口地址"
        );
        ensure!(
            url.username().is_empty()
                && url.password().is_none()
                && url.fragment().is_none()
                && url.query().is_none(),
            "请将凭据填入密钥字段，地址仅保留域名与路径"
        );
        ensure!(!self.model.trim().is_empty(), "请填写模型 ID");
        ensure!(
            self.max_tokens > 0 && self.context_window > self.max_tokens,
            "上下文上限必须大于最长回复"
        );
        if let Some(raw) = self.tools_json.as_ref().filter(|s| !s.trim().is_empty()) {
            let tools: serde_json::Value =
                serde_json::from_str(raw).context("工具列表 JSON 格式错误")?;
            ensure!(
                tools
                    .as_array()
                    .is_some_and(|a| a.iter().all(serde_json::Value::is_object)),
                "工具列表必须是对象数组"
            );
        }
        Ok(())
    }
}
