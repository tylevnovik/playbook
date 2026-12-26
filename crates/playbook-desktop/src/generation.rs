use super::*;
use anyhow::{Context as _, Result, ensure};
use pb::{Job, Preview, Update};
use std::{ops::Range, time::Duration};

#[derive(Clone)]
pub enum Intent {
    Reply {
        parent: Option<String>,
        continue_story: bool,
    },
    Summary,
    Rewrite {
        source: Box<Message>,
        range: Range<usize>,
        direction: String,
        append: bool,
    },
}

impl Intent {
    fn instruction(&self) -> Option<String> {
        match self {
            Self::Summary => Some(pb::SUMMARY.into()),
            Self::Reply { continue_story, .. } => continue_story.then(|| pb::CONTINUE.into()),
            Self::Rewrite {
                source,
                range,
                direction,
                append,
            } => {
                let text = &source.content;
                let task = if *append {
                    "Continue immediately AFTER the marked passage without repeating it. Write only the new bridging text"
                } else {
                    "Rewrite only the marked passage"
                };
                Some(format!(
                    "{task} from the perspective of {}. Match the original language, voice and continuity. Return replacement text only, without tags, quotes or speaker labels.\nDirection: {}\nPreceding text:\n{}\n<passage>{}</passage>\nFollowing text:\n{}",
                    source.speaker.as_deref().unwrap_or("the original speaker"),
                    direction,
                    &text[..range.start],
                    &text[range.clone()],
                    &text[range.end..]
                ))
            }
        }
    }
}

pub struct Run {
    pub partial: String,
    pub cancel: pb::Cancel,
    intent: Intent,
    initial_leaf: Option<String>,
    summary_at_start: Option<String>,
}

impl Run {
    pub fn on_branch(&self, thread: &Thread) -> bool {
        thread.last().map(|m| &m.id) == self.initial_leaf.as_ref()
    }
    pub fn invalidate_summary(&mut self) {
        self.summary_at_start = None;
    }
}

