use chrono::{Local, SecondsFormat};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::{BTreeMap, HashMap};

pub fn id() -> String {
    uuid::Uuid::new_v4().to_string()
}

pub fn now() -> String {
    Local::now().to_rfc3339_opts(SecondsFormat::Millis, false)
}

pub fn excerpt(s: &str, limit: usize) -> String {
    let mut chars = s
        .trim()
        .chars()
        .map(|c| if c.is_whitespace() { ' ' } else { c });
    let mut short = chars.by_ref().take(limit).collect::<String>();
    if chars.next().is_some() {
        short.push('…');
    }
    short
}

#[derive(Clone, Default, Serialize, Deserialize, PartialEq, Debug)]
#[serde(default)]
pub struct Character {
    pub id: String,
    pub name: String,
    pub avatar_path: Option<std::sync::Arc<str>>,
    pub description: String,
    pub greeting: String,
    pub example_messages: String,
    pub system_prompt: String,
    pub tags: Vec<String>,
    pub world_book_ids: Vec<String>,
    pub created_at: String,
    pub updated_at: String,
    pub last_chatted_at: Option<String>,
    /// Preserve vendor fields on a card round trip.
    pub card: Option<Value>,
}

#[derive(Clone, Default, Serialize, Deserialize, PartialEq, Debug)]
#[serde(default)]
pub struct World {
    pub id: String,
    pub name: String,
    pub description: String,
    pub created_at: String,
    pub updated_at: String,
}

#[derive(Clone, Serialize, Deserialize, PartialEq, Debug)]
#[serde(default)]
pub struct Entry {
    pub id: String,
    pub world_book_id: String,
    pub name: String,
    pub keywords: Vec<String>,
    pub content: String,
    pub category: String,
    pub priority: i32,
    pub enabled: bool,
    pub metadata: BTreeMap<String, Value>,
    pub created_at: String,
    pub updated_at: String,
}

impl Default for Entry {
    fn default() -> Self {
        Self {
            id: id(),
            world_book_id: String::new(),
            name: String::new(),
            keywords: vec![],
            content: String::new(),
            category: "general".into(),
            priority: 0,
            enabled: true,
            metadata: BTreeMap::new(),
            created_at: now(),
            updated_at: now(),
        }
    }
}

#[derive(Clone, Serialize, Deserialize, PartialEq, Debug)]
#[serde(default)]
pub struct Group {
    pub activation_mode: String,
    pub generation_mode: String,
    pub disabled_character_ids: Vec<String>,
    #[serde(alias = "auto_mode_delay")]
    pub auto_mode_delay_seconds: u32,
    pub queued_character_ids: Vec<String>,
    pub depth_prompts_by_character_id: BTreeMap<String, String>,
}

impl Default for Group {
    fn default() -> Self {
        Self {
            activation_mode: "natural".into(),
            generation_mode: "swap".into(),
            disabled_character_ids: vec![],
            auto_mode_delay_seconds: 5,
            queued_character_ids: vec![],
            depth_prompts_by_character_id: BTreeMap::new(),
        }
    }
}

#[derive(Clone, Default, Serialize, Deserialize, PartialEq, Debug)]
#[serde(default)]
pub struct Visual {
    pub background_asset_id: Option<String>,
    pub sprite_asset_ids_by_character_id: BTreeMap<String, String>,
}

#[derive(Clone, Default, Serialize, Deserialize, PartialEq, Debug)]
#[serde(default)]
pub struct Chat {
    pub id: String,
    pub title: String,
    pub summary: String,
    pub system_override: String,
    pub character_ids: Vec<String>,
    pub world_book_ids: Vec<String>,
    pub group_chat_control: Group,
    pub visual: Visual,
    pub created_at: String,
    pub updated_at: String,
    pub pinned: bool,
    pub profile_id: Option<String>,
    pub persona_id: Option<String>,
    pub preset_id: Option<String>,
}

impl Chat {
    pub fn label(&self) -> &str {
        if self.title.trim().is_empty() {
            "新会话"
        } else {
            &self.title
        }
    }
}

#[derive(Clone, Default, Serialize, Deserialize, PartialEq, Debug)]
#[serde(default)]
pub struct StoryState {
    pub id: String,
    pub chat_id: String,
    pub category: String,
    pub target_id: Option<String>,
    pub content: String,
    pub is_active: bool,
    pub updated_at: String,
}

#[derive(Clone, Default, Serialize, Deserialize, PartialEq, Debug)]
pub struct Attachment {
    pub path: std::sync::Arc<str>,
    pub mime_type: String,
}

