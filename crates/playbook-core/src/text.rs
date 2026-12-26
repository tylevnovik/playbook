use crate::*;
use anyhow::{Context as _, Result, bail, ensure};
use std::collections::BTreeMap;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Tokenizer {
    General,
    OpenAI,
    Claude,
    Gemini,
    Llama,
    Cjk,
}
impl Tokenizer {
    pub const COMPARE: [Self; 5] = [
        Self::OpenAI,
        Self::Claude,
        Self::Gemini,
        Self::Llama,
        Self::Cjk,
    ];
    pub fn for_profile(p: &Profile) -> Self {
        let name = format!("{} {}", p.provider_type, p.model).to_lowercase();
        let has = |parts: &[&str]| parts.iter().any(|s| name.contains(s));
        if has(&["claude", "anthropic"]) {
            Self::Claude
        } else if has(&["gemini"]) {
            Self::Gemini
        } else if has(&["deepseek", "mimo", "tokenplan", "qwen", "token_plan"]) {
            Self::Cjk
        } else if has(&["llama", "mistral", "mixtral", "yi-", "kobold"]) {
            Self::Llama
        } else if has(&["openai", "gpt", "o3", "o4"]) {
            Self::OpenAI
        } else {
            Self::General
        }
    }
    pub fn label(self) -> &'static str {
        match self {
            Self::General => "General",
            Self::OpenAI => "OpenAI",
            Self::Claude => "Claude",
            Self::Gemini => "Gemini",
            Self::Llama => "Llama",
            Self::Cjk => "CJK",
        }
    }
    pub fn estimate(self, s: &str) -> usize {
        Counts::from_text(s).tokens(self)
    }
}
#[derive(Clone, Copy, Default)]
pub struct Counts {
    letters: usize,
    cjk: usize,
}
impl Counts {
    pub fn from_text(s: &str) -> Self {
        if s.is_ascii() {
            return Self {
                letters: s.len(),
                cjk: 0,
            };
        }
        let mut n = Self::default();
        for c in s.chars() {
            if matches!(c as u32,0x3400..=0x4dbf|0x4e00..=0x9fff|0xf900..=0xfaff|0x20000..=0x2ceaf)
            {
                n.cjk += 1
            } else {
                n.letters += 1
            }
        }
        n
    }
    pub fn tokens(self, kind: Tokenizer) -> usize {
        let (chars, rate) = match kind {
            Tokenizer::General => (40, 100),
            Tokenizer::OpenAI => (40, 110),
            Tokenizer::Claude => (38, 105),
            Tokenizer::Gemini => (42, 95),
            Tokenizer::Llama => (35, 125),
            Tokenizer::Cjk => (36, 90),
        };
        (self.letters * 10).div_ceil(chars) + (self.cjk * rate).div_ceil(100)
    }
}
impl Library {
    pub fn user_turn(
        &self,
        chat: &Chat,
        thread: &Thread,
        source: &str,
        sender: &str,
        attachments: Vec<Attachment>,
    ) -> Result<Message> {
        let (mut who, mut content) = (sender.to_string(), source.trim());
        if let Some(cmd) = content.strip_prefix('/') {
            let (cmd, body) = cmd.split_once(char::is_whitespace).unwrap_or((cmd, ""));
            let body = body.trim_start();
            match cmd.to_lowercase().as_str() {
                "narrator" | "dm" => {
                    who = "dm".into();
                    content = body
                }
                "user" | "you" => {
                    who.clear();
                    content = body
                }
                "as" => {
                    let (target, rest) = if let Some(s) = body.strip_prefix('"') {
                        s.split_once('"')
                            .map(|(n, tail)| (n, tail.strip_prefix([':', '：']).unwrap_or(tail)))
                    } else {
                        // A colon can be part of the dialogue, for instance
                        // "/as 林夜 现在是 11:12". Match long names only when
                        // the entire prefix up to the colon is a known name.
                        body.split_once([':', '：'])
                            .filter(|(prefix, _)| {
                                let name = prefix.trim().to_lowercase();
                                !name.contains(char::is_whitespace)
                                    || self
                                        .settings
                                        .personas
                                        .iter()
                                        .any(|p| p.name.to_lowercase() == name)
                                    || self
                                        .characters
                                        .iter()
                                        .any(|p| p.name.to_lowercase() == name)
                            })
                            .or_else(|| body.split_once(char::is_whitespace))
                    }
                    .context("用法 /as 角色名 对话内容")?;
                    ensure!(!target.trim().is_empty(), "请指定发言角色");
                    content = rest.trim();
                    let name = target.trim().to_lowercase();
                    who = match name.as_str() {
                        "dm" | "narrator" | "旁白" => "dm".into(),
                        "user" | "you" => String::new(),
                        _ => {
                            if let Some(v) = self.settings.personas.iter().find(|p| {
                                p.name.to_lowercase() == name || p.id.to_lowercase() == name
                            }) {
                                format!("persona:{}", v.id)
                            } else if let Some(c) = self.characters.iter().find(|p| {
                                p.name.to_lowercase() == name || p.id.to_lowercase() == name
                            }) {
                                c.id.clone()
                            } else {
                                bail!("未找到身份或角色「{}」", excerpt(target, 32))
                            }
                        }
                    }
                }
                _ => {}
            }
        }
        ensure!(
            !content.is_empty() || !attachments.is_empty(),
            "请输入对话内容或添加图片"
        );
        let mut m = Message::new(
            &chat.id,
            thread.last().map(|v| v.id.clone()),
            "user",
            content,
        );
        m.attachments = attachments;
        m.sender_id = if who.is_empty() {
            Some(format!(
                "persona:{}",
                self.settings.persona(chat.persona_id.as_deref()).id
            ))
        } else {
            Some(who)
        };
        m.speaker = Some(self.speaker(chat, &m));
        m.tokens_used = Some(
            Tokenizer::for_profile(self.settings.profile(chat.profile_id.as_deref()))
                .estimate(content),
        );
        Ok(m)
    }
}

#[derive(Debug, Default, serde::Serialize)]
pub struct Stats {
    pub total_messages: usize,
    pub total_tokens: usize,
    pub tokens_by_role: BTreeMap<String, usize>,
    pub tokens_by_speaker: BTreeMap<String, usize>,
    pub turns: Vec<usize>,
}
impl Library {
    pub fn stats(&self, chat: &Chat, thread: &Thread) -> Stats {
        let tokenizer = Tokenizer::for_profile(self.settings.profile(chat.profile_id.as_deref()));
        let mut stats = Stats::default();
        for m in thread.active() {
            let n = m
                .tokens_used
                .unwrap_or_else(|| tokenizer.estimate(&m.content));
            stats.total_messages += 1;
            stats.total_tokens += n;
            *stats.tokens_by_role.entry(m.role.clone()).or_default() += n;
            *stats
                .tokens_by_speaker
                .entry(self.speaker(chat, m))
                .or_default() += n;
            if m.role == "user" || stats.turns.is_empty() {
                stats.turns.push(0)
            }
            *stats.turns.last_mut().unwrap() += n;
        }
        stats
    }
}
