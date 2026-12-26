use crate::{
    backup::{clean, decode_json, field, message},
    *,
};
use anyhow::{Context as _, Result, ensure};
use serde_json::{Value, from_value, json};
use std::collections::{BTreeMap, HashMap};

pub(crate) fn strings(input: &Value) -> Vec<String> {
    match input {
        Value::Array(a) => a
            .iter()
            .filter_map(|s| {
                s.as_str()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(str::to_owned)
            })
            .collect(),
        Value::String(s) => s
            .split([',', '，', '\n'])
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(str::to_owned)
            .collect(),
        _ => Vec::new(),
    }
}
pub struct ImportedChat {
    pub chat: Chat,
    pub thread: Thread,
    names: BTreeMap<String, String>,
}

impl Library {
    fn member_names(&self, chat: &Chat) -> BTreeMap<String, String> {
        self.cast(chat)
            .map(|c| (c.id.clone(), c.name.clone()))
            .collect()
    }

    pub fn session_export(&self, c: &Chat, t: &Thread, auto: bool) -> Result<Vec<u8>> {
        let mut file = json!({
            "type":if auto{"playbook_chat_auto_backup"}else{"playbook_chat_session"},
            "version":1,"exported_at":now(),"chat":c,"messages":t.messages,"story_states":t.states,
            "selected":t.last().map(|v|&v.id),"member_names":self.member_names(c)
        });
        if auto {
            file["stats"] = json!(self.stats(c, t))
        }
        Ok(serde_json::to_vec_pretty(&file)?)
    }
    pub fn group_export(&self, c: &Chat) -> Result<Vec<u8>> {
        let g = &c.group_chat_control;
        Ok(serde_json::to_vec_pretty(&json!({
            "id":c.id,"name":c.label(),"members":c.character_ids,"disabled_members":g.disabled_character_ids,
            "chat_id":c.id,"chats":[c.id],"activation_strategy":i32::from(g.activation_mode!="natural"),
            "generation_mode":match g.generation_mode.as_str(){"append"=>1,"appendDisabled"=>2,_=>0},
            "allow_self_responses":false,"auto_mode_delay":g.auto_mode_delay_seconds,
            "group_queue":g.queued_character_ids,"group_depth_prompts":g.depth_prompts_by_character_id,
            "generation_mode_join_prefix":"","generation_mode_join_suffix":"",
            "playbook":{"type":"playbook_sillytavern_group","version":1,"title":c.title,"summary":c.summary,
            "character_ids":c.character_ids,"world_book_ids":c.world_book_ids,
            "member_names":self.member_names(c),"group_chat_control":g}
        }))?)
    }
    pub fn jsonl_export(&self, c: &Chat, t: &Thread) -> Result<Vec<u8>> {
        let mut out = vec![];
        let name = self.cast(c).next().map_or("Assistant", |c| &c.name);
        let header = json!({"user_name":self.settings.persona(c.persona_id.as_deref()).name,"character_name":name,
            "chat_metadata":{"playbook":{"type":"playbook_sillytavern_chat_jsonl","version":1,
            "title":c.title,"summary":c.summary,"character_ids":c.character_ids,"world_book_ids":c.world_book_ids,
            "group_chat_control":c.group_chat_control,"member_names":self.member_names(c)}}});
        serde_json::to_writer(&mut out, &header)?;
        for m in t.active() {
            let mut row = json!({"name":self.speaker(c,m),"is_user":m.role=="user","is_system":m.role=="system","mes":m.content,
                "send_date":m.created_at,"extra":{"playbook":{"id":m.id,"parent_id":m.parent_id,"role":m.role,
                "sender_id":m.sender_id,"is_canon":m.is_canon,"tokens_used":m.tokens_used,"attachments":m.attachments}}});
            let variants = t.siblings(m);
            if variants.len() > 1 {
                row["swipes"] = json!(
                    variants
                        .iter()
                        .map(|&i| &t.messages[i].content)
                        .collect::<Vec<_>>()
                );
                row["swipe_id"] = json!(
                    variants
                        .iter()
                        .position(|&i| t.messages[i].id == m.id)
                        .unwrap_or(0)
                );
            }
            out.push(b'\n');
            serde_json::to_writer(&mut out, &row)?;
        }
        Ok(out)
    }
}