impl Attachment {
    /// Accept a legacy bare base64 payload or a complete data URI. Never
    /// interpret a conversation field as a local path or fetch a URL.
    pub fn image_data(&self) -> Option<(&str, &str)> {
        let (mime, payload) = if let Some(data) = self.path.strip_prefix("data:") {
            let (mime, bytes) = data.split_once(";base64,")?;
            if !self.mime_type.is_empty() && mime != self.mime_type {
                return None;
            }
            (mime, bytes)
        } else {
            (self.mime_type.as_str(), self.path.as_ref())
        };
        if !matches!(
            mime,
            "image/png" | "image/jpeg" | "image/gif" | "image/webp"
        ) || payload.len() < 4
            || payload.len() > 24 * 1024 * 1024
            || !payload.len().is_multiple_of(4)
        {
            return None;
        }
        let raw = payload.trim_end_matches('=');
        if payload.len() - raw.len() > 2
            || !raw
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || b"+/".contains(&b))
        {
            return None;
        }
        Some((mime, payload))
    }
}

#[derive(Clone, Default, Serialize, Deserialize, PartialEq, Debug)]
#[serde(default)]
pub struct Message {
    pub id: String,
    pub chat_id: String,
    pub parent_id: Option<String>,
    pub role: String,
    pub content: String,
    pub attachments: Vec<Attachment>,
    pub tokens_used: Option<usize>,
    pub created_at: String,
    pub is_canon: bool,
    pub sender_id: Option<String>,
    pub speaker: Option<String>,
}

impl Message {
    pub fn new(chat: &str, parent: Option<String>, role: &str, content: impl Into<String>) -> Self {
        Self {
            id: id(),
            chat_id: chat.into(),
            parent_id: parent,
            role: role.into(),
            content: content.into(),
            created_at: now(),
            ..Self::default()
        }
    }
}

/// Unsent work stays in the local database and in same-machine checkpoints.
/// No chat export, prompt, statistics or portable backup includes this record.
#[derive(Default, Clone, Serialize, Deserialize, Debug, PartialEq)]
#[serde(default)]
pub struct Draft {
    pub sender: String,
    pub files: Vec<Attachment>,
    pub text: String,
}
impl Draft {
    pub fn is_empty(&self) -> bool {
        self.files.is_empty() && self.text.is_empty()
    }
}

/// An index over one chat. Message order breaks ties for imported timestamps.
/// Store only indices, so multi-megabyte image payloads are never duplicated
/// when switching a branch.
#[derive(Clone, Default)]
pub struct Thread {
    pub draft: Draft,
    pub messages: Vec<Message>,
    pub states: Vec<StoryState>,
    pub path: Vec<usize>,
    pub(crate) indices: HashMap<String, usize>,
    children: HashMap<String, Vec<usize>>,
}

impl Thread {
    pub fn new(messages: Vec<Message>, states: Vec<StoryState>, leaf: Option<&str>) -> Self {
        let count = messages.len();
        let mut thread = Self {
            draft: Draft::default(),
            messages,
            states,
            indices: HashMap::with_capacity(count),
            children: HashMap::with_capacity(count),
            path: Vec::new(),
        };
        for (i, m) in thread.messages.iter().enumerate() {
            thread.indices.insert(m.id.clone(), i);
            thread
                .children
                .entry(m.parent_id.clone().unwrap_or_default())
                .or_default()
                .push(i);
        }
        thread.select(leaf);
        thread
    }

    pub fn message(&self, id: &str) -> Option<&Message> {
        self.indices.get(id).map(|&i| &self.messages[i])
    }

    pub fn edit_content(&mut self, key: &str, content: String) -> Option<Message> {
        let index = *self.indices.get(key)?;
        let target = &mut self.messages[index];
        target.content = content;
        target.tokens_used = None;
        Some(target.clone())
    }
    /// Return only changed rows for the database writer. Siblings are indexed
    /// by parent, so pinning a branch does not walk the entire conversation.
    pub fn toggle_canonical(&mut self, key: &str) -> Vec<Message> {
        let Some(m) = self.message(key) else {
            return Vec::new();
        };
        let pin = !m.is_canon;
        let mut changed = Vec::new();
        for i in self.siblings(m).to_vec() {
            let target = &mut self.messages[i];
            let canon = pin && target.id == key;
            if canon != target.is_canon {
                target.is_canon = canon;
                changed.push(target.clone());
            }
        }
        changed
    }

    pub fn active(&self) -> impl DoubleEndedIterator<Item = &Message> + ExactSizeIterator {
        self.path.iter().map(|&i| &self.messages[i])
    }

    pub fn last(&self) -> Option<&Message> {
        self.active().next_back()
    }

    pub fn siblings(&self, m: &Message) -> &[usize] {
        self.children
            .get(m.parent_id.as_deref().unwrap_or_default())
            .map_or(&[], Vec::as_slice)
    }

