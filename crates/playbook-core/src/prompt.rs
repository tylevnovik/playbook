use crate::*;
use anyhow::{Context as _, Result, ensure};
use regex::Regex;
use std::{collections::BTreeMap, sync::LazyLock};

/// Conservative per-envelope and per-image allowances. The providers tokenize
/// images differently, so the UI labels all of these totals as estimates.
const ENVELOPE: usize = 4;
const IMAGE: usize = 1024;
const EXPANSION_LIMIT: usize = 4 * 1024 * 1024;

#[derive(Clone, Debug)]
pub struct Block {
    pub name: String,
    pub role: String,
    pub content: String,
    pub tokens: usize,
    pub attachments: Vec<Attachment>,
}

impl Block {
    fn new(
        tokenizer: Tokenizer,
        name: &str,
        role: &str,
        content: String,
        attachments: Vec<Attachment>,
    ) -> Self {
        let tokens = tokenizer.estimate(&content) + ENVELOPE + attachments.len() * IMAGE;
        Self {
            name: name.into(),
            role: role.into(),
            tokens,
            content,
            attachments,
        }
    }
}
#[derive(Default, Clone, Debug)]
pub struct Preview {
    pub tokens: usize,
    pub budget: usize,
    pub blocks: Vec<Block>,
    pub matches: Vec<String>,
    pub comparison: Vec<(String, usize)>,
    pub omitted: usize,
    /// Half-open range occupied by conversation turns, excluding the system
    /// prefix, post-history lore and any task-specific instructions.
    pub history: std::ops::Range<usize>,
}

impl Preview {
    pub fn text(&self) -> String {
        self.blocks
            .iter()
            .map(|b| {
                let files = if b.attachments.is_empty() {
                    String::new()
                } else {
                    format!("\n[{} image(s)]", b.attachments.len())
                };
                format!("{} · {}\n{}{files}", b.role, b.name, b.content)
            })
            .collect::<Vec<_>>()
            .join("\n\n")
    }
    pub fn task(profile: &Profile, system: &str, user: &str) -> Result<Self> {
        let tokenizer = Tokenizer::for_profile(profile);
        let blocks = vec![
            Block::new(tokenizer, "Task", "system", system.into(), vec![]),
            Block::new(tokenizer, "Input", "user", user.into(), vec![]),
        ];
        let budget = profile.context_window.saturating_sub(profile.max_tokens);
        let tokens = blocks.iter().map(|b| b.tokens).sum();
        ensure!(
            tokens <= budget,
            "文本需要约 {tokens} tokens，可用 {budget}。请缩短文本或增加上下文上限"
        );
        Ok(Self {
            blocks,
            budget,
            tokens,
            ..Self::default()
        })
    }
}

static PLACEHOLDERS: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"\{\{([^{}\r\n]+)\}\}|\{([^{}\r\n]+)\}").unwrap());

fn interpolate(
    template: &str,
    context: &[(&str, &str)],
    macros: &BTreeMap<String, String>,
) -> Result<String> {
    ensure!(template.len() <= EXPANSION_LIMIT, "模板或消息过长");
    if !template.contains('{') {
        return Ok(template.to_owned());
    }
    let mut s = String::new();
    let mut offset = 0;
    for caps in PLACEHOLDERS.captures_iter(template) {
        let whole = caps.get(0).unwrap();
        let key = caps.get(1).or_else(|| caps.get(2)).unwrap().as_str().trim();
        let sub = context
            .iter()
            .find_map(|(k, v)| (*k == key).then_some(*v))
            .or_else(|| macros.get(key).map(String::as_str))
            .unwrap_or_else(|| whole.as_str());
        s.push_str(&template[offset..whole.start()]);
        ensure!(
            s.len() + sub.len() <= EXPANSION_LIMIT,
            "模板展开过长，请减少宏或引用"
        );
        s.push_str(sub);
        offset = whole.end();
    }
    s.push_str(&template[offset..]);
    ensure!(s.len() <= EXPANSION_LIMIT, "模板或消息过长");
    Ok(s)
}

