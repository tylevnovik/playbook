//! Playbook v2 table exports and the Flutter v7 SQLite source adapter.
//! Keep legacy table columns exact. Native-only fields live in a side section
//! that the previous client's importer can safely ignore.
mod legacy;
use crate::*;
use anyhow::{Context as _, Result, bail, ensure};
pub use legacy::*;
use serde::{Serialize, de::DeserializeOwned};
use serde_json::{Value, from_value, json};
use std::{collections::HashMap, path::Path};

const TABLES: [&str; 10] = [
    "characters",
    "world_books",
    "world_book_entries",
    "chats",
    "messages",
    "chat_characters",
    "chat_world_books",
    "character_world_books",
    "story_states",
    "settings",
];
const LISTS: [&str; 9] = [
    "provider_profiles",
    "personas",
    "prompt_presets",
    "quick_replies",
    "sampler_presets",
    "text_replacement_rules",
    "model_catalog_snapshots",
    "media_assets",
    "chat_visual_settings",
];

pub(crate) fn decode_json(bytes: &[u8]) -> Result<Value> {
    serde_json::from_slice(bytes.strip_prefix(b"\xef\xbb\xbf").unwrap_or(bytes))
        .context("文件不是有效的 UTF-8 JSON")
}
pub(crate) fn field<'a>(v: &'a Value, key: &str) -> &'a str {
    v[key].as_str().unwrap_or("").trim()
}
pub(crate) fn require<'a>(v: &'a Value, key: &str) -> Result<&'a str> {
    let s = field(v, key);
    ensure!(!s.is_empty(), "缺失字段 {key}");
    Ok(s)
}
pub(crate) fn clean(mut row: Value) -> Result<Value> {
    let obj = row.as_object_mut().context("预期 JSON 对象")?;
    obj.retain(|_, v| !v.is_null());
    Ok(row)
}
pub(crate) fn unpack(row: &mut Value, key: &str) -> Result<()> {
    if let Some(s) = row[key].as_str() {
        let v = if s.trim().is_empty() {
            Value::Null
        } else {
            serde_json::from_str(s).with_context(|| format!("无法解析 {key}"))?
        };
        row[key] = v;
    }
    Ok(())
}
fn decode<T: DeserializeOwned>(mut row: Value, jsons: &[&str], bools: &[&str]) -> Result<T> {
    for key in jsons {
        unpack(&mut row, key)?;
    }
    for key in bools {
        if let Some(n) = row[key].as_i64() {
            row[key] = json!(n != 0)
        }
    }
    Ok(from_value(clean(row)?)?)
}

pub(crate) fn message(row: Value) -> Result<Message> {
    let mut m: Message = decode(row, &["attachments"], &["is_canon"])?;
    if m.parent_id.as_deref() == Some("") {
        m.parent_id = None
    }
    if m.speaker.is_none()
        && let Some(name) = m.sender_id.as_deref().and_then(|s| s.strip_prefix("st:"))
    {
        m.speaker = Some(name.to_string())
    }
    Ok(m)
}
fn encode<T: Serialize>(row: &T, remove: &[&str], jsons: &[&str], bools: &[&str]) -> Result<Value> {
    let mut v = serde_json::to_value(row)?;
    let map = v.as_object_mut().context("非表格记录")?;
    for &key in remove {
        map.remove(key);
    }
    for &key in jsons {
        if let Some(v) = map.get_mut(key) {
            *v = Value::String(v.to_string())
        }
    }
    for &key in bools {
        if let Some(v) = map.get_mut(key) {
            *v = json!(i32::from(v.as_bool().unwrap_or_default()))
        }
    }
    Ok(v)
}

#[derive(Clone)]
pub struct Snapshot {
    pub settings: Preferences,
    pub visuals: HashMap<String, Visual>,
}

