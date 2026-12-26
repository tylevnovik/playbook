use super::*;
use anyhow::{Context as _, Result, ensure};
use serde_json::{Value, from_value, json};

#[derive(Clone)]
pub enum Decision {
    Remove(Edit, String),
    Clear,
    Exit,
    Restore(Arc<files::Restore>),
}
pub fn upsert<T>(items: &mut Vec<T>, item: T, key: impl Fn(&T) -> &str) {
    if let Some(old) = items.iter_mut().find(|v| key(v) == key(&item)) {
        *old = item
    } else {
        items.insert(0, item)
    }
}

impl Studio {
    pub fn fail(&mut self, error: anyhow::Error, cx: &mut Context<Self>) {
        let msg = pb::excerpt(&format!("{error:#}"), 220);
        if let Some(e) = &mut self.editor {
            e.error = msg
        } else {
            self.notice.error(msg)
        }
        cx.notify();
    }
    pub fn save_editor(&mut self, w: &mut Window, cx: &mut Context<Self>) {
        let Some(editor) = &mut self.editor else {
            return;
        };
        let kind = editor.edit;
        let result = editor
            .read(cx)
            .and_then(|v| self.apply_edit(kind, v, w, cx));
        match result {
            Ok(()) => {
                self.close_editor(w, cx);
                if kind == Edit::Profile {
                    self.room.preflight.clear()
                }
                if kind != Edit::Rewrite {
                    self.notice.done(self.tr("已保存", "Saved"));
                }
                self.refresh_details(cx);
            }
            Err(err) => self.fail(err, cx),
        }
    }