impl Studio {
    fn chat_ref(&self) -> Result<&Chat> {
        self.lib.chat(&self.chat_key).context("请选择会话")
    }
    fn draft_message(&self, cx: &App) -> Result<Message> {
        self.lib.user_turn(
            self.chat_ref()?,
            &self.thread,
            &self.writer.read(cx).value(),
            &self.thread.draft.sender,
            self.thread.draft.files.clone(),
        )
    }
    fn prepare(&self, intent: &Intent, extra: Option<&Message>) -> Result<Preview> {
        let chat = self.chat_ref()?;
        let mut history = self.thread.active().collect::<Vec<_>>();
        if let Some(m) = extra {
            history.push(m)
        }
        let until = match intent {
            Intent::Summary => history.len(),
            Intent::Reply { parent, .. } => match parent {
                None => 0,
                Some(id) => {
                    history
                        .iter()
                        .position(|m| m.id == *id)
                        .context("分支已改变，请回到原来的分支再试")?
                        + 1
                }
            },
            Intent::Rewrite { source, .. } => history
                .iter()
                .position(|m| m.id == source.id)
                .context("消息已经移除或分支已改变")?,
        };
        let directive = intent.instruction();
        self.lib.prompt(
            chat,
            &history[..until],
            &self.thread.states,
            directive.as_deref(),
        )
    }
    fn task(&self, intent: &Intent, extra: Option<&Message>) -> Result<Job> {
        ensure!(
            !self.room.runs.contains_key(&self.chat_key),
            "本会话正在生成，请稍候或先停止"
        );
        let chat = self.chat_ref()?;
        let profile = self.lib.settings.profile(chat.profile_id.as_deref());
        profile.ready()?;
        let view = self.prepare(intent, extra)?;
        let stops = self
            .lib
            .settings
            .preset(chat.preset_id.as_deref())
            .stop_strings
            .clone();
        Job::generate(profile.clone(), view, stops)
    }
    fn next_intent(&self, extra: Option<&Message>) -> Intent {
        let last = extra.or_else(|| self.thread.last());
        Intent::Reply {
            parent: last.map(|m| m.id.clone()),
            continue_story: last.is_none_or(|m| m.role != "user"),
        }
    }
    pub fn preview(&mut self, cx: &mut Context<Self>) {
        let result = (|| {
            let draft = if !self.writer.read(cx).value().trim().is_empty()
                || !self.thread.draft.files.is_empty()
            {
                Some(self.draft_message(cx)?)
            } else {
                None
            };
            self.prepare(&self.next_intent(draft.as_ref()), draft.as_ref())
        })();
        self.room.preview = None;
        self.room.preview_error.clear();
        match result {
            Ok(v) => self.room.preview = Some(v),
            Err(e) => self.room.preview_error = e.to_string(),
        }
        cx.notify()
    }
    pub fn send(&mut self, generate: bool, w: &mut Window, cx: &mut Context<Self>) {
        if self.room.runs.contains_key(&self.chat_key) {
            return;
        }
        let result = (|| -> Result<_> {
            let m = self.draft_message(cx)?;
            let intent = self.next_intent(Some(&m));
            let job = if generate {
                Some(self.task(&intent, Some(&m))?)
            } else {
                None
            };
            Ok((m, intent, job))
        })();
        let (message, intent, job) = match result {
            Ok(v) => v,
            Err(e) => {
                self.room.preflight = e.to_string();
                cx.notify();
                return;
            }
        };
        self.room.preflight.clear();
        if let Some(c) = self.lib.chats.iter_mut().find(|c| c.id == self.chat_key)
            && c.title.is_empty()
        {
            c.title = pb::excerpt(&message.content, 30);
        }
        self.room.highlight = None;
        self.thread.push(message.clone(), true);
        self.room.pending_draft = None;
        self.room.draft_changed = false;
        self.room.revision += 1;
        self.thread.draft.files.clear();
        self.thread.draft.text.clear();
        self.writer.update(cx, |s, cx| s.set_value("", w, cx));
        w.focus(&self.writer.focus_handle(cx), cx);
        self.room.error.remove(&self.chat_key);
        self.room.retry.remove(&self.chat_key);
        self.update_preview();
        self.save_sent(message);
        self.refresh_details(cx);
        if let Some(job) = job {
            self.watch(job, intent, cx)
        }
        self.room
            .reset(self.thread.path.len() + usize::from(generate));
        cx.notify()
    }
    pub fn refresh_details(&mut self, cx: &mut Context<Self>) {
        use chat::Panel;
        match self.room.panel {
            Some(Panel::Stats) => {
                self.room.stats = self
                    .lib
                    .chat(&self.chat_key)
                    .map(|c| self.lib.stats(c, &self.thread))
            }
            Some(Panel::Preview) => self.preview(cx),
            _ => {}
        }
    }
    fn request(&mut self, intent: Intent, cx: &mut Context<Self>) {
        match self.task(&intent, None) {
            Ok(job) => self.watch(job, intent, cx),
            Err(e) => self.fail(e, cx),
        }
    }
    pub fn retry(&mut self, cx: &mut Context<Self>) {
        if let Some(intent) = self.room.retry.get(&self.chat_key).cloned() {
            self.request(intent, cx)
        } else {
            self.continue_story(cx)
        }
    }
    pub fn continue_story(&mut self, cx: &mut Context<Self>) {
        self.request(self.next_intent(None), cx)
    }
    pub fn summarize(&mut self, cx: &mut Context<Self>) {
        if self.thread.path.is_empty() {
            self.notice
                .error(self.tr("当前分支还没有消息", "No messages on this branch"));
            cx.notify();
            return;
        }
        self.request(Intent::Summary, cx)
    }
    pub fn regenerate(&mut self, key: &str, cx: &mut Context<Self>) {
        let Some(msg) = self.thread.message(key) else {
            return;
        };
        let parent = msg.parent_id.clone();
        let continue_story = parent
            .as_ref()
            .and_then(|id| self.thread.message(id))
            .is_none_or(|m| m.role != "user");
        self.request(
            Intent::Reply {
                parent,
                continue_story,
            },
            cx,
        )
    }
    pub fn rewrite(&mut self, doc: &serde_json::Value, cx: &mut Context<Self>) -> Result<()> {
        let mut source = self
            .thread
            .message(doc["id"].as_str().unwrap_or_default())
            .context("原消息已移除")?
            .clone();
        if let Some(id) = doc["speaker"].as_str().filter(|s| !s.is_empty()) {
            source.sender_id = Some(id.into());
            source.speaker = None;
            source.speaker = Some(self.lib.speaker(self.chat_ref()?, &source));
        }
        source.content = doc["text"].as_str().context("请输入正文")?.into();
        let range = self
            .editor
            .as_ref()
            .and_then(|e| e.selection("text", cx))
            .unwrap_or(0..source.content.len());
        ensure!(
            source.content.get(range.clone()).is_some(),
            "选区已改变，请重新选择"
        );
        let intent = Intent::Rewrite {
            source: Box::new(source),
            range,
            append: doc["action"] == "append",
            direction: doc["instruction"].as_str().unwrap_or("").into(),
        };
        let job = self.task(&intent, None)?;
        self.watch(job, intent, cx);
        Ok(())
    }
    pub fn cancel(&mut self, cx: &mut Context<Self>) {
        if let Some(run) = self.room.runs.remove(&self.chat_key) {
            run.cancel.cancel();
            self.room.reset(self.thread.path.len());
            self.notice
                .done(self.tr("已停止，原消息已保留", "Stopped. Original messages kept."));
            cx.notify();
        }
    }
    fn watch(&mut self, job: Job, intent: Intent, cx: &mut Context<Self>) {
        let key = self.chat_key.clone();
        self.room.error.remove(&key);
        self.room.retry.remove(&key);
        let Job { events, cancel } = job;
        let initial_leaf = self.thread.last().map(|m| m.id.clone());
        let summary_at_start = if matches!(intent, Intent::Summary) {
            self.lib.chat(&key).map(|c| c.summary.clone())
        } else {
            None
        };
        self.room.highlight = None;
        self.room.runs.insert(
            key.clone(),
            Run {
                partial: String::new(),
                cancel: cancel.clone(),
                intent,
                initial_leaf,
                summary_at_start,
            },
        );
        self.room.reset(self.thread.path.len() + 1);
        cx.notify();
        cx.spawn(async move |view, cx| {
            while let Ok(event) = events.recv().await {
                let mut end = None;
                let mut delta = String::new();
                for value in
                    std::iter::once(event).chain(std::iter::from_fn(|| events.try_recv().ok()))
                {
                    match value {
                        Update::Text(s) => delta.push_str(&s),
                        Update::Done { limited } => end = Some(Ok(limited)),
                        Update::Error(e) => end = Some(Err(e)),
                        Update::Catalog(_) => {}
                    }
                }
                let more = view.update(cx, |s, cx| {
                    let Some(run) = s
                        .room
                        .runs
                        .get_mut(&key)
                        .filter(|run| run.cancel.same(&cancel))
                    else {
                        return false;
                    };
                    run.partial.push_str(&delta);
                    if let Some(end) = end {
                        let run = s.room.runs.remove(&key).unwrap();
                        s.complete(&key, run, end, cx);
                        return false;
                    }
                    if s.chat_key == key {
                        let last = s.thread.path.len();
                        if s.room.list.item_count() > last {
                            s.room.list.remeasure_items(last..last + 1)
                        }
                        cx.notify();
                    }
                    true
                });
                if !matches!(more, Ok(true)) {
                    return;
                }
                cx.background_executor()
                    .timer(Duration::from_millis(28))
                    .await;
            }
            let _ = view.update(cx, |s, cx| {
                if s.room
                    .runs
                    .get(&key)
                    .is_some_and(|r| r.cancel.same(&cancel))
                {
                    let run = s.room.runs.remove(&key).unwrap();
                    s.complete(&key, run, Err("请求已中止".into()), cx)
                }
            });
        })
        .detach()
    }
    fn complete(
        &mut self,
        key: &str,
        run: Run,
        status: Result<bool, String>,
        cx: &mut Context<Self>,
    ) {
        if self.lib.chat(key).is_none() {
            return;
        }
        let result = status.map_err(anyhow::Error::msg).and_then(|limited| {
            self.accept(key, &run)?;
            if limited {
                self.notice
                    .error(self.tr("已达到回复长度上限", "Reply reached the token limit"))
            }
            Ok(())
        });
        if let Err(e) = result {
            self.room.error.insert(key.into(), e.to_string());
            self.room.retry.insert(key.into(), run.intent);
        }
        if self.chat_key == key {
            self.room.reset(self.thread.path.len());
            self.refresh_details(cx);
        }
        cx.notify();
    }
    fn accept(&mut self, key: &str, run: &Run) -> Result<()> {
        let text = run.partial.trim();
        ensure!(!text.is_empty(), "回复为空，请重试");
        let chat = self.lib.chat(key).context("会话已移除")?;
        let thread = if self.chat_key == key {
            &mut self.thread
        } else {
            self.history.get_mut(key).context("会话已移除")?
        };
        let select = run.on_branch(thread);
        let mut summary = None;
        let messages = match &run.intent {
            Intent::Reply { parent, .. } => {
                ensure!(
                    parent.as_ref().is_none_or(|k| thread.message(k).is_some()),
                    "上文已移除"
                );
                self.lib.reply(chat, parent.clone(), text)?
            }
            Intent::Summary => {
                ensure!(
                    select && run.summary_at_start.as_ref() == Some(&chat.summary),
                    "{}",
                    if self.lib.settings.language == "en" {
                        "The branch, messages or summary changed. Kept your current summary. Retry on this branch."
                    } else {
                        "分支、正文或摘要有改动，已保留当前摘要。可在当前分支重新生成"
                    }
                );
                summary = Some(text.to_string());
                vec![]
            }
            Intent::Rewrite {
                source,
                range,
                append,
                ..
            } => {
                ensure!(thread.message(&source.id).is_some(), "原文已移除");
                let mut m = (**source).clone();
                let region = if *append {
                    range.end..range.end
                } else {
                    range.clone()
                };
                m.content.replace_range(region, text);
                m.created_at = pb::now();
                m.id = pb::id();
                m.tokens_used = None;
                m.is_canon = false;
                vec![m]
            }
        };
        for m in &messages {
            thread.push(m.clone(), select)
        }
        self.lib.previews.insert(key.into(), thread.summary_line());
        let summary_updated = self.tr("前情摘要已更新", "Summary updated");
        if let Some(c) = self.lib.chats.iter_mut().find(|c| c.id == key) {
            if let Some(value) = summary {
                c.summary = value;
                self.notice.done(summary_updated)
            }
            c.updated_at = pb::now();
        }
        self.sort_chats();
        self.save_room(key, pb::Delta::Upsert(messages), true);
        Ok(())
    }
}