impl Snapshot {
    pub fn capture(lib: &Library) -> Self {
        Self {
            settings: lib.settings.without_keys(),
            visuals: lib
                .chats
                .iter()
                .map(|c| (c.id.clone(), c.visual.clone()))
                .collect(),
        }
    }
    fn preferences(&self) -> Result<Value> {
        let mut prefs = serde_json::to_value(self.settings.without_keys())?;
        let active = self.settings.persona(None);
        prefs["username"] = json!(active.name);
        prefs["user_description"] = json!(active.description);
        prefs["default_provider"] = json!(self.settings.profile(None).provider_type);
        let mut visuals = vec![];
        for (key, v) in &self.visuals {
            let mut row = json!(v);
            row["chat_id"] = json!(key);
            visuals.push(row);
        }
        prefs["chat_visual_settings"] = Value::Array(visuals);
        for key in LISTS {
            prefs[key] = Value::String(prefs[key].to_string())
        }
        Ok(prefs)
    }
    fn parse(mut prefs: Value) -> Result<Self> {
        ensure!(prefs.is_object(), "偏好设置无效");
        for key in LISTS {
            unpack(&mut prefs, key)?;
            if let Some(rows) = prefs[key].as_array_mut() {
                for row in rows.iter_mut() {
                    *row = clean(row.take())?
                }
            }
        }
        let mut visuals = HashMap::new();
        match prefs["chat_visual_settings"].take() {
            Value::Array(rows) => {
                for row in rows {
                    visuals.insert(require(&row, "chat_id")?.to_string(), from_value(row)?);
                }
            }
            Value::Object(rows) => {
                for (key, row) in rows {
                    let v = if let Some(id) = row.as_str() {
                        Visual {
                            background_asset_id: Some(id.into()),
                            ..Visual::default()
                        }
                    } else {
                        from_value(row)?
                    };
                    visuals.insert(key, v);
                }
            }
            Value::Null => {}
            _ => bail!("会话外观配置无效"),
        }
        let mut settings: Preferences =
            from_value(clean(prefs.clone())?).context("无法读取偏好设置")?;
        if prefs["personas"].is_null() && !field(&prefs, "username").is_empty() {
            settings.personas[0].name = field(&prefs, "username").to_owned();
            settings.personas[0].description = field(&prefs, "user_description").to_owned();
        }
        if prefs["provider_profiles"].is_null() {
            for p in &mut settings.provider_profiles {
                let stem = if p.provider_type == "tokenPlan" {
                    "token_plan"
                } else {
                    &p.provider_type
                };
                let legacy = |key: &str| field(&prefs, &format!("{stem}_{key}"));
                if !legacy("base_url").is_empty() {
                    p.base_url = legacy("base_url").to_owned()
                }
                if !legacy("model").is_empty() {
                    p.model = legacy("model").to_owned()
                }
                p.api_key = legacy("api_key").to_owned();
                if p.provider_type == field(&prefs, "default_provider") {
                    settings.default_provider_profile_id = p.id.clone()
                }
            }
        }
        for p in &mut settings.provider_profiles {
            if let Some(default) = providers()
                .into_iter()
                .find(|v| v.provider_type == p.provider_type)
            {
                if p.base_url.trim().is_empty() {
                    p.base_url = default.base_url
                }
                if p.model.trim().is_empty() {
                    p.model = default.model
                }
            }
        }
        settings.normalize();
        settings.check_ids()?;
        Ok(Self { settings, visuals })
    }
    pub fn export(&self) -> Result<Vec<u8>> {
        Ok(serde_json::to_vec_pretty(
            &json!({"type":"playbook_settings_snapshot","version":1,"exported_at":now(),"preferences":self.preferences()?}),
        )?)
    }
    pub fn import(bytes: &[u8]) -> Result<Self> {
        let mut doc = decode_json(bytes)?;
        if doc.get("type").is_none()
            && doc.get("version").is_none()
            && let Value::Object(raw_map) = doc
        {
            // Windows shared_preferences stores a map with Flutter's prefix.
            // Require Playbook-specific keys before accepting a bare settings file.
            let mut raw = serde_json::Map::new();
            for (key, value) in raw_map {
                let key = key.strip_prefix("flutter.").unwrap_or(&key).to_string();
                ensure!(raw.insert(key, value).is_none(), "设置中有重复字段");
            }
            ensure!(
                LISTS.iter().any(|k| raw.contains_key(*k))
                    || [
                        "default_provider",
                        "openai_model",
                        "anthropic_model",
                        "deepseek_model",
                        "gemini_model",
                        "mimo_model",
                        "token_plan_model"
                    ]
                    .iter()
                    .any(|k| raw.contains_key(*k)),
                "请选择 Playbook 设置快照或旧版 shared_preferences.json"
            );
            return Self::parse(Value::Object(raw));
        }
        ensure!(
            doc["type"] == "playbook_settings_snapshot" && doc["version"] == 1,
            "请选择 Playbook 设置快照 v1"
        );
        ensure!(
            doc["preferences"]
                .as_object()
                .is_some_and(|m| !m.is_empty()),
            "设置快照为空"
        );
        Self::parse(doc["preferences"].take())
    }
    pub fn apply(self, lib: &mut Library) {
        let mut prefs = self.settings;
        prefs.retain_matching_keys(&lib.settings);
        lib.settings = prefs;
        for chat in &mut lib.chats {
            if let Some(visual) = self.visuals.get(&chat.id) {
                chat.visual = visual.clone()
            }
        }
    }
}

