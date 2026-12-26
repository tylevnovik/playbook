use crate::*;
use anyhow::{Context as _, Result, ensure};
use std::{
    collections::{HashMap, HashSet},
    io::Write,
    path::Path,
};

#[derive(Default, Clone)]
pub struct Archive {
    pub library: Library,
    pub threads: HashMap<String, Thread>,
}

pub fn atomic_write(path: &Path, bytes: &[u8]) -> Result<()> {
    let dir = path
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or_else(|| Path::new("."));
    let mut tmp = tempfile::NamedTempFile::new_in(dir)?;
    tmp.write_all(bytes)?;
    tmp.as_file().sync_all()?;
    tmp.persist(path).map_err(|e| e.error)?;
    Ok(())
}

fn distinct<'a>(ids: impl Iterator<Item = &'a String>, label: &str) -> Result<HashSet<&'a str>> {
    let mut seen = HashSet::new();
    for id in ids {
        ensure!(
            !id.trim().is_empty() && id.len() <= 1024 && !id.contains('\0'),
            "{label} ID 缺失或无效"
        );
        ensure!(seen.insert(id.as_str()), "{label} ID 重复");
    }
    Ok(seen)
}

impl Thread {
    pub fn validate(&self, id: &str) -> Result<()> {
        distinct(self.states.iter().map(|v| &v.id), "剧情状态")?;
        ensure!(
            self.states.iter().all(|v| v.chat_id == id),
            "剧情状态属于其他会话"
        );
        // Reuse the index built for branch switching. Each node is marked
        // unseen, on the current walk, or verified. Imported lists need not
        // be topologically sorted, and a 100k-node branch cannot overflow
        // the stack or require a second child map.
        let mut mark = vec![0u8; self.messages.len()];
        let mut path = vec![];
        for (i, m) in self.messages.iter().enumerate() {
            ensure!(
                !m.id.trim().is_empty() && m.id.len() <= 1024 && !m.id.contains('\0'),
                "消息 ID 无效"
            );
            ensure!(
                self.indices.get(&m.id) == Some(&i),
                "消息 ID 重复或索引无效"
            );
            ensure!(m.chat_id == id, "消息不属于当前会话");
            ensure!(
                matches!(m.role.as_str(), "assistant" | "system" | "user"),
                "不支持的消息类型"
            );
            let mut cursor = i;
            while mark[cursor] != 2 {
                ensure!(mark[cursor] == 0, "消息树存在循环");
                mark[cursor] = 1;
                path.push(cursor);
                let Some(parent) = &self.messages[cursor].parent_id else {
                    break;
                };
                cursor = *self.indices.get(parent).context("缺少上级消息")?;
            }
            for key in path.drain(..) {
                mark[key] = 2
            }
        }
        Ok(())
    }
    pub fn select_exact(&mut self, leaf: Option<&str>) -> Result<()> {
        if let Some(id) = leaf {
            ensure!(self.message(id).is_some(), "当前分支指向不存在的消息");
            if self.last().is_some_and(|m| m.id == id) {
                return Ok(());
            }
            if !self.active().any(|m| m.id == id) {
                self.select(Some(id))
            }
            let i = self
                .active()
                .position(|m| m.id == id)
                .context("当前分支无效")?;
            self.path.truncate(i + 1);
        }
        Ok(())
    }
}

impl Preferences {
    pub fn check_ids(&self) -> Result<()> {
        distinct(self.provider_profiles.iter().map(|p| &p.id), "模型")?;
        distinct(self.personas.iter().map(|p| &p.id), "身份")?;
        distinct(self.prompt_presets.iter().map(|p| &p.id), "提示词预设")?;
        distinct(self.sampler_presets.iter().map(|p| &p.id), "采样预设")?;
        distinct(self.quick_replies.iter().map(|p| &p.id), "快捷回复")?;
        distinct(
            self.text_replacement_rules.iter().map(|p| &p.id),
            "替换规则",
        )?;
        distinct(self.media_assets.iter().map(|p| &p.id), "素材")?;
        Ok(())
    }

    pub fn without_keys(&self) -> Self {
        let mut result = self.clone();
        for profile in &mut result.provider_profiles {
            profile.api_key.clear()
        }
        result
    }
    /// Never send an existing secret to an endpoint supplied by a file.
    pub fn retain_matching_keys(&mut self, prior: &Self) {
        for profile in &mut self.provider_profiles {
            if profile.api_key.is_empty()
                && let Some(p) = prior.provider_profiles.iter().find(|p| {
                    p.id == profile.id
                        && p.base_url == profile.base_url
                        && p.provider_type == profile.provider_type
                })
            {
                profile.api_key = p.api_key.clone();
            }
        }
    }
}

impl Archive {
    pub fn validate(&self) -> Result<()> {
        let lib = &self.library;
        lib.settings.check_ids()?;
        let cast = distinct(lib.characters.iter().map(|p| &p.id), "角色")?;
        let worlds = distinct(lib.worlds.iter().map(|p| &p.id), "世界书")?;
        distinct(lib.entries.iter().map(|p| &p.id), "词条")?;
        let rooms = distinct(lib.chats.iter().map(|p| &p.id), "会话")?;
        ensure!(
            self.threads.keys().all(|k| rooms.contains(k.as_str())),
            "消息所属的会话不存在"
        );
        ensure!(
            lib.entries
                .iter()
                .all(|v| worlds.contains(v.world_book_id.as_str())),
            "存在没有世界书的词条"
        );
        for c in &lib.characters {
            ensure!(
                c.world_book_ids
                    .iter()
                    .all(|id| worlds.contains(id.as_str())),
                "角色关联的世界书不存在"
            );
        }
        let mut messages = HashSet::new();
        let mut states = HashSet::new();
        for c in &lib.chats {
            ensure!(
                c.world_book_ids
                    .iter()
                    .all(|id| worlds.contains(id.as_str())),
                "会话关联的世界书不存在"
            );
            ensure!(
                c.character_ids.iter().all(|id| cast.contains(id.as_str())),
                "会话关联的角色不存在"
            );
            if let Some(t) = self.threads.get(&c.id) {
                t.validate(&c.id)?;
                ensure!(
                    t.messages.iter().all(|v| messages.insert(&v.id)),
                    "会话间存在重复消息 ID"
                );
                ensure!(
                    t.states.iter().all(|v| states.insert(&v.id)),
                    "会话间存在重复状态 ID"
                );
            }
        }
        Ok(())
    }
    pub fn prepare(&mut self) -> Result<()> {
        self.library.settings.normalize();
        self.validate()?;
        self.library.chats.sort_by(|a, b| {
            b.pinned
                .cmp(&a.pinned)
                .then_with(|| b.updated_at.cmp(&a.updated_at))
        });
        self.library.previews.clear();
        for chat in &self.library.chats {
            let thread = self.threads.entry(chat.id.clone()).or_default();
            // A settings-only restore can remove an identity without reopening
            // the database. Keep the text and attachments, fall back to player.
            let sender = &thread.draft.sender;
            if !sender.is_empty()
                && sender != "dm"
                && self.library.character(sender).is_none()
                && !sender
                    .strip_prefix("persona:")
                    .is_some_and(|k| self.library.settings.personas.iter().any(|p| p.id == k))
            {
                thread.draft.sender.clear()
            }
            self.library
                .previews
                .insert(chat.id.clone(), thread.summary_line());
        }
        Ok(())
    }
}