impl ImportedChat {
    pub fn parse(bytes: &[u8]) -> Result<Self> {
        if let Ok(mut doc) = decode_json(bytes) {
            if doc["members"].is_array() {
                return Self::group(doc);
            }
            if doc["mes"].is_string() || doc["chat_metadata"].is_object() {
                return Self::jsonl(bytes);
            }
            ensure!(
                matches!(
                    field(&doc, "type"),
                    "playbook_chat_session" | "playbook_chat_auto_backup"
                ) && doc["version"] == 1
                    && doc["chat"].is_object()
                    && doc["messages"].is_array(),
                "请选择 Playbook 会话、SillyTavern JSONL 或群组 JSON"
            );
            let mut chat: Chat = from_value(clean(doc["chat"].take())?)?;
            chat.id = id();
            if chat.created_at.is_empty() {
                chat.created_at = now()
            }
            chat.updated_at = now();
            chat.pinned = false;
            let mut messages = vec![];
            let mut mapping = HashMap::new();
            for row in doc["messages"].as_array_mut().unwrap().drain(..) {
                let mut m = message(row)?;
                ensure!(
                    !m.id.is_empty() && !mapping.contains_key(&m.id),
                    "消息 ID 缺失或重复"
                );
                let new_id = id();
                mapping.insert(m.id, new_id.clone());
                m.id = new_id;
                m.chat_id = chat.id.clone();
                messages.push(m)
            }
            for m in &mut messages {
                if let Some(key) = &m.parent_id {
                    m.parent_id = Some(mapping.get(key).context("无法关联上级消息")?.clone())
                }
            }
            let mut states = vec![];
            if let Some(items) = doc["story_states"].as_array_mut() {
                for row in items.drain(..) {
                    let mut s: StoryState = from_value(clean(row)?)?;
                    s.id = id();
                    s.chat_id = chat.id.clone();
                    states.push(s)
                }
            }
            let selected = doc["selected"]
                .as_str()
                .map(|k| mapping.get(k).map(String::as_str).context("找不到当前分支"))
                .transpose()?;
            let mut thread = Thread::new(messages, states, selected);
            thread.validate(&chat.id)?;
            if doc.get("selected").is_some() {
                thread.select_exact(selected)?;
            } else {
                thread.select_legacy();
            }
            let names = if doc["member_names"].is_object() {
                from_value(doc["member_names"].take())?
            } else {
                BTreeMap::new()
            };
            return Ok(Self {
                chat,
                thread,
                names,
            });
        }
        Self::jsonl(bytes)
    }

    fn group(v: Value) -> Result<Self> {
        let pb = &v["playbook"];
        let mut members = strings(&pb["character_ids"]);
        if members.is_empty() {
            members = strings(&v["members"])
        }
        ensure!(!members.is_empty(), "群组中没有角色");
        let mut names: BTreeMap<String, String> = if pb["member_names"].is_object() {
            from_value(pb["member_names"].clone())?
        } else {
            Default::default()
        };
        for m in &members {
            let name = m.rsplit(['/', '\\']).next().unwrap_or(m);
            names
                .entry(m.clone())
                .or_insert_with(|| name.strip_suffix(".png").unwrap_or(name).into());
        }
        let group_chat_control = if pb["group_chat_control"].is_object() {
            from_value(pb["group_chat_control"].clone())?
        } else {
            Group {
                activation_mode: match v["activation_strategy"].as_i64() {
                    Some(1) => "list",
                    Some(2) => "order",
                    _ => "natural",
                }
                .into(),
                generation_mode: match v["generation_mode"].as_i64() {
                    Some(1) => "append",
                    Some(2) => "appendDisabled",
                    _ => "swap",
                }
                .into(),
                disabled_character_ids: strings(&v["disabled_members"]),
                auto_mode_delay_seconds: v["auto_mode_delay"].as_u64().unwrap_or(5).clamp(1, 3600)
                    as u32,
                queued_character_ids: strings(&v["group_queue"]),
                depth_prompts_by_character_id: if v["group_depth_prompts"].is_object() {
                    from_value(v["group_depth_prompts"].clone())?
                } else {
                    Default::default()
                },
            }
        };
        let title = pb["title"]
            .as_str()
            .or_else(|| v["name"].as_str())
            .unwrap_or("Imported group")
            .to_string();
        let summary = pb["summary"]
            .as_str()
            .or_else(|| v["scenario"].as_str())
            .unwrap_or_default()
            .to_string();
        let chat = Chat {
            id: id(),
            title,
            summary,
            group_chat_control,
            character_ids: members,
            world_book_ids: strings(&pb["world_book_ids"]),
            created_at: now(),
            updated_at: now(),
            ..Default::default()
        };
        Ok(Self {
            chat,
            thread: Thread::default(),
            names,
        })
    }