fn rows(doc: &mut Value, key: &str) -> Result<Vec<Value>> {
    match doc[key].take() {
        Value::Array(items) => Ok(items),
        Value::Null => Ok(Vec::new()),
        _ => bail!("数据表 {key} 格式无效"),
    }
}
fn links(items: Vec<Value>, a: &str, b: &str) -> Result<HashMap<String, Vec<String>>> {
    let mut groups: HashMap<String, Vec<String>> = HashMap::new();
    for row in items {
        let id = require(&row, a)?;
        let other = require(&row, b)?;
        let group = groups.entry(id.into()).or_default();
        if !group.iter().any(|id| id == other) {
            group.push(other.to_string())
        }
    }
    Ok(groups)
}

impl Archive {
    pub fn export(&self) -> Result<Vec<u8>> {
        self.validate()?;
        let lib = &self.library;
        let mut doc = json!({"version":2,"exported_at":now(),"preferences":Snapshot::capture(lib).preferences()?,"native":{"version":1,"chats":{},"cards":{},"speakers":{}}});
        for table in TABLES {
            doc[table] = json!([])
        }
        let push = |d: &mut Value, k: &str, v| d[k].as_array_mut().unwrap().push(v);
        for c in &lib.characters {
            push(
                &mut doc,
                "characters",
                encode(c, &["world_book_ids", "card"], &["tags"], &[])?,
            );
            for wid in &c.world_book_ids {
                push(
                    &mut doc,
                    "character_world_books",
                    json!({"character_id":c.id,"world_book_id":wid}),
                )
            }
            if let Some(card) = &c.card {
                doc["native"]["cards"][&c.id] = card.clone()
            }
        }
        doc["world_books"] = json!(lib.worlds);
        for e in &lib.entries {
            push(
                &mut doc,
                "world_book_entries",
                encode(e, &[], &["keywords", "metadata"], &["enabled"])?,
            )
        }
        for c in &lib.chats {
            push(
                &mut doc,
                "chats",
                encode(
                    c,
                    &[
                        "system_override",
                        "character_ids",
                        "world_book_ids",
                        "visual",
                        "pinned",
                        "profile_id",
                        "persona_id",
                        "preset_id",
                    ],
                    &["group_chat_control"],
                    &[],
                )?,
            );
            for id in &c.character_ids {
                push(
                    &mut doc,
                    "chat_characters",
                    json!({"chat_id":c.id,"character_id":id}),
                )
            }
            for id in &c.world_book_ids {
                push(
                    &mut doc,
                    "chat_world_books",
                    json!({"chat_id":c.id,"world_book_id":id}),
                )
            }
            let t = self.threads.get(&c.id);
            doc["native"]["chats"][&c.id] = json!({"system_override":c.system_override,"pinned":c.pinned,"profile_id":c.profile_id,"persona_id":c.persona_id,"preset_id":c.preset_id,"selected":t.and_then(|t|t.last()).map(|m|&m.id)});
            if let Some(t) = t {
                for m in &t.messages {
                    push(
                        &mut doc,
                        "messages",
                        encode(m, &["speaker"], &["attachments"], &["is_canon"])?,
                    );
                    if let Some(name) = &m.speaker {
                        doc["native"]["speakers"][&m.id] = json!(name)
                    }
                }
                for s in &t.states {
                    push(
                        &mut doc,
                        "story_states",
                        encode(s, &[], &[], &["is_active"])?,
                    )
                }
            }
        }
        Ok(serde_json::to_vec(&doc)?)
    }