// Resolve built-ins and preset macros together. Text inserted by a replacement is
// literal, even when a user name, card or example contains braces. The complete
// prompt (including world entries) also shares one local date/time snapshot.
struct Variables<'a> {
    persona: &'a Persona,
    first: &'a str,
    cast: String,
    date: String,
    time: String,
    macros: &'a BTreeMap<String, String>,
}
impl<'a> Variables<'a> {
    fn new(lib: &'a Library, chat: &'a Chat, preset: &'a PromptPreset) -> Self {
        let actors = lib.cast(chat).map(|c| c.name.as_str()).collect::<Vec<_>>();
        let now = chrono::Local::now();
        Self {
            persona: lib.settings.persona(chat.persona_id.as_deref()),
            first: actors.first().copied().unwrap_or("Character"),
            cast: actors.join(", "),
            date: now.format("%Y-%m-%d").to_string(),
            time: now.format("%H:%M").to_string(),
            macros: &preset.macros,
        }
    }
    fn resolve(&self, source: &str, actor: &str, extra: &[(&str, &str)]) -> Result<String> {
        let mut vars = vec![
            ("user", self.persona.name.as_str()),
            ("user_description", self.persona.description.as_str()),
            ("char", actor),
            ("characters", self.cast.as_str()),
            ("date", self.date.as_str()),
            ("time", self.time.as_str()),
        ];
        vars.extend_from_slice(extra);
        interpolate(source, &vars, self.macros)
    }
    fn expand(&self, source: &str) -> Result<String> {
        self.resolve(source, self.first, &[])
    }
}

struct Replacements<'a>(Vec<(Regex, &'a str)>);
impl<'a> Replacements<'a> {
    fn new(rules: &'a [Rule]) -> Result<Self> {
        rules
            .iter()
            .filter(|r| r.enabled && !r.pattern.trim().is_empty())
            .map(|r| {
                let regex =
                    compile_rule(r).with_context(|| format!("请检查替换规则「{}」", r.name))?;
                Ok((regex, r.replacement.as_str()))
            })
            .collect::<Result<Vec<_>>>()
            .map(Self)
    }
    fn apply(&self, text: &str) -> Result<String> {
        // Expand $0, $1 … with an explicit byte limit. Keep unknown references.
        static REFS: LazyLock<Regex> = LazyLock::new(|| Regex::new(r"\$(\d+)").unwrap());
        let mut text = text.to_string();
        for (re, rep) in &self.0 {
            let mut out = String::new();
            let mut end = 0;
            for caps in re.captures_iter(&text) {
                let m = caps.get(0).unwrap();
                out.push_str(&text[end..m.start()]);
                let mut pos = 0;
                for part in REFS.captures_iter(rep) {
                    let digits = part.get(0).unwrap();
                    out.push_str(&rep[pos..digits.start()]);
                    let group = part[1].parse::<usize>().unwrap_or(usize::MAX);
                    if group >= caps.len() {
                        out.push_str(digits.as_str())
                    } else if let Some(v) = caps.get(group) {
                        out.push_str(v.as_str())
                    }
                    ensure!(out.len() <= EXPANSION_LIMIT, "替换结果过长，请检查规则");
                    pos = digits.end();
                }
                out.push_str(&rep[pos..]);
                ensure!(out.len() <= EXPANSION_LIMIT, "替换结果过长，请检查规则");
                end = m.end();
            }
            out.push_str(&text[end..]);
            text = out;
        }
        Ok(text)
    }
}