impl Studio {
    pub fn cancel_probe(&mut self, cx: &mut Context<Self>) {
        if let Some(job) = self.probe_cancel.take() {
            job.cancel()
        }
        self.pending_profile = None;
        cx.notify()
    }
    pub fn probe(&mut self, id: &str, catalog: bool, cx: &mut Context<Self>) {
        if self.pending_profile.is_some() {
            return;
        }
        let Some(mut profile) = self
            .lib
            .settings
            .provider_profiles
            .iter()
            .find(|p| p.id == id)
            .cloned()
        else {
            return;
        };
        let baseline = profile.clone();
        let job = if catalog {
            Job::models(profile.clone())
        } else {
            profile.max_tokens = profile.max_tokens.min(32);
            profile.tools_json = None;
            Preview::task(&profile, "Reply with OK only.", "Connection test")
                .and_then(|request| Job::generate(profile.clone(), request, vec![]))
        };
        let job = match job {
            Ok(v) => v,
            Err(e) => return self.fail(e, cx),
        };
        self.pending_profile = Some(id.into());
        self.probe_cancel = Some(job.cancel.clone());
        cx.notify();
        cx.spawn(async move |view, cx| {
            let mut result = Err(anyhow::anyhow!("服务已断开"));
            while let Ok(value) = job.events.recv().await {
                match value {
                    Update::Text(_) => continue,
                    Update::Done { .. } => result = Ok(None),
                    Update::Catalog(items) => result = Ok(Some(items)),
                    Update::Error(e) => result = Err(anyhow::Error::msg(e)),
                }
                break;
            }
            let _ = view.update(cx, |s, cx| {
                if !s.probe_cancel.as_ref().is_some_and(|c| c.same(&job.cancel)) {
                    return;
                }
                s.pending_profile = None;
                s.probe_cancel = None;
                if !s.lib.settings.provider_profiles.contains(&baseline) {
                    cx.notify();
                    return;
                }
                match result {
                    Ok(None) => s.notice.done(s.tr("模型响应正常", "Model responded")),
                    Ok(Some(entries)) => {
                        let count = entries.len();
                        actions::upsert(
                            &mut s.lib.settings.model_catalog_snapshots,
                            pb::Catalog {
                                provider_profile_id: profile.id,
                                provider_type: profile.provider_type,
                                base_url: profile.base_url,
                                fetched_at: pb::now(),
                                entries,
                            },
                            |v| &v.provider_profile_id,
                        );
                        s.save_preferences();
                        s.notice.done(format!(
                            "{} {count}",
                            s.tr("已更新模型目录", "Models refreshed")
                        ));
                    }
                    Err(e) => s.notice.error(e.to_string()),
                }
                cx.notify();
            });
        })
        .detach()
    }
    pub fn start_extraction(&mut self, cx: &mut Context<Self>) {
        if self.extract.job.is_some() {
            return;
        }
        let profile = self.lib.settings.profile(None);
        let source = self.extract.input.read(cx).value().to_string();
        let job = (|| {
            ensure!(!source.trim().is_empty(), "请先填入原文");
            let mut profile = profile.clone();
            profile.tools_json = None;
            let preview = Preview::task(&profile, pb::EXTRACT, &source)?;
            Job::generate(profile, preview, vec![])
        })();
        let job = match job {
            Ok(v) => v,
            Err(e) => {
                self.extract.error = e.to_string();
                cx.notify();
                return;
            }
        };
        self.extract.job = Some(job.cancel.clone());
        self.extract.error.clear();
        cx.notify();
        cx.spawn(async move |view, cx| {
            let mut text = String::new();
            let mut result = Err(anyhow::anyhow!("提取已中止"));
            while let Ok(update) = job.events.recv().await {
                match update {
                    Update::Text(t) => {
                        text.push_str(&t);
                        continue;
                    }
                    Update::Done { .. } => result = pb::findings(&text),
                    Update::Catalog(_) => continue,
                    Update::Error(e) => result = Err(anyhow::Error::msg(e)),
                }
                break;
            }
            let _ = view.update(cx, |s, cx| {
                if !s.extract.job.as_ref().is_some_and(|c| c.same(&job.cancel)) {
                    return;
                }
                s.extract.job = None;
                match result {
                    Err(e) => s.extract.error = e.to_string(),
                    Ok(v) => {
                        s.extract.result_source = source;
                        s.extract.result = v.into_iter().map(|row| (true, row)).collect();
                    }
                }
                cx.notify();
            });
        })
        .detach()
    }
}

impl Studio {
    pub fn draft_changed(&mut self, cx: &mut Context<Self>) {
        self.room.preflight.clear();
        if self.chat_key.is_empty() {
            return;
        }
        self.thread.draft.text = self.writer.read(cx).value().to_string();
        self.room.draft_changed = true;
        self.room.revision += 1;
        let rev = self.room.revision;
        self.room.pending_draft = Some(cx.spawn(async move |view, cx| {
            cx.background_executor()
                .timer(Duration::from_millis(190))
                .await;
            let _ = view.update(cx, |s, cx| {
                if s.room.revision == rev && s.room.panel == Some(chat::Panel::Preview) {
                    s.preview(cx)
                }
            });
            cx.background_executor()
                .timer(Duration::from_millis(280))
                .await;
            let _ = view.update(cx, |s, cx| {
                if s.room.revision == rev {
                    s.persist_draft();
                    cx.notify()
                }
            });
        }));
        cx.notify();
    }
}