    pub fn import(bytes: &[u8]) -> Result<Self> {
        Self::from_tables(decode_json(bytes)?)
    }
    fn from_tables(mut doc: Value) -> Result<Self> {
        ensure!(
            doc["version"] == 1 || doc["version"] == 2,
            "请选择 Playbook v1/v2 备份文件"
        );
        ensure!(
            ["characters", "chats", "messages"]
                .iter()
                .all(|k| doc[*k].is_array()),
            "备份缺少角色、会话或消息表"
        );
        let mut archive = Archive::default();
        let lib = &mut archive.library;
        let mut cw = links(
            rows(&mut doc, "character_world_books")?,
            "character_id",
            "world_book_id",
        )?;
        let mut cc = links(
            rows(&mut doc, "chat_characters")?,
            "chat_id",
            "character_id",
        )?;
        let mut ww = links(
            rows(&mut doc, "chat_world_books")?,
            "chat_id",
            "world_book_id",
        )?;
        for row in rows(&mut doc, "characters")? {
            let mut c: Character = decode(row, &["tags"], &[])?;
            if let Some(ids) = cw.remove(&c.id) {
                c.world_book_ids = ids
            }
            if let Some(card) = doc["native"]["cards"].get(&c.id) {
                c.card = Some(card.clone())
            }
            lib.characters.push(c)
        }
        for row in rows(&mut doc, "world_books")? {
            lib.worlds.push(decode(row, &[], &[])?)
        }
        for row in rows(&mut doc, "world_book_entries")? {
            let mut row = row;
            require(&row, "id")?;
            if let Some(s) = row["keywords"]
                .as_str()
                .filter(|s| !s.trim_start().starts_with('['))
            {
                row["keywords"] = json!(
                    s.split([',', '，'])
                        .map(str::trim)
                        .filter(|k| !k.is_empty())
                        .collect::<Vec<_>>()
                );
            }
            lib.entries
                .push(decode(row, &["keywords", "metadata"], &["enabled"])?);
        }
        let mut groups: HashMap<String, Vec<Message>> = HashMap::new();
        let mut states: HashMap<String, Vec<StoryState>> = HashMap::new();
        for row in rows(&mut doc, "messages")? {
            let mut m = message(row)?;
            if let Some(name) = doc["native"]["speakers"][&m.id].as_str() {
                m.speaker = Some(name.into())
            }
            groups.entry(m.chat_id.clone()).or_default().push(m);
        }
        for row in rows(&mut doc, "story_states")? {
            let s: StoryState = decode(row, &[], &["is_active"])?;
            states.entry(s.chat_id.clone()).or_default().push(s);
        }
        for mut row in rows(&mut doc, "chats")? {
            let key = require(&row, "id")?.to_string();
            let extra = &doc["native"]["chats"][&key];
            for k in [
                "system_override",
                "pinned",
                "profile_id",
                "persona_id",
                "preset_id",
            ] {
                if !extra[k].is_null() {
                    row[k] = extra[k].clone()
                }
            }
            let mut c: Chat = decode(row, &["group_chat_control"], &["pinned"])?;
            if let Some(ids) = cc.remove(&key) {
                c.character_ids = ids
            }
            if let Some(ids) = ww.remove(&key) {
                c.world_book_ids = ids
            }
            let mut thread = Thread::new(
                groups.remove(&key).unwrap_or_default(),
                states.remove(&key).unwrap_or_default(),
                None,
            );
            if extra.get("selected").is_some() {
                thread.select_exact(extra["selected"].as_str())?;
            } else {
                thread.select_legacy();
            }
            archive.threads.insert(key, thread);
            lib.chats.push(c)
        }
        ensure!(
            cw.is_empty()
                && cc.is_empty()
                && ww.is_empty()
                && groups.is_empty()
                && states.is_empty(),
            "备份包含无法关联的角色、消息或状态"
        );
        let prefs = doc
            .get_mut("preferences")
            .map(Value::take)
            .unwrap_or_else(|| doc["shared_preferences"].take());
        if !prefs.is_null() {
            Snapshot::parse(prefs)?.apply(lib)
        }
        archive.prepare()?;
        Ok(archive)
    }

    /// Query only the expected real tables. No schema modifications, migration
    /// scripts or preference writes are issued against the original database.
    pub fn legacy_database(path: &Path) -> Result<Self> {
        Self::from_tables(Self::legacy_tables(path)?)
    }

    fn legacy_tables(path: &Path) -> Result<Value> {
        use rusqlite::types::ValueRef;
        let mut db = database::open_read_only(path)?;
        let tx = db.transaction()?;
        let mut doc = json!({"version":2});
        for name in TABLES {
            if name == "settings" {
                continue;
            }
            let exists: bool = tx.query_row(
                "SELECT EXISTS(SELECT 1 FROM sqlite_schema WHERE type='table' AND name=?1)",
                [name],
                |r| r.get(0),
            )?;
            if !exists {
                continue;
            }
            let mut stmt = tx.prepare(&format!("SELECT * FROM {name} ORDER BY rowid"))?;
            let fields = stmt
                .column_names()
                .map(|s| s.to_string())
                .collect::<Vec<_>>();
            let mut records = stmt.query([])?;
            let mut data = Vec::new();
            while let Some(row) = records.next()? {
                let mut record = json!({});
                for (i, key) in fields.iter().enumerate() {
                    record[key] = match row.get_ref(i)? {
                        ValueRef::Text(s) => Value::String(std::str::from_utf8(s)?.to_owned()),
                        ValueRef::Integer(n) => json!(n),
                        ValueRef::Real(n) => json!(n),
                        ValueRef::Null => Value::Null,
                        ValueRef::Blob(_) => bail!("旧数据库字段 {name}.{key} 不是可读取的文本"),
                    };
                }
                data.push(record);
            }
            doc[name] = Value::Array(data)
        }
        tx.commit()?;
        Ok(doc)
    }
}