fn scheduling(chat: &Chat, cast: &[&Character]) -> String {
    if cast.len() < 2 {
        return String::new();
    }
    let group = &chat.group_chat_control;
    let disabled = |p: &&&Character| group.disabled_character_ids.contains(&p.id);
    let muted = cast
        .iter()
        .filter(disabled)
        .map(|p| p.name.as_str())
        .collect::<Vec<_>>();
    let enabled = cast
        .iter()
        .filter(|p| !disabled(p))
        .map(|p| p.name.as_str())
        .collect::<Vec<_>>();
    let activation = match group.activation_mode.as_str() {
        "order" => "Continue with the next enabled character in roster order.",
        "list" => {
            "Give each enabled character a concise response in roster order when dialogue fits."
        }
        _ => "Choose the next speaker naturally for the scene.",
    };
    let mode = match group.generation_mode.as_str() {
        "append" => "Coordinate a continuation across the enabled group.",
        "appendDisabled" => "Keep disabled characters as background context only.",
        _ => "Focus on the current speaker unless the activation rule selects another.",
    };
    let mut lines = vec![
        format!("## Group Chat Scheduling\n{activation} {mode}"),
        format!("Enabled speakers: {}.", enabled.join(", ")),
    ];
    if !muted.is_empty() {
        lines.push(format!(
            "Do not write dialogue or actions for disabled speakers: {}.",
            muted.join(", ")
        ))
    }
    let queued = group
        .queued_character_ids
        .iter()
        .filter_map(|id| {
            cast.iter()
                .find(|p| &p.id == id && !group.disabled_character_ids.contains(id))
                .map(|p| p.name.as_str())
        })
        .collect::<Vec<_>>();
    if !queued.is_empty() {
        lines.push(format!("Prefer this queue first: {}.", queued.join(" -> ")))
    }
    if group.auto_mode_delay_seconds != 5 {
        lines.push(format!(
            "Group turn pacing: {}s.",
            group.auto_mode_delay_seconds
        ))
    }
    for p in cast {
        if let Some(instruction) = group
            .depth_prompts_by_character_id
            .get(&p.id)
            .filter(|v| !v.trim().is_empty())
        {
            lines.push(format!("{}: {instruction}", p.name));
        }
    }
    lines.join("\n")
}

impl Library {
    pub fn expand(&self, chat: &Chat, source: &str) -> Result<String> {
        Variables::new(self, chat, self.settings.preset(chat.preset_id.as_deref())).expand(source)
    }
    fn system(&self, chat: &Chat, preset: &PromptPreset, vars: &Variables<'_>) -> Result<String> {
        let cast = self.cast(chat).collect::<Vec<_>>();
        let mut roster = String::new();
        let mut instructions = vec![];
        if !chat.system_override.trim().is_empty() {
            instructions.push(vars.expand(&chat.system_override)?)
        }
        if !cast.is_empty() {
            roster.push_str("## Characters in this Chat")
        }
        for c in &cast {
            roster.push_str(&format!(
                "\n- Name: {}\n  Description: {}",
                c.name,
                vars.resolve(&c.description, &c.name, &[])?
            ));
            if !c.greeting.trim().is_empty() {
                roster.push_str(&format!(
                    "\n  Greeting: {}",
                    vars.resolve(&c.greeting, &c.name, &[])?
                ))
            }
            if chat.system_override.trim().is_empty()
                && (!c.system_prompt.is_empty() || !c.example_messages.is_empty())
            {
                let mut section = format!(
                    "### {}\n{}",
                    c.name,
                    vars.resolve(&c.system_prompt, &c.name, &[])?
                );
                if !c.example_messages.trim().is_empty() {
                    section.push_str(&format!(
                        "\n{}\n{}",
                        preset.example_separator,
                        vars.resolve(&c.example_messages, &c.name, &[])?
                    ))
                }
                instructions.push(section);
            }
        }
        let schedule = scheduling(chat, &cast);
        if !schedule.is_empty() {
            instructions.push(schedule)
        }
        let custom = if instructions.is_empty() {
            String::new()
        } else {
            format!("## Session Instructions\n{}", instructions.join("\n\n"))
        };
        let base = if cast.is_empty() {
            "You are a flexible chat, writing and roleplay assistant. No character is required for this conversation. You may narrate as [DM] when requested."
        } else {
            "You are a group chat roleplay orchestrator and narrator (DM). Stay in character. You may narrate as [DM] and speak or act as the selected characters."
        };
        let result = vars.resolve(
            &preset.context_template,
            vars.first,
            &[
                ("base_system_prompt", base),
                ("preset_system_prompt", &vars.expand(&preset.system_prompt)?),
                ("character_section", &roster),
                ("character_instructions_section", &custom),
            ],
        )?;
        static BLANK: LazyLock<Regex> = LazyLock::new(|| Regex::new(r"\n{3,}").unwrap());
        Ok(BLANK.replace_all(result.trim(), "\n\n").into_owned())
    }