    fn apply_edit(
        &mut self,
        kind: Edit,
        mut v: Value,
        w: &mut Window,
        cx: &mut Context<Self>,
    ) -> Result<()> {
        let id = v["id"].as_str().unwrap_or_default().to_owned();
        let stamp = pb::now();
        v["updated_at"] = json!(&stamp);
        let prefs = &mut self.lib.settings;
        match kind {
            Edit::Start | Edit::Chat => {
                if let Some(map) = v["visual"]["sprite_asset_ids_by_character_id"].as_object_mut() {
                    map.retain(|_, v| v.is_string())
                }
                let mut chat: Chat = from_value(v)?;
                let cast = &chat.character_ids;
                let group = &mut chat.group_chat_control;
                group.queued_character_ids.retain(|k| cast.contains(k));
                group.disabled_character_ids.retain(|k| cast.contains(k));
                group
                    .depth_prompts_by_character_id
                    .retain(|k, v| cast.contains(k) && !v.trim().is_empty());
                chat.visual
                    .sprite_asset_ids_by_character_id
                    .retain(|id, _| cast.contains(id));
                if kind == Edit::Start {
                    self.start_chat(chat, w, cx)
                } else {
                    // If generation finished while this form was open, a title
                    // edit must not restore an earlier, untouched summary field.
                    if self.editor.as_ref().is_some_and(|form| {
                        form.doc["summary"].as_str() == Some(chat.summary.as_str())
                    }) && let Some(current) = self.lib.chat(&chat.id)
                    {
                        chat.summary.clone_from(&current.summary);
                    }
                    upsert(&mut self.lib.chats, chat, |v| &v.id);
                    self.sort_chats();
                }
            }
            Edit::Character => {
                upsert(&mut self.lib.characters, from_value(v)?, |v| &v.id);
                self.art.invalidate();
            }
            Edit::World => {
                let world: pb::World = from_value(v)?;
                if self.world_key != world.id {
                    self.pager.reset();
                }
                self.world_key = world.id.clone();
                upsert(&mut self.lib.worlds, world, |v| &v.id);
            }
            Edit::Entry => {
                v["metadata"]["primary_keywords"] = v["keywords"].clone();
                // The editor has two placement groups. When an imported entry
                // stays in the same group, retain its exact vendor position.
                if let Some(old) = v["id"].as_str().and_then(|id| self.lib.entry(id))
                    && old.after() == (v["metadata"]["position"] == "after")
                    && let Some(pos) = old.meta(&["position"])
                {
                    v["metadata"]["position"] = pos.clone();
                }
                let entry: pb::Entry = from_value(v)?;
                ensure!(
                    !entry.keywords.is_empty()
                        || entry.metadata.get("constant") == Some(&Value::Bool(true)),
                    "请设置主关键词，或勾选「常驻上下文」"
                );
                upsert(&mut self.lib.entries, entry, |v| &v.id);
            }
            Edit::State => upsert(&mut self.thread.states, from_value(v)?, |v| &v.id),
            Edit::Message => {
                let msg: Message = from_value(v)?;
                let row = self
                    .thread
                    .edit_content(&msg.id, msg.content)
                    .context("找不到消息")?;
                if let Some(run) = self.room.runs.get_mut(&self.chat_key) {
                    run.invalidate_summary();
                }
                if let Some(i) = self.thread.active().position(|m| m.id == msg.id) {
                    self.room.list.remeasure_items(i..i + 1)
                }
                self.update_preview();
                self.save_room(&self.chat_key.clone(), pb::Delta::Upsert(vec![row]), false);
            }
            Edit::Rewrite => self.rewrite(&v, cx)?,
            Edit::Persona => {
                upsert(&mut prefs.personas, from_value(v)?, |x| &x.id);
                self.art.invalidate()
            }
            Edit::Quick => upsert(&mut prefs.quick_replies, from_value(v)?, |x| &x.id),
            Edit::Rule => {
                let rule: pb::Rule = from_value(v)?;
                pb::compile_rule(&rule)?;
                upsert(&mut prefs.text_replacement_rules, rule, |x| &x.id);
            }
            Edit::Preset => upsert(&mut prefs.prompt_presets, from_value(v)?, |x| &x.id),
            Edit::Sampler => upsert(&mut prefs.sampler_presets, from_value(v)?, |x| &x.id),
            Edit::Profile => {
                let profile: pb::Profile = from_value(v)?;
                profile.validate()?;
                if let Some(old) = prefs
                    .provider_profiles
                    .iter()
                    .find(|old| old.id == profile.id)
                    && (old.base_url.trim_end_matches('/')
                        != profile.base_url.trim_end_matches('/')
                        || old.provider_type != profile.provider_type)
                {
                    ensure!(
                        old.api_key.is_empty() || old.api_key != profile.api_key,
                        "切换服务地址或协议时，请先清空原密钥，或填写新服务的密钥"
                    );
                    prefs
                        .model_catalog_snapshots
                        .retain(|v| v.provider_profile_id != profile.id);
                }
                upsert(&mut prefs.provider_profiles, profile, |x| &x.id);
            }
            Edit::Media => {
                let mut media: pb::Media = from_value(v)?;
                media.mime_type = media
                    .data_uri
                    .strip_prefix("data:")
                    .and_then(|v| v.split_once(';'))
                    .context("请选择有效的图片")?
                    .0
                    .into();
                upsert(&mut prefs.media_assets, media, |x| &x.id);
                self.art.invalidate();
            }
        }
        // A different sprite or speaker name can change the wrapping and
        // height of previously measured messages in the virtual list.
        if matches!(kind, Edit::Character | Edit::Media | Edit::Persona)
            || kind == Edit::Chat && self.chat_key == id
        {
            self.room.list.remeasure();
        }
        self.locate_item(kind, &id);
        match kind {
            Edit::Start | Edit::Rewrite => {}
            Edit::Character | Edit::World | Edit::Entry | Edit::Chat => self.save_catalog(),
            Edit::State => self.current_room(false),
            Edit::Message => {}
            _ => self.save_preferences(),
        }
        Ok(())
    }

    pub fn sort_chats(&mut self) {
        self.lib.chats.sort_by(|a, b| {
            b.pinned
                .cmp(&a.pinned)
                .then_with(|| b.updated_at.cmp(&a.updated_at))
        });
    }
    pub fn reindex(&mut self, leaf: Option<&str>) {
        let current = std::mem::take(&mut self.thread);
        self.thread = Thread::new(current.messages, current.states, leaf);
        self.thread.draft = current.draft;
        self.room.reset(self.thread.path.len());
        self.update_preview();
    }
    pub fn update_preview(&mut self) {
        let key = &self.chat_key;
        if let Some(c) = self.lib.chats.iter_mut().find(|c| c.id == *key) {
            c.updated_at = pb::now();
            self.lib.previews.insert(
                key.clone(),
                (
                    self.thread.path.len(),
                    self.thread
                        .last()
                        .map_or(String::new(), |v| pb::excerpt(&v.content, 110)),
                ),
            );
        }
        self.sort_chats();
    }