    /// The Dart MessageDao follows the earliest canonical child or, when
    /// none is marked, the first child by timestamp. Legacy files do not
    /// contain a separately selected leaf. Preserve that opening view without
    /// rewriting canonical flags, message timestamps or sibling order.
    pub(crate) fn select_legacy(&mut self) {
        self.path.clear();
        let mut parent = "";
        let mut seen = vec![false; self.messages.len()];
        while let Some(children) = self.children.get(parent) {
            let Some(&i) = children.iter().min_by_key(|&&at| {
                let m = &self.messages[at];
                (!m.is_canon, m.created_at.as_str())
            }) else {
                break;
            };
            if std::mem::replace(&mut seen[i], true) {
                break;
            }
            self.path.push(i);
            parent = &self.messages[i].id;
        }
    }

    pub fn select(&mut self, id: Option<&str>) {
        let mut ancestors = vec![];
        let mut seen = vec![false; self.messages.len()];
        let mut node = id.and_then(|key| self.indices.get(key)).copied();
        while let Some(i) = node {
            if std::mem::replace(&mut seen[i], true) {
                break;
            }
            ancestors.push(i);
            node = self.messages[i]
                .parent_id
                .as_ref()
                .and_then(|key| self.indices.get(key))
                .copied();
        }
        ancestors.reverse();
        let mut parent = ancestors
            .last()
            .map_or("", |&i| self.messages[i].id.as_str());
        while let Some(children) = self.children.get(parent) {
            let Some(&i) = children
                .iter()
                .rev()
                .find(|&&i| self.messages[i].is_canon)
                .or_else(|| children.last())
            else {
                break;
            };
            if std::mem::replace(&mut seen[i], true) {
                break;
            }
            ancestors.push(i);
            parent = &self.messages[i].id;
        }
        self.path = ancestors;
    }

    pub fn descendants(&self, key: &str) -> Vec<usize> {
        let mut found = Vec::new();
        let mut todo: Vec<_> = self.indices.get(key).copied().into_iter().collect();
        let mut seen = vec![false; self.messages.len()];
        while let Some(i) = todo.pop() {
            if std::mem::replace(&mut seen[i], true) {
                continue;
            }
            found.push(i);
            if let Some(kids) = self.children.get(&self.messages[i].id) {
                todo.extend(kids);
            }
        }
        found
    }
}

#[derive(Clone, Default)]
pub struct Library {
    pub characters: Vec<Character>,
    pub worlds: Vec<World>,
    pub entries: Vec<Entry>,
    pub chats: Vec<Chat>,
    pub previews: HashMap<String, (usize, String)>,
    pub settings: crate::Preferences,
}

impl Library {
    pub fn character(&self, key: &str) -> Option<&Character> {
        self.characters.iter().find(|v| v.id == key)
    }
    pub fn world(&self, key: &str) -> Option<&World> {
        self.worlds.iter().find(|v| v.id == key)
    }
    pub fn chat(&self, key: &str) -> Option<&Chat> {
        self.chats.iter().find(|v| v.id == key)
    }
    pub fn entry(&self, key: &str) -> Option<&Entry> {
        self.entries.iter().find(|v| v.id == key)
    }
    pub fn cast<'a>(&'a self, chat: &'a Chat) -> impl Iterator<Item = &'a Character> {
        chat.character_ids
            .iter()
            .filter_map(|key| self.character(key))
    }
    pub fn speaker(&self, chat: &Chat, m: &Message) -> String {
        if let Some(s) = m.speaker.as_ref().filter(|s| !s.is_empty()) {
            return s.clone();
        }
        match m.sender_id.as_deref().unwrap_or("") {
            "dm" => "DM".into(),
            k if k.starts_with("persona:") => self.settings.persona(Some(&k[8..])).name.clone(),
            k if self.character(k).is_some() => self.character(k).unwrap().name.clone(),
            _ if m.role == "system" => "系统".into(),
            _ if m.role == "user" => self
                .settings
                .persona(chat.persona_id.as_deref())
                .name
                .clone(),
            _ if chat.character_ids.len() == 1 => self
                .cast(chat)
                .next()
                .map_or("AI".into(), |v| v.name.clone()),
            _ => "AI".into(),
        }
    }
}

impl Thread {
    /// Common case is a tail append. Only branch changes require walking a path.
    pub fn push(&mut self, message: Message, select: bool) {
        let tail = self.last().map(|m| &m.id) == message.parent_id.as_ref();
        let index = self.messages.len();
        let id = message.id.clone();
        self.indices.insert(id.clone(), index);
        self.children
            .entry(message.parent_id.clone().unwrap_or_default())
            .or_default()
            .push(index);
        self.messages.push(message);
        if select {
            if tail {
                self.path.push(index)
            } else {
                self.select(Some(&id))
            }
        }
    }

    pub fn summary_line(&self) -> (usize, String) {
        (
            self.path.len(),
            self.last()
                .map_or_else(String::new, |m| excerpt(&m.content, 110)),
        )
    }
}