    /// Build one immutable snapshot for both the inspector and the wire.
    /// The final turn, task instruction and active constraints are mandatory.
    /// World context and older history use only the remaining input budget.
    pub fn prompt(
        &self,
        chat: &Chat,
        history: &[&Message],
        states: &[StoryState],
        instruction: Option<&str>,
    ) -> Result<Preview> {
        let profile = self.settings.profile(chat.profile_id.as_deref());
        let preset = self.settings.preset(chat.preset_id.as_deref());
        let vars = Variables::new(self, chat, preset);
        let tok = Tokenizer::for_profile(profile);
        let budget = profile.context_window.saturating_sub(profile.max_tokens);
        let mut view = Preview {
            budget,
            ..Preview::default()
        };
        let label = |zh, en| {
            if self.settings.language == "en" {
                en
            } else {
                zh
            }
        };
        let rules = Replacements::new(&self.settings.text_replacement_rules)?;
        let message = |m: &Message| -> Result<Block> {
            let speaker = self.speaker(chat, m);
            let content = rules.apply(&m.content)?;
            let template = if preset.instruct_template.is_empty() {
                "[{speaker}]: {message}"
            } else {
                &preset.instruct_template
            };
            let formatted = if m.role == "system" {
                content
            } else {
                interpolate(
                    template,
                    &[("speaker", &speaker), ("message", &content)],
                    &preset.macros,
                )?
            };
            Ok(Block::new(
                tok,
                &speaker,
                &m.role,
                formatted,
                m.attachments.clone(),
            ))
        };
        let mut prefix = |name: &str, content: String| {
            if !content.trim().is_empty() {
                view.blocks
                    .push(Block::new(tok, name, "system", content, vec![]))
            }
        };
        prefix(label("系统", "System"), self.system(chat, preset, &vars)?);
        if !chat.summary.trim().is_empty() {
            prefix(
                label("前情摘要", "Summary"),
                format!("## Story so far\n{}", chat.summary),
            )
        }
        let active = states
            .iter()
            .filter(|v| v.is_active)
            .map(|v| {
                let target = v
                    .target_id
                    .as_deref()
                    .and_then(|k| self.character(k))
                    .map_or(String::new(), |p| format!(" · {}", p.name));
                format!("- [{}{target}] {}", v.category, v.content)
            })
            .collect::<Vec<_>>();
        if !active.is_empty() {
            prefix(
                label("剧情状态", "Story state"),
                format!("## Current story state\n{}", active.join("\n")),
            )
        }
        let directive = instruction
            .map(|s| Block::new(tok, label("任务", "Instruction"), "user", s.into(), vec![]));
        let mut recent = Vec::new();
        let mut previous = history.iter().rev();
        if let Some(m) = previous.next() {
            recent.push(message(m)?)
        }
        view.tokens = view
            .blocks
            .iter()
            .chain(&recent)
            .chain(&directive)
            .map(|b| b.tokens)
            .sum();
        ensure!(
            view.tokens <= budget,
            "系统设定、剧情和最新输入约需 {} tokens，可用 {budget}。请缩短内容或调整模型上下文与回复上限",
            view.tokens
        );
        let mut after = vec![];
        let mut lore = 0;
        for e in self.matched(chat, history) {
            let content = vars.expand(&e.content)?;
            let block = Block::new(
                tok,
                &e.name,
                "system",
                format!("### {}\n{content}", e.name),
                vec![],
            );
            if view.tokens + block.tokens > budget || lore + block.tokens > 1200 {
                continue;
            }
            lore += block.tokens;
            view.tokens += block.tokens;
            view.matches.push(e.name.clone());
            if e.after() {
                after.push(block)
            } else {
                view.blocks.push(block)
            }
            if view.matches.len() >= 12 {
                break;
            }
        }
        for m in previous {
            let block = message(m)?;
            if view.tokens + block.tokens > budget {
                break;
            }
            view.tokens += block.tokens;
            recent.push(block);
        }
        view.omitted = history.len() - recent.len();
        view.history = view.blocks.len()..view.blocks.len() + recent.len();
        view.blocks.extend(recent.into_iter().rev());
        view.blocks.extend(after);
        view.blocks.extend(directive);
        let mut counts = [0; 5];
        for b in &view.blocks {
            let c = Counts::from_text(&b.content);
            for (i, kind) in Tokenizer::COMPARE.into_iter().enumerate() {
                counts[i] += c.tokens(kind) + b.attachments.len() * IMAGE + ENVELOPE;
            }
        }
        view.comparison = Tokenizer::COMPARE
            .into_iter()
            .zip(counts)
            .map(|(kind, n)| (kind.label().into(), n))
            .collect();
        Ok(view)
    }
}