    pub fn remove(
        &mut self,
        kind: Edit,
        key: &str,
        name: &str,
        w: &mut Window,
        cx: &mut Context<Self>,
    ) {
        let explanation = match kind {
            Edit::Chat => self
                .tr(
                    "将删除会话中的所有消息、分支与故事状态。",
                    "All messages, branches and story states will be deleted.",
                )
                .into(),
            Edit::World => self
                .tr(
                    "会同时删除该世界书的词条，并解除所有关联。",
                    "Its entries and links will be removed.",
                )
                .into(),
            Edit::Character => self
                .tr(
                    "已有消息会保留，角色将从会话中移除。",
                    "Existing messages will remain, without the character link.",
                )
                .into(),
            Edit::Message => format!(
                "{} {} {}",
                self.tr(
                    "将删除这条消息和所有后续分支，共",
                    "Delete this message and all branches, including"
                ),
                self.thread.descendants(key).len(),
                self.tr("条消息。", "messages.")
            ),
            _ => self
                .tr("此操作无法撤销。", "This action cannot be undone.")
                .into(),
        };
        self.dialog.open(
            glass::Question::new(
                self.tr("确认删除？", "Delete this item?"),
                format!("{}\n{explanation}", pb::excerpt(name, 50)),
                self.tr("删除", "Delete"),
            )
            .destructive(),
            Decision::Remove(kind, key.into()),
            w,
            cx,
        );
        cx.notify()
    }
    pub fn answer(&mut self, yes: bool, w: &mut Window, cx: &mut Context<Self>) {
        if let Some(action) = self.dialog.answer(yes, w, cx) {
            match action {
                Decision::Exit => {
                    self.stop_jobs();
                    self.persist_draft();
                    w.remove_window();
                    return;
                }
                Decision::Remove(kind, key) => self.delete(kind, &key, w, cx),
                Decision::Restore(data) => {
                    match self.restore(data, w, cx) {
                        Ok(()) => self.notice.done(
                            self.tr("已恢复，原资料库已备份", "Restored. Local backup kept."),
                        ),
                        Err(e) => self.fail(e, cx),
                    }
                    cx.notify();
                    return;
                }
                Decision::Clear => {
                    if let Err(e) = self.install_archive(pb::Archive::default(), w, cx) {
                        return self.fail(e, cx);
                    }
                }
            }
            self.art.invalidate();
            self.notice.done(self.tr("已删除", "Deleted"));
        }
        cx.notify()
    }
}