    fn jsonl(bytes: &[u8]) -> Result<Self> {
        let mut chat = Chat {
            id: id(),
            created_at: now(),
            updated_at: now(),
            ..Default::default()
        };
        let mut names = BTreeMap::new();
        let mut messages = vec![];
        let mut parent = None;
        let mut header = false;
        for (i, line) in std::str::from_utf8(bytes)?
            .trim_start_matches('\u{feff}')
            .lines()
            .enumerate()
        {
            if line.trim().is_empty() {
                continue;
            }
            let row: Value = serde_json::from_str(line)
                .with_context(|| format!("第 {} 行不是有效的 JSONL", i + 1))?;
            if messages.is_empty()
                && !header
                && row["mes"].is_null()
                && (row["chat_metadata"].is_object() || row["character_name"].is_string())
            {
                header = true;
                let meta = &row["chat_metadata"]["playbook"];
                chat.title = meta["title"]
                    .as_str()
                    .or_else(|| row["character_name"].as_str())
                    .unwrap_or_default()
                    .into();
                chat.summary = field(meta, "summary").to_string();
                chat.character_ids = strings(&meta["character_ids"]);
                chat.world_book_ids = strings(&meta["world_book_ids"]);
                if meta["group_chat_control"].is_object() {
                    chat.group_chat_control = from_value(meta["group_chat_control"].clone())?
                }
                if meta["member_names"].is_object() {
                    names = from_value(meta["member_names"].clone())?
                }
                continue;
            }
            let fallback = row["mes"].as_str().context("JSONL 消息缺少 mes")?;
            let extra = &row["extra"]["playbook"];
            let role = if row["is_system"] == true {
                "system"
            } else if row["is_user"] == true {
                "user"
            } else {
                "assistant"
            };
            let mut swipes = row["swipes"]
                .as_array()
                .into_iter()
                .flatten()
                .filter_map(Value::as_str)
                .collect::<Vec<_>>();
            let selected = row["swipe_id"].as_u64().unwrap_or(0) as usize;
            let choice = if selected >= swipes.len() {
                swipes
                    .iter()
                    .position(|&s| s == fallback)
                    .unwrap_or_else(|| {
                        swipes.push(fallback);
                        swipes.len() - 1
                    })
            } else {
                selected
            };
            let mut selected_id = None;
            for (i, body) in swipes.into_iter().enumerate() {
                let mut m = Message::new(&chat.id, parent.clone(), role, body);
                m.speaker = row["name"].as_str().map(str::to_string);
                m.sender_id = extra["sender_id"].as_str().map(str::to_string);
                if let Some(stamp) = row["send_date"].as_str() {
                    m.created_at = stamp.into()
                }
                if i == choice {
                    selected_id = Some(m.id.clone());
                    m.is_canon = extra["is_canon"].as_bool().unwrap_or(true);
                    m.tokens_used = extra["tokens_used"].as_u64().map(|n| n as usize);
                    if extra["attachments"].is_array() {
                        m.attachments = from_value(extra["attachments"].clone())?
                    }
                }
                messages.push(m)
            }
            parent = selected_id;
        }
        ensure!(header || !messages.is_empty(), "未找到会话内容");
        let thread = Thread::new(messages, vec![], parent.as_deref());
        Ok(Self {
            chat,
            thread,
            names,
        })
    }

    /// A session file carries references, not permission to fetch a character
    /// or an image. Resolve known identities and create only named cast stubs.
    pub fn attach(mut self, lib: &mut Library) -> (Chat, Thread) {
        let c = &mut self.chat;
        let mut mapping = HashMap::new();
        for key in &c.character_ids {
            if mapping.contains_key(key) {
                continue;
            }
            let name = self
                .names
                .get(key)
                .map(String::as_str)
                .unwrap_or_default()
                .trim();
            let existing = lib.character(key).or_else(|| {
                lib.characters
                    .iter()
                    .find(|v| !name.is_empty() && v.name == name)
            });
            let link = if let Some(actor) = existing {
                actor.id.clone()
            } else if !name.is_empty() {
                let id = id();
                lib.characters.push(Character {
                    id: id.clone(),
                    name: name.to_string(),
                    created_at: now(),
                    updated_at: now(),
                    ..Default::default()
                });
                id
            } else {
                continue;
            };
            mapping.insert(key.clone(), link);
        }
        let remap = |ids: &mut Vec<String>| {
            *ids = ids
                .iter()
                .filter_map(|id| mapping.get(id).cloned())
                .collect()
        };
        remap(&mut c.character_ids);
        remap(&mut c.group_chat_control.disabled_character_ids);
        remap(&mut c.group_chat_control.queued_character_ids);
        let group = &mut c.group_chat_control;
        group.depth_prompts_by_character_id =
            std::mem::take(&mut group.depth_prompts_by_character_id)
                .into_iter()
                .filter_map(|(k, v)| mapping.get(&k).map(|id| (id.clone(), v)))
                .collect();
        c.visual.sprite_asset_ids_by_character_id =
            std::mem::take(&mut c.visual.sprite_asset_ids_by_character_id)
                .into_iter()
                .filter_map(|(k, v)| mapping.get(&k).map(|id| (id.clone(), v)))
                .collect();
        c.world_book_ids.retain(|id| lib.world(id).is_some());
        for m in &mut self.thread.messages {
            if let Some(target) = m.sender_id.as_ref().and_then(|k| mapping.get(k)) {
                m.sender_id = Some(target.clone())
            }
        }
        for s in &mut self.thread.states {
            if let Some(target) = s.target_id.as_ref().and_then(|k| mapping.get(k)) {
                s.target_id = Some(target.clone())
            }
        }
        (self.chat, self.thread)
    }
}