impl Studio {
    fn delete(&mut self, kind: Edit, key: &str, w: &mut Window, cx: &mut Context<Self>) {
        let prefs = &mut self.lib.settings;
        match kind {
            Edit::Start | Edit::Rewrite => return,
            Edit::Character => {
                self.lib.characters.retain(|c| c.id != key);
                for c in &mut self.lib.chats {
                    c.character_ids.retain(|k| k != key);
                    c.visual.sprite_asset_ids_by_character_id.remove(key);
                    c.group_chat_control
                        .queued_character_ids
                        .retain(|v| v != key);
                    c.group_chat_control
                        .disabled_character_ids
                        .retain(|v| v != key);
                    c.group_chat_control
                        .depth_prompts_by_character_id
                        .remove(key);
                }
            }
            Edit::World => {
                self.lib.worlds.retain(|b| b.id != key);
                self.lib.entries.retain(|e| e.world_book_id != key);
                if self.extract.target == key {
                    self.extract.target.clear();
                    if !self.extract.result.is_empty() {
                        self.extract.error = self
                            .tr(
                                "目标世界书已删除，请重新选择导入位置",
                                "The destination book was deleted. Choose where to import.",
                            )
                            .into();
                    }
                }
                if self.world_key == key {
                    self.pager.reset();
                    self.world_key = self
                        .lib
                        .worlds
                        .first()
                        .map(|x| x.id.clone())
                        .unwrap_or_default()
                }
                for c in &mut self.lib.chats {
                    c.world_book_ids.retain(|v| v != key)
                }
                for c in &mut self.lib.characters {
                    c.world_book_ids.retain(|v| v != key)
                }
            }
            Edit::Entry => self.lib.entries.retain(|v| v.id != key),
            Edit::Chat => {
                if let Some(run) = self.room.runs.remove(key) {
                    run.cancel.cancel()
                }
                self.room.error.remove(key);
                self.room.retry.remove(key);
                self.lib.chats.retain(|c| c.id != key);
                self.history.remove(key);
                self.lib.previews.remove(key);
                if self.chat_key == key {
                    self.room.switch(&pb::Draft::default(), &self.writer, w, cx);
                    self.chat_key.clear();
                    self.thread = Thread::default();
                    self.visit(Page::Chats, w, cx);
                }
            }
            Edit::Message => {
                let mut doomed = vec![false; self.thread.messages.len()];
                let mut ids = Vec::new();
                for i in self.thread.descendants(key) {
                    doomed[i] = true;
                    ids.push(self.thread.messages[i].id.clone())
                }
                let anchor = self
                    .thread
                    .path
                    .iter()
                    .rev()
                    .find(|&&i| !doomed[i])
                    .map(|&i| self.thread.messages[i].id.clone());
                let mut i = 0;
                self.thread.messages.retain(|_| {
                    let keep = !doomed[i];
                    i += 1;
                    keep
                });
                self.reindex(anchor.as_deref());
                self.save_room(&self.chat_key.clone(), pb::Delta::Remove(ids), false);
            }
            Edit::State => self.thread.states.retain(|v| v.id != key),
            Edit::Persona => {
                prefs.personas.retain(|v| v.id != key);
                for c in &mut self.lib.chats {
                    if c.persona_id.as_deref() == Some(key) {
                        c.persona_id = None
                    }
                }
            }
            Edit::Profile => {
                prefs.provider_profiles.retain(|v| v.id != key);
                for c in &mut self.lib.chats {
                    if c.profile_id.as_deref() == Some(key) {
                        c.profile_id = None
                    }
                }
                prefs
                    .model_catalog_snapshots
                    .retain(|v| v.provider_profile_id != key);
            }
            Edit::Quick => prefs.quick_replies.retain(|v| v.id != key),
            Edit::Rule => prefs.text_replacement_rules.retain(|v| v.id != key),
            Edit::Preset => {
                prefs.prompt_presets.retain(|v| v.id != key);
                for c in &mut self.lib.chats {
                    if c.preset_id.as_deref() == Some(key) {
                        c.preset_id = None
                    }
                }
            }
            Edit::Sampler => prefs.sampler_presets.retain(|v| v.id != key),
            Edit::Media => {
                prefs.media_assets.retain(|v| v.id != key);
                for chat in &mut self.lib.chats {
                    if chat.visual.background_asset_id.as_deref() == Some(key) {
                        chat.visual.background_asset_id = None
                    }
                    chat.visual
                        .sprite_asset_ids_by_character_id
                        .retain(|_, v| v != key);
                }
            }
        }
        if matches!(kind, Edit::Character | Edit::Persona) {
            let who = if kind == Edit::Persona {
                format!("persona:{key}")
            } else {
                key.to_string()
            };
            for draft in self
                .history
                .values_mut()
                .map(|t| &mut t.draft)
                .chain(std::iter::once(&mut self.thread.draft))
            {
                if draft.sender == who {
                    draft.sender.clear()
                }
            }
        }
        if matches!(kind, Edit::Character | Edit::Media | Edit::Persona) {
            self.art.invalidate();
            self.room.list.remeasure();
        }
        if kind == Edit::Profile && self.pending_profile.as_deref() == Some(key) {
            self.cancel_probe(cx)
        }
        self.lib.settings.normalize();
        match kind {
            Edit::Message => {}
            Edit::State => self.current_room(false),
            _ => self.save_catalog(),
        }
        self.refresh_details(cx);
    }
}
