use super::*;
use files::Export;
use glass::{Choice, Picker, ProgressView, action_menu};
use gpui::component::{scroll::Scrollbar, text::TextView};

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Panel {
    Story,
    Preview,
    Stats,
    Branches,
}
pub struct ChatUi {
    pub draft_changed: bool,
    pub pending_draft: Option<Task<()>>,
    pub list: ListState,
    pub panel: Option<Panel>,
    pub scroll: ScrollHandle,
    pub compare: String,
    pub highlight: Option<String>,
    pub preview: Option<pb::Preview>,
    pub stats: Option<pb::Stats>,
    preview_limit: usize,
    expanded: std::collections::HashSet<usize>,
    turn_limit: usize,
    pub runs: HashMap<String, generation::Run>,
    pub error: HashMap<String, String>,
    pub retry: HashMap<String, generation::Intent>,
    pub preview_error: String,
    pub preflight: String,
    pub revision: u64,
}
impl Default for ChatUi {
    fn default() -> Self {
        Self {
            draft_changed: false,
            pending_draft: None,
            list: ListState::new(0, ListAlignment::Top, px(250.)),
            panel: None,
            scroll: ScrollHandle::new(),
            compare: String::new(),
            highlight: None,
            preview: None,
            stats: None,
            preview_limit: 24,
            expanded: Default::default(),
            turn_limit: 20,
            runs: HashMap::new(),
            error: HashMap::new(),
            retry: HashMap::new(),
            preview_error: String::new(),
            preflight: String::new(),
            revision: 0,
        }
    }
}
impl ChatUi {
    pub fn switch(
        &mut self,
        draft: &pb::Draft,
        writer: &Entity<TextareaState>,
        w: &mut Window,
        cx: &mut Context<Studio>,
    ) {
        self.pending_draft = None;
        self.draft_changed = false;
        writer.update(cx, |s, cx| s.set_value(draft.text.clone(), w, cx));
        self.panel = None;
        self.preview = None;
        self.stats = None;
        self.preflight.clear();
        self.revision += 1;
    }
    pub fn reset(&self, count: usize) {
        self.list.reset(count);
        self.list.set_follow_mode(FollowMode::Tail);
    }
}

#[derive(Clone, Copy)]
enum ChatCommand {
    Edit,
    Summary,
    Stats,
    Export(Export),
    Extract,
    Delete,
}

#[derive(Clone, Copy)]
enum MessageCommand {
    Copy,
    Edit,
    Rewrite,
    Variant,
    Canon,
    Branch,
    Delete,
}

impl Studio {
    fn chat_head(&self, chat: &Chat, thin: bool, p: Palette, cx: &Context<Self>) -> Div {
        let tr = |zh, en| self.tr(zh, en);
        let key = chat.id.clone();
        let mut options = vec![
            Choice::command(tr("会话设置", "Chat settings"), ChatCommand::Edit),
            Choice::command(tr("生成前情摘要", "Summarize"), ChatCommand::Summary),
            Choice::command(tr("会话统计", "Statistics"), ChatCommand::Stats),
            Choice::command(tr("提取角色与词条", "Extract lore"), ChatCommand::Extract),
            Choice::heading(tr("导出", "Export")),
            Choice::command("Playbook JSON", ChatCommand::Export(Export::Chat)),
            Choice::command("SillyTavern JSONL", ChatCommand::Export(Export::Jsonl)),
            Choice::command(
                tr("备份与统计", "Backup with statistics"),
                ChatCommand::Export(Export::Auto),
            ),
            Choice::command(
                tr("统计 JSON", "Statistics JSON"),
                ChatCommand::Export(Export::Stats),
            ),
        ];
        if chat.character_ids.len() > 1 {
            options.push(Choice::command(
                "SillyTavern Group",
                ChatCommand::Export(Export::Group),
            ))
        }
        options.push(Choice::command(
            tr("删除会话", "Delete chat"),
            ChatCommand::Delete,
        ));
        let more = action_menu(
            "chat-menu",
            tr("更多", "More"),
            options,
            cx.listener(move |s, cmd: &ChatCommand, w, cx| match cmd {
                ChatCommand::Edit => s.edit(Edit::Chat, &key, w, cx),
                ChatCommand::Summary => s.summarize(cx),
                ChatCommand::Stats => s.show_panel(Panel::Stats, cx),
                ChatCommand::Extract => s.extract_current(w, cx),
                ChatCommand::Export(kind) => s.export_file(*kind, &key, cx),
                ChatCommand::Delete => s.remove(Edit::Chat, &key, "", w, cx),
            }),
        );
        let panel = |id, label, ic, page| {
            let button = ActionButton::new(
                id,
                label,
                cx.listener(move |s, _, _, cx| s.show_panel(page, cx)),
            )
            .style(if self.room.panel == Some(page) {
                ButtonStyle::Tinted
            } else {
                ButtonStyle::Gray
            })
            .small();
            target(
                id,
                if thin {
                    button.symbol_only(ic)
                } else {
                    button.icon(ic)
                },
            )
        };
        let names = self
            .lib
            .cast(chat)
            .map(|c| c.name.as_str())
            .collect::<Vec<_>>();
        let detail = if names.is_empty() {
            tr("自由对话", "Free chat").to_string()
        } else {
            names.join("  ·  ")
        };
        row()
            .gap(px(10.))
            .w_full()
            .flex_shrink_0()
            .h(px(59.))
            .pr(px(8.))
            .child(
                ActionButton::new(
                    "back",
                    tr("所有会话", "All chats"),
                    cx.listener(|s, _, w, cx| s.visit(Page::Chats, w, cx)),
                )
                .symbol_only(I::ArrowLeft)
                .style(ButtonStyle::Plain)
                .small(),
            )
            .child(
                col()
                    .flex_1()
                    .gap(px(3.))
                    .child(bold(chat.label().to_owned(), 20., p.ink).truncate())
                    .child(text(detail, 12.5, p.muted).truncate()),
            )
            .child(target(
                "scene-options",
                ActionButton::new(
                    "scene-options",
                    tr("背景与立绘", "Scene artwork"),
                    cx.listener(|s, _, w, cx| {
                        s.edit(Edit::Chat, &s.chat_key.clone(), w, cx);
                        if let Some(e) = &mut s.editor {
                            e.active = 3;
                        }
                    }),
                )
                .small()
                .symbol_only(I::Image)
                .style(if chat.visual.background_asset_id.is_some() {
                    ButtonStyle::Tinted
                } else {
                    ButtonStyle::Gray
                }),
            ))
            .child(panel(
                "preview",
                tr("提示词预览", "Prompt"),
                I::ScanText,
                Panel::Preview,
            ))
            .child(panel(
                "story",
                tr("故事状态", "Story"),
                I::PanelRight,
                Panel::Story,
            ))
            .child(more)
    }

    fn avatar(&self, chat: &Chat, m: &Message, p: Palette) -> Div {
        if let Some(key) = m.sender_id.as_deref() {
            if let Some(c) = self.lib.character(key) {
                return self.art.portrait(c, 38., p);
            }
            if let Some(id) = key.strip_prefix("persona:") {
                return self
                    .art
                    .persona(self.lib.settings.persona(Some(id)), 38., p);
            }
            if key == "dm" {
                return row()
                    .size(px(38.))
                    .rounded_full()
                    .bg(rgb(p.selected))
                    .justify_center()
                    .child(icon(I::Feather, 19., p.blue));
            }
        }
        if m.role == "user" {
            self.art.persona(
                self.lib.settings.persona(chat.persona_id.as_deref()),
                38.,
                p,
            )
        } else if let Some(actor) = self
            .lib
            .cast(chat)
            .next()
            .filter(|_| chat.character_ids.len() == 1)
        {
            self.art.portrait(actor, 38., p)
        } else {
            badge_for(&self.lib.speaker(chat, m), 38., p)
        }
    }

    fn message_menu(&self, m: &Message, cx: &Context<Self>) -> impl IntoElement + use<> {
        let key = m.id.clone();
        let tr = |zh, en| self.tr(zh, en);
        let mut items = vec![
            Choice::command(tr("复制原文", "Copy"), MessageCommand::Copy),
            Choice::command(tr("编辑消息", "Edit"), MessageCommand::Edit),
        ];
        if m.role == "assistant" {
            items.push(Choice::command(
                tr("生成其他回复", "Regenerate"),
                MessageCommand::Variant,
            ))
        }
        items.push(Choice::command(
            tr("改写或续写选区", "Rewrite selection"),
            MessageCommand::Rewrite,
        ));
        items.push(Choice::command(
            tr("从这里分支", "Branch from here"),
            MessageCommand::Branch,
        ));
        items.push(Choice::command(
            if m.is_canon {
                tr("解除主线", "Unpin branch")
            } else {
                tr("设为主线", "Make canonical")
            },
            MessageCommand::Canon,
        ));
        items.push(Choice::command(
            tr("删除及后续分支", "Delete subtree"),
            MessageCommand::Delete,
        ));
        action_menu(
            format!("message-{key}"),
            "···",
            items,
            cx.listener(move |s, cmd: &MessageCommand, w, cx| {
                let Some(m) = s.thread.message(&key) else {
                    return;
                };
                match cmd {
                    MessageCommand::Copy => {
                        cx.write_to_clipboard(ClipboardItem::new_string(m.content.clone()));
                        s.notice.done(s.tr("已复制", "Copied"));
                        cx.notify()
                    }
                    MessageCommand::Edit => s.edit(Edit::Message, &key, w, cx),
                    MessageCommand::Variant => s.regenerate(&key, cx),
                    MessageCommand::Rewrite => s.edit(Edit::Rewrite, &key, w, cx),
                    MessageCommand::Branch => {
                        let idx = s.thread.active().position(|m| m.id == key);
                        if let Some(idx) = idx {
                            s.thread.path.truncate(idx + 1)
                        }
                        s.update_preview();
                        s.current_room(false);
                        s.refresh_details(cx);
                        s.room.reset(s.thread.path.len());
                        w.focus(&s.writer.focus_handle(cx), cx);
                        s.notice.done(s.tr(
                            "下一条消息将在此处分支",
                            "Your next message will create a branch",
                        ));
                        cx.notify()
                    }
                    MessageCommand::Canon => {
                        let rows = s.thread.toggle_canonical(&key);
                        s.save_room(&s.chat_key.clone(), pb::Delta::Upsert(rows), false);
                        cx.notify()
                    }
                    MessageCommand::Delete => {
                        let preview = pb::excerpt(&m.content, 40);
                        s.remove(Edit::Message, &key, &preview, w, cx)
                    }
                }
            }),
        )
    }

    fn message_view(&self, index: usize, narrow: bool, p: Palette, cx: &Context<Self>) -> Div {
        let Some(chat) = self.lib.chat(&self.chat_key) else {
            return div();
        };
        let Some(&i) = self.thread.path.get(index) else {
            let Some(run) = self.room.runs.get(&self.chat_key) else {
                return div();
            };
            if !run.on_branch(&self.thread) {
                return row()
                    .w_full()
                    .px(px(21.))
                    .py(px(15.))
                    .gap(px(9.))
                    .child(glass::ActivityIndicator::new().size(16.))
                    .child(text(
                        self.tr("正在为其他分支生成…", "Generating on a different branch…"),
                        14.,
                        p.muted,
                    ));
            }
            return col()
                .w_full()
                .px(px(21.))
                .py(px(15.))
                .gap(px(10.))
                .child(
                    row()
                        .gap(px(9.))
                        .child(glass::ActivityIndicator::new().size(16.))
                        .child(text(self.tr("正在生成…", "Generating…"), 14., p.blue)),
                )
                .child(
                    text(
                        run.partial.clone(),
                        self.lib.settings.text_size as f32,
                        p.ink,
                    )
                    .line_height(px(26.)),
                );
        };
        let Some(m) = self.thread.messages.get(i) else {
            return div();
        };
        let sender = self.lib.speaker(chat, m);
        let key = m.id.clone();
        // The protocol records every manual turn as a user message. Align
        // scenes by the speaking identity, including /dm and /as turns.
        let mine = m.role == "user"
            && !m
                .sender_id
                .as_deref()
                .is_some_and(|id| id == "dm" || self.lib.character(id).is_some());
        let siblings = self.thread.siblings(m);
        let mut head = row()
            .w_full()
            .gap(px(9.))
            .h(px(32.))
            .flex_shrink_0()
            .child(bold(sender, 15., if mine { p.blue } else { p.ink }).truncate())
            .child(text(
                m.created_at.get(11..16).unwrap_or_default().to_string(),
                12.,
                p.muted,
            ));
        if m.is_canon {
            head = head.child(icon(I::BookmarkCheck, 16., p.amber))
        }
        head = head.child(gap());
        if siblings.len() > 1 {
            let id = key.clone();
            let nth = siblings.iter().position(|&n| n == i).unwrap_or_default() + 1;
            head = head.child(
                ActionButton::new(
                    SharedString::from(format!("choices-{id}")),
                    format!("{nth} / {}", siblings.len()),
                    cx.listener(move |s, _, _, cx| {
                        s.room.compare = id.clone();
                        s.room.panel = None;
                        s.show_panel(Panel::Branches, cx)
                    }),
                )
                .icon(I::GitBranch)
                .small(),
            )
        }
        if let Some(n) = m.tokens_used {
            head = head.child(text(format!("≈ {n}"), 12., p.muted))
        }
        if m.role == "assistant" {
            let id = key.clone();
            head = head.child(
                ActionButton::new(
                    SharedString::from(format!("regen-{key}")),
                    self.tr("生成其他回复", "Regenerate"),
                    cx.listener(move |s, _, _, cx| s.regenerate(&id, cx)),
                )
                .symbol_only(I::RefreshCw)
                .small()
                .style(ButtonStyle::Plain)
                .disabled(self.room.runs.contains_key(&self.chat_key)),
            );
        }
        head = head.child(self.message_menu(m, cx));
        let mut content = col().flex_1().gap(px(6.)).child(head);
        let mut sprite = None;
        if let Some(actor) = &m.sender_id
            && let Some(id) = chat.visual.sprite_asset_ids_by_character_id.get(actor)
            && let Some(im) = self.art.scene_image(&self.lib, id, Some(actor))
        {
            sprite = Some(
                img(im)
                    .size(px(if narrow { 70. } else { 109. }))
                    .rounded(px(14.))
                    .object_fit(ObjectFit::Contain),
            );
        }
        let sz = self.lib.settings.text_size as f32;
        if !m.content.is_empty() {
            // Links are opt-in. Don't issue requests or read arbitrary paths
            // for image references in untrusted imports or generated Markdown.
            let fallback = self.art.logo.clone();
            let view =
                TextView::markdown(SharedString::from(format!("body-{key}")), m.content.clone())
                    .scrollable(false)
                    .selectable(true)
                    .image_source(move |_| fallback.clone().into())
                    .on_link_click(|link, _, _, cx| {
                        if link.starts_with("https://") || link.starts_with("http://") {
                            cx.open_url(link)
                        }
                    });
            content = content.child(
                div()
                    .w_full()
                    .text_size(px(sz))
                    .line_height(px(sz * 1.72))
                    .text_color(rgb(p.ink))
                    .child(view),
            );
        }
        for (j, file) in m.attachments.iter().enumerate() {
            if let Some(source) = self.art.attachment(&format!("message-{key}-{j}"), file) {
                content = content.child(self.picture(
                    source,
                    viewer::Album::Message(key.clone()),
                    j,
                    p,
                    cx,
                ));
            } else {
                content = content.child(text(
                    self.tr("旧版附件不可用", "Legacy attachment unavailable"),
                    13.,
                    p.muted,
                ))
            }
        }
        let fill = if mine {
            rgb(p.sheet).blend(tint(p.blue, if p.dark { 33 } else { 15 }))
        } else {
            rgb(p.sheet)
        };
        let scene = chat.visual.background_asset_id.is_some();
        let portrait = div().pt(px(2.)).flex_shrink_0();
        let portrait = if let Some(sprite) = sprite {
            portrait.child(sprite)
        } else {
            portrait.child(self.avatar(chat, m, p))
        };
        let entry = row()
            .items_start()
            .w_full()
            .rounded(px(18.))
            .gap(px(13.))
            .px(px(17.))
            .py(px(14.))
            .bg(fill)
            .when(scene, |d| {
                d.bg(Rgba { a: 0.92, ..fill })
                    .when(!narrow, |d| d.w(relative(0.78)))
            })
            .when(self.room.highlight.as_deref() == Some(key.as_str()), |d| {
                d.border_2().border_color(rgb(p.blue))
            })
            .child(portrait)
            .child(content);
        col()
            .w_full()
            .px(px(if scene { 15. } else { 9. }))
            .pb(px(12.))
            .when(scene && mine, |d| d.items_end())
            .child(entry)
    }

    fn composer(&self, chat: &Chat, thin: bool, p: Palette, cx: &Context<Self>) -> Div {
        let tr = |zh, en| self.tr(zh, en);
        let prefs = &self.lib.settings;
        let profile = prefs.profile(chat.profile_id.as_deref());
        let active = prefs.persona(chat.persona_id.as_deref());
        let run = self.room.runs.contains_key(&chat.id);
        let sender = &self.thread.draft.sender;
        let mut choices = vec![
            Choice::new(active.name.clone(), sender.is_empty(), String::new()),
            Choice::new(tr("旁白", "Narrator"), sender == "dm", "dm".to_string()),
        ];
        for m in prefs.personas.iter().filter(|p| p.id != active.id) {
            let k = format!("persona:{}", m.id);
            choices.push(Choice::new(m.name.clone(), k == *sender, k))
        }
        for c in &self.lib.characters {
            choices.push(Choice::new(c.name.clone(), c.id == *sender, c.id.clone()))
        }
        let identity = Picker::new(
            "speak",
            tr("以", "As"),
            choices,
            cx.listener(|s, v: &String, _, cx| {
                s.thread.draft.sender = v.clone();
                s.draft_changed(cx)
            }),
        );
        let quick = action_menu(
            "quick",
            tr("快捷", "Quick"),
            prefs
                .quick_replies
                .iter()
                .map(|r| Choice::command(r.title.clone(), r.content.clone()))
                .collect(),
            cx.listener(|s, v: &String, w, cx| {
                if let Some(chat) = s.lib.chat(&s.chat_key) {
                    let val = match s.lib.expand(chat, v) {
                        Ok(val) => val,
                        Err(e) => {
                            s.fail(e, cx);
                            return;
                        }
                    };
                    s.writer.update(cx, |input, cx| input.replace(val, w, cx));
                    w.focus(&s.writer.focus_handle(cx), cx)
                }
            }),
        );
        let mut media = vec![Choice::command(
            tr("从电脑选择", "Choose file"),
            String::new(),
        )];
        for m in prefs.media_assets.iter().filter(|v| v.kind == "gallery") {
            media.push(Choice::command(m.title.clone(), m.id.clone()))
        }
        let attach = action_menu(
            "attach",
            tr("图片", "Image"),
            media,
            cx.listener(|s, key: &String, _, cx| s.attach(key, cx)),
        );
        let value = self.writer.read(cx).value();
        let estimate = pb::Tokenizer::for_profile(profile).estimate(&value);
        let can_send = !value.trim().is_empty() || !self.thread.draft.files.is_empty();
        let mut top = row()
            .gap(px(8.))
            .w_full()
            .child(identity)
            .child(quick)
            .child(attach)
            .child(gap());
        if !thin {
            top = top.child(text(format!("≈ {estimate} tokens"), 12., p.muted))
        }
        let mut composer = col()
            .flex_shrink_0()
            .w_full()
            .p(px(12.))
            .gap(px(9.))
            .rounded(px(20.))
            .bg(rgb(p.sheet))
            .border_1()
            .border_color(rgb(p.border));
        if !self.thread.draft.files.is_empty() {
            let mut files = row().flex_wrap().gap(px(9.));
            for (i, a) in self.thread.draft.files.iter().enumerate() {
                if let Some(im) = self.art.attachment(&format!("draft-{}-{i}", chat.id), a) {
                    files = files.child(
                        hit(
                            format!("unattach-{i}"),
                            tr("移除附件", "Remove attachment"),
                            p,
                        )
                        .gap(px(4.))
                        .child(
                            img(im)
                                .size(px(39.))
                                .rounded(px(8.))
                                .object_fit(ObjectFit::Cover),
                        )
                        .child(icon(I::X, 15., p.muted))
                        .on_click(cx.listener(move |s, _, _, cx| {
                            s.thread.draft.files.remove(i);
                            s.art.invalidate_drafts();
                            s.draft_changed(cx)
                        })),
                    );
                }
            }
            composer = composer.child(files)
        }
        let send = if run {
            target(
                "stop",
                ActionButton::new(
                    "stop",
                    tr("停止", "Stop"),
                    cx.listener(|s, _, _, cx| s.cancel(cx)),
                )
                .icon(I::Square)
                .style(ButtonStyle::Destructive),
            )
        } else {
            let label = if can_send {
                tr("发送", "Send")
            } else {
                tr("续写", "Continue")
            };
            target(
                "send",
                primary(
                    "send",
                    label,
                    if can_send { I::ArrowUp } else { I::Feather },
                    p,
                )
                .on_click(cx.listener(move |s, _, w, cx| {
                    if can_send {
                        s.send(true, w, cx)
                    } else {
                        s.continue_story(cx)
                    }
                })),
            )
        };
        let model = ActionButton::new(
            "model",
            pb::excerpt(&profile.model, if thin { 12 } else { 24 }),
            cx.listener(|s, _, w, cx| {
                s.section = Section::Models;
                s.visit(Page::Settings, w, cx)
            }),
        )
        .small()
        .icon(I::Cpu)
        .style(ButtonStyle::Plain);
        let bottom = row()
            .w_full()
            .gap(px(8.))
            .child(model)
            .child(gap())
            .when(!thin, |d| {
                d.child(text(
                    if prefs.enter_to_send {
                        "Enter"
                    } else {
                        "Ctrl + Enter"
                    },
                    12.,
                    p.muted,
                ))
            })
            .child(target(
                "record",
                ActionButton::new(
                    "record",
                    tr("仅记录", "Add only"),
                    cx.listener(|s, _, w, cx| s.send(false, w, cx)),
                )
                .style(ButtonStyle::Gray)
                .small()
                .disabled(!can_send || run),
            ))
            .child(send);
        composer
            .child(top)
            .child(
                target(
                    "writer",
                    glass::text_view(&self.writer)
                        .aria_label(tr("消息", "Message"))
                        .appearance(false)
                        .w_full()
                        .min_h(px(52.))
                        .text_size(px(15.)),
                )
                .w_full(),
            )
            .child(bottom)
    }

    pub fn conversation(&self, width: f32, p: Palette, cx: &Context<Self>) -> Div {
        let Some(chat) = self.lib.chat(&self.chat_key) else {
            return self.empty(
                self.tr("找不到会话", "No chat"),
                self.tr("请在侧栏选择会话", "Choose a chat in the sidebar"),
                p,
            );
        };
        let mut stack = col().size_full().gap(px(10.)).pr(px(5.));
        let side = self.room.panel;
        let wide = width > 914.;
        stack = stack.child(self.chat_head(chat, width < 762., p, cx));
        let mut content = row()
            .items_stretch()
            .flex_1()
            .w_full()
            .min_h_0()
            .gap(px(14.));
        if wide || side.is_none() {
            let narrow = width - if side.is_some() { 322. } else { 0. } < 735.;
            let mut center = col().flex_1().gap(px(8.)).relative();
            let mut viewport = col()
                .relative()
                .overflow_hidden()
                .flex_1()
                .w_full()
                .pt(px(9.))
                .rounded(px(21.))
                .bg(tint(p.muted, 12));
            if let Some(key) = &chat.visual.background_asset_id
                && let Some(im) = self.art.scene_image(&self.lib, key, None)
            {
                viewport = viewport.child(
                    img(im)
                        .absolute()
                        .inset_0()
                        .size_full()
                        .rounded(px(21.))
                        .object_fit(ObjectFit::Cover)
                        .opacity(0.88),
                )
            }
            let running = self.room.runs.contains_key(&self.chat_key);
            let total = self.thread.path.len() + usize::from(running);
            let list_state = self.room.list.clone();
            if list_state.item_count() != total {
                self.room.reset(total)
            }
            if total == 0 {
                viewport = viewport.child(glass::empty_state(
                    I::Feather,
                    self.tr("从第一句话开始", "Start a conversation"),
                    self.tr(
                        "可直接写下台词，用 /dm 描写场景，或用 /as 角色名 切换发言人。",
                        "Write a line, use /dm for narration or /as to change the speaker.",
                    ),
                    p,
                ));
            } else {
                viewport = viewport
                    .child(
                        list(
                            list_state.clone(),
                            cx.processor(move |s, i: usize, _, cx| {
                                s.message_view(i, narrow, p, cx).into_any_element()
                            }),
                        )
                        .size_full(),
                    )
                    .child(Scrollbar::vertical(&list_state));
            }
            center = center.child(viewport);
            if self.room.highlight.is_some() {
                center = center.child(
                    row()
                        .gap(px(7.))
                        .px(px(10.))
                        .child(icon(I::Search, 15., p.blue))
                        .child(text(
                            self.tr("已定位到历史消息", "Showing search result"),
                            13.,
                            p.blue,
                        ))
                        .child(gap())
                        .child(target(
                            "latest",
                            ActionButton::new(
                                "latest",
                                self.tr("回到最新", "Jump to latest"),
                                cx.listener(|s, _, _, cx| {
                                    s.room.highlight = None;
                                    s.room.list.set_follow_mode(FollowMode::Tail);
                                    s.room.list.scroll_to_end();
                                    cx.notify()
                                }),
                            )
                            .small()
                            .icon(I::ArrowDown),
                        )),
                );
            }
            let profile = self.lib.settings.profile(chat.profile_id.as_deref());
            let needs_key = profile.api_key.trim().is_empty()
                && !profile.local()
                && !self.room.runs.contains_key(&chat.id);
            if !self.room.preflight.is_empty() && !needs_key {
                center = center.child(
                    row()
                        .gap(px(9.))
                        .px(px(10.))
                        .rounded(px(12.))
                        .bg(tint(p.amber, 18))
                        .child(icon(I::CircleAlert, 15., p.amber))
                        .child(
                            text(self.room.preflight.clone(), 13., p.ink)
                                .line_clamp(3)
                                .flex_1(),
                        )
                        .child(
                            ActionButton::new(
                                "dismiss-draft-error",
                                self.tr("关闭", "Dismiss"),
                                cx.listener(|s, _, _, cx| {
                                    s.room.preflight.clear();
                                    cx.notify()
                                }),
                            )
                            .symbol_only(I::X)
                            .style(ButtonStyle::Plain)
                            .small(),
                        ),
                );
            }
            if let Some(err) = self.room.error.get(&chat.id) {
                center = center.child(
                    row()
                        .w_full()
                        .gap(px(8.))
                        .px(px(10.))
                        .py(px(5.))
                        .rounded(px(12.))
                        .bg(tint(p.minus, 17))
                        .child(icon(I::CircleAlert, 16., p.minus))
                        .child(text(err.clone(), 13., p.minus).flex_1().line_clamp(4))
                        .child(
                            ActionButton::new(
                                "retry",
                                self.tr("重试", "Retry"),
                                cx.listener(|s, _, _, cx| s.retry(cx)),
                            )
                            .small(),
                        )
                        .child(
                            ActionButton::new(
                                "dismiss-error",
                                self.tr("关闭", "Dismiss"),
                                cx.listener(|s, _, _, cx| {
                                    s.room.error.remove(&s.chat_key);
                                    cx.notify()
                                }),
                            )
                            .small()
                            .symbol_only(I::X)
                            .style(ButtonStyle::Plain),
                        ),
                );
            }
            if needs_key {
                let warning = !self.room.preflight.is_empty();
                let hint = if warning {
                    self.room.preflight.clone()
                } else {
                    self.tr(
                        "连接模型后可生成回复，也可以直接记录台词。",
                        "Connect a model to generate replies, or add lines locally.",
                    )
                    .to_string()
                };
                center = center.child(
                    row()
                        .w_full()
                        .gap(px(8.))
                        .px(px(9.))
                        .when(warning, |d| d.rounded(px(12.)).bg(tint(p.amber, 18)))
                        .child(icon(
                            I::KeyRound,
                            15.,
                            if warning { p.amber } else { p.muted },
                        ))
                        .child(
                            text(hint, 13., if warning { p.ink } else { p.muted })
                                .flex_1()
                                .line_clamp(2),
                        )
                        .child(target(
                            "connect",
                            ActionButton::new(
                                "connect",
                                self.tr("配置模型", "Connect"),
                                cx.listener(|s, _, w, cx| {
                                    let key = s
                                        .lib
                                        .settings
                                        .profile(
                                            s.lib
                                                .chat(&s.chat_key)
                                                .and_then(|v| v.profile_id.as_deref()),
                                        )
                                        .id
                                        .clone();
                                    s.edit(Edit::Profile, &key, w, cx)
                                }),
                            )
                            .small(),
                        )),
                );
            }
            center = center.child(self.composer(chat, narrow, p, cx));
            content = content.child(center);
        }
        if let Some(page) = side {
            let title = match page {
                Panel::Story => self.tr("故事状态", "Story state"),
                Panel::Stats => self.tr("会话统计", "Statistics"),
                Panel::Preview => self.tr("提示词预览", "Prompt preview"),
                Panel::Branches => self.tr("分支对比", "Compare branches"),
            };
            let mut inspector = paper(p)
                .min_h_0()
                .h_full()
                .p(px(14.))
                .gap(px(10.))
                .when_else(wide, |d| d.w(px(312.)), |d| d.flex_1());
            let mut top = row()
                .w_full()
                .gap(px(6.))
                .child(bold(title, 16., p.ink))
                .child(gap());
            if page == Panel::Story {
                top = top.child(target(
                    "add-state",
                    ActionButton::new(
                        "new-state",
                        self.tr("添加状态", "Add state"),
                        cx.listener(|s, _, w, cx| s.edit(Edit::State, "", w, cx)),
                    )
                    .symbol_only(I::Plus)
                    .small(),
                ))
            }
            if page == Panel::Preview {
                top = top.child(
                    ActionButton::new(
                        "refresh-prompt",
                        self.tr("重新计算", "Refresh"),
                        cx.listener(|s, _, _, cx| s.preview(cx)),
                    )
                    .symbol_only(I::RefreshCw)
                    .small(),
                )
            }
            top = top.child(target(
                "close-panel",
                ActionButton::new(
                    "close-panel",
                    self.tr("关闭", "Close"),
                    cx.listener(|s, _, _, cx| {
                        s.room.panel = None;
                        cx.notify()
                    }),
                )
                .symbol_only(I::X)
                .small()
                .style(ButtonStyle::Plain),
            ));
            inspector = inspector.child(top).child(line(p)).child(
                div()
                    .relative()
                    .flex_1()
                    .min_h_0()
                    .child(
                        col()
                            .id("inspector")
                            .size_full()
                            .pr(px(9.))
                            .gap(px(13.))
                            .overflow_y_scroll()
                            .track_scroll(&self.room.scroll)
                            .child(self.details(page, chat, p, cx)),
                    )
                    .child(Scrollbar::vertical(&self.room.scroll)),
            );
            content = content.child(inspector)
        }
        stack.child(content)
    }

    pub fn show_panel(&mut self, panel: Panel, cx: &mut Context<Self>) {
        self.room.scroll = ScrollHandle::new();
        if self.room.panel == Some(panel) {
            self.room.panel = None
        } else {
            self.room.panel = Some(panel);
            self.room.expanded.clear();
            self.room.preview_limit = 24;
            self.room.turn_limit = 20;
            if panel == Panel::Preview {
                self.preview(cx)
            }
            if panel == Panel::Stats
                && let Some(c) = self.lib.chat(&self.chat_key)
            {
                self.room.stats = Some(self.lib.stats(c, &self.thread))
            }
        }
        self.room.list.remeasure();
        cx.notify();
    }

    fn details(&self, panel: Panel, chat: &Chat, p: Palette, cx: &Context<Self>) -> Div {
        let mut body = col().w_full().flex_shrink_0().gap(px(12.)).pb(px(12.));
        let tr = |zh, en| self.tr(zh, en);
        let metric = |name: String, value: String| {
            row()
                .w_full()
                .gap(px(6.))
                .child(text(name, 13., p.muted).truncate().flex_1())
                .child(bold(value, 13., p.ink))
        };
        match panel {
            Panel::Story => {
                body = body.child(
                    row()
                        .gap(px(10.))
                        .child(bold(tr("会话设定", "Chat settings"), 14., p.ink))
                        .child(gap())
                        .child(self.edit_button(Edit::Chat, &chat.id, cx)),
                );
                let mut cast = row().flex_wrap().gap(px(7.));
                for c in self.lib.cast(chat) {
                    cast = cast.child(tag(c.name.clone(), p.blue))
                }
                for key in self.lib.linked_worlds(chat) {
                    if let Some(world) = self.lib.world(&key) {
                        cast = cast.child(tag(world.name.clone(), p.amber))
                    }
                }
                body = body
                    .child(cast)
                    .child(
                        text(
                            if chat.summary.is_empty() {
                                tr("尚无前情摘要", "No summary").to_string()
                            } else {
                                chat.summary.clone()
                            },
                            13.,
                            p.muted,
                        )
                        .line_height(px(21.)),
                    )
                    .child(
                        ActionButton::new(
                            "summary",
                            tr("生成摘要", "Summarize"),
                            cx.listener(|s, _, _, cx| s.summarize(cx)),
                        )
                        .small()
                        .icon(I::Sparkles),
                    )
                    .child(line(p));
                if self.thread.states.is_empty() {
                    body = body.child(
                        text(
                            tr(
                                "点击右上角的加号，记录地点、伏笔、人物关系或写作约束。",
                                "Use + to track locations, events, relationships and boundaries.",
                            ),
                            14.,
                            p.muted,
                        )
                        .line_height(px(23.)),
                    )
                }
                for st in &self.thread.states {
                    let key = st.id.clone();
                    let title = schemas::CATEGORIES
                        .iter()
                        .find(|v| v.0 == st.category)
                        .map_or("—", |v| tr(v.1, v.2));
                    body = body.child(
                        col()
                            .flex_shrink_0()
                            .p(px(10.))
                            .rounded(px(11.))
                            .gap(px(8.))
                            .bg(rgb(p.soft))
                            .child(
                                row()
                                    .gap(px(3.))
                                    .child(target(
                                        "toggle-state",
                                        glass::Checkbox::new(
                                            SharedString::from(format!("state-{key}")),
                                            title,
                                            st.is_active,
                                            cx.listener(move |s, v: &bool, _, cx| {
                                                if let Some(state) = s
                                                    .thread
                                                    .states
                                                    .iter_mut()
                                                    .find(|st| st.id == key)
                                                {
                                                    state.is_active = *v;
                                                    state.updated_at = pb::now();
                                                    s.current_room(false);
                                                    cx.notify()
                                                }
                                            }),
                                        ),
                                    ))
                                    .child(gap())
                                    .child(self.edit_button(Edit::State, &st.id, cx))
                                    .child(self.delete_button(
                                        Edit::State,
                                        &st.id,
                                        &st.content,
                                        cx,
                                    )),
                            )
                            .child(
                                text(
                                    st.content.clone(),
                                    14.,
                                    if st.is_active { p.ink } else { p.muted },
                                )
                                .line_height(px(21.)),
                            ),
                    );
                }
            }
            Panel::Stats => {
                if let Some(stats) = &self.room.stats {
                    let total = stats.total_tokens.max(1) as f32;
                    let value = |n: usize| format!("{n}   ·   {:.0}%", 100. * n as f32 / total);
                    let amount = col()
                        .flex_shrink_0()
                        .w_full()
                        .p(px(14.))
                        .gap(px(5.))
                        .rounded(px(14.))
                        .bg(tint(p.blue, 21))
                        .child(text(
                            tr("当前分支 · 估算 Tokens", "Active branch · Est. tokens"),
                            12.5,
                            p.muted,
                        ))
                        .child(bold(stats.total_tokens.to_string(), 27., p.blue))
                        .child(text(
                            if self.english() {
                                format!(
                                    "{} messages   ·   {} across branches",
                                    stats.total_messages,
                                    self.thread.messages.len()
                                )
                            } else {
                                format!(
                                    "{} 条消息   ·   含其他分支共 {} 条",
                                    stats.total_messages,
                                    self.thread.messages.len()
                                )
                            },
                            12.5,
                            p.ink,
                        ));
                    body = body.child(amount);
                    for (role, n) in &stats.tokens_by_role {
                        let label = match role.as_str() {
                            "user" => tr("用户输入", "User"),
                            "assistant" => tr("模型回复", "Assistant"),
                            "system" => tr("系统", "System"),
                            _ => role.as_str(),
                        };
                        body = body.child(metric(label.to_owned(), value(*n)))
                    }
                    if !stats.tokens_by_speaker.is_empty() {
                        body = body.child(line(p)).child(bold(
                            tr("发言人占比", "By speaker"),
                            14.,
                            p.ink,
                        ));
                        let mut shares = stats.tokens_by_speaker.iter().collect::<Vec<_>>();
                        shares.sort_by_key(|&(_, n)| std::cmp::Reverse(*n));
                        for (i, (name, n)) in shares.into_iter().enumerate() {
                            let color = [p.blue, p.amber, p.card[3], p.card[1]][i % 4];
                            let bar = div()
                                .w_full()
                                .h(px(5.))
                                .rounded_full()
                                .bg(tint(p.muted, 26))
                                .child(
                                    div()
                                        .h_full()
                                        .w(relative(*n as f32 / total))
                                        .rounded_full()
                                        .bg(rgb(color)),
                                );
                            body = body.child(
                                col()
                                    .flex_shrink_0()
                                    .gap(px(6.))
                                    .child(metric(name.clone(), value(*n)))
                                    .child(bar),
                            );
                        }
                    }
                    let end = stats.turns.len();
                    if end > 0 {
                        let start = end.saturating_sub(24);
                        let recent = &stats.turns[start..];
                        let max = recent.iter().copied().max().unwrap_or(0).max(1) as f32;
                        let mut chart = row()
                            .items_end()
                            .w_full()
                            .h(px(64.))
                            .gap(px(3.))
                            .flex_shrink_0()
                            .px(px(5.));
                        for (i, &n) in recent.iter().enumerate() {
                            chart = chart.child(
                                div()
                                    .flex_1()
                                    .h(px(2. + n as f32 / max * 58.))
                                    .rounded(px(4.))
                                    .bg(if i + 1 == recent.len() {
                                        rgb(p.blue)
                                    } else {
                                        tint(p.blue, 109)
                                    }),
                            );
                        }
                        body = body
                            .child(line(p))
                            .child(
                                row()
                                    .gap(px(6.))
                                    .child(bold(tr("每回合用量", "Tokens per turn"), 14., p.ink))
                                    .child(gap())
                                    .child(text(format!("{} – {end}", start + 1), 12.5, p.muted)),
                            )
                            .child(chart);
                        for (i, n) in stats
                            .turns
                            .iter()
                            .enumerate()
                            .rev()
                            .take(self.room.turn_limit)
                        {
                            body = body.child(metric(
                                format!("{} {}", tr("回合", "Turn"), i + 1),
                                n.to_string(),
                            ))
                        }
                        if self.room.turn_limit < end {
                            body = body.child(
                                ActionButton::new(
                                    "more-turns",
                                    tr("查看更早的回合", "Earlier turns"),
                                    cx.listener(|s, _, _, cx| {
                                        s.room.turn_limit += 50;
                                        cx.notify()
                                    }),
                                )
                                .small(),
                            )
                        }
                    }
                }
            }

            Panel::Branches => {
                if let Some(m) = self.thread.message(&self.room.compare) {
                    for &idx in self.thread.siblings(m) {
                        let item = &self.thread.messages[idx];
                        let key = item.id.clone();
                        let active = self.thread.path.contains(&idx);
                        body = body.child(
                            col()
                                .flex_shrink_0()
                                .gap(px(8.))
                                .p(px(12.))
                                .rounded(px(12.))
                                .bg(rgb(if active { p.selected } else { p.soft }))
                                .child(
                                    row()
                                        .gap(px(8.))
                                        .child(
                                            bold(self.lib.speaker(chat, item), 14., p.ink)
                                                .truncate(),
                                        )
                                        .child(gap())
                                        .when(item.is_canon, |d| {
                                            d.child(icon(I::BookmarkCheck, 17., p.amber))
                                        }),
                                )
                                .child(text(item.content.clone(), 14., p.ink).line_height(px(22.)))
                                .child(
                                    ActionButton::new(
                                        SharedString::from(format!("choose-{key}")),
                                        if active {
                                            tr("当前分支", "Current")
                                        } else {
                                            tr("切到此分支", "Select")
                                        },
                                        cx.listener(move |s, _, _, cx| {
                                            s.thread.select(Some(&key));
                                            s.room.reset(s.thread.path.len());
                                            s.update_preview();
                                            s.current_room(false);
                                            cx.notify();
                                        }),
                                    )
                                    .disabled(active)
                                    .small(),
                                ),
                        );
                    }
                }
            }
            Panel::Preview => {
                if let Some(view) = &self.room.preview {
                    let ratio = view.tokens as f32 / view.budget.max(1) as f32;
                    body = body
                        .child(metric(
                            tr("可用上下文", "Prompt budget").into(),
                            format!("{} / {}", view.tokens, view.budget),
                        ))
                        .child(
                            ProgressView::meter("budget", "Tokens", Some(ratio))
                                .color(if ratio > 0.9 { p.amber } else { p.blue }),
                        )
                        .child(text(
                            tr(
                                "估算值，已预留回复空间。",
                                "Estimates after reserving space for the reply.",
                            ),
                            12.5,
                            p.muted,
                        ))
                        .child(
                            ActionButton::new(
                                "copy-prompt",
                                tr("复制完整提示词", "Copy prompt"),
                                cx.listener(|s, _, _, cx| {
                                    if let Some(preview) = &s.room.preview {
                                        cx.write_to_clipboard(ClipboardItem::new_string(
                                            preview.text(),
                                        ));
                                        s.notice.done(s.tr("已复制", "Copied"));
                                        cx.notify()
                                    }
                                }),
                            )
                            .icon(I::Copy)
                            .small(),
                        );
                    if view.omitted > 0 {
                        body = body.child(text(
                            format!(
                                "{} {}",
                                tr("省略较早的消息", "Earlier messages omitted"),
                                view.omitted
                            ),
                            13.,
                            p.amber,
                        ))
                    }
                    if !view.matches.is_empty() {
                        let mut hits = row().w_full().gap(px(5.)).flex_wrap();
                        for t in &view.matches {
                            hits = hits.child(tag(pb::excerpt(t, 18), p.blue))
                        }
                        body = body
                            .child(bold(tr("命中词条", "Matched entries"), 13., p.ink))
                            .child(hits);
                    }
                    for (profile, n) in &view.comparison {
                        body = body.child(metric(profile.clone(), n.to_string()))
                    }
                    body = body.child(line(p));
                    let skipped = view.history.len().saturating_sub(self.room.preview_limit);
                    let first = view.history.start + skipped;
                    for index in (0..view.history.start).chain(first..view.blocks.len()) {
                        if index == first && skipped > 0 {
                            let label = if self.english() {
                                format!("Show earlier blocks ({skipped})")
                            } else {
                                format!("展开更早的消息（{skipped} 条）")
                            };
                            body = body
                                .child(text(
                                    tr(
                                        "下方收起的消息仍会发送给模型。",
                                        "Collapsed messages are still sent.",
                                    ),
                                    12.5,
                                    p.muted,
                                ))
                                .child(
                                    ActionButton::new(
                                        "more-prompt",
                                        label,
                                        cx.listener(|s, _, _, cx| {
                                            s.room.preview_limit += 32;
                                            cx.notify()
                                        }),
                                    )
                                    .small(),
                                );
                        }
                        let block = &view.blocks[index];
                        let long = block.content.chars().nth(900).is_some();
                        let expanded = self.room.expanded.contains(&index);
                        let preview = if long && !expanded {
                            pb::excerpt(&block.content, 900)
                        } else {
                            block.content.clone()
                        };
                        let mut section = col()
                            .flex_shrink_0()
                            .gap(px(6.))
                            .child(metric(
                                format!("{}  ·  {}", block.name, block.role),
                                block.tokens.to_string(),
                            ))
                            .child(text(preview, 13.5, p.ink).line_height(px(21.)));
                        if long {
                            section = section.child(
                                ActionButton::new(
                                    SharedString::from(format!("expand-{index}")),
                                    if expanded {
                                        tr("收起", "Collapse")
                                    } else {
                                        tr("展开全文", "Read more")
                                    },
                                    cx.listener(move |s, _, _, cx| {
                                        if !s.room.expanded.remove(&index) {
                                            s.room.expanded.insert(index);
                                        }
                                        cx.notify()
                                    }),
                                )
                                .small()
                                .style(ButtonStyle::Plain),
                            )
                        }
                        if !block.attachments.is_empty() {
                            section = section.child(text(
                                format!("{} × {}", tr("图片", "Image"), block.attachments.len()),
                                12.5,
                                p.blue,
                            ));
                        }
                        body = body.child(section.child(line(p)));
                    }
                } else {
                    body = body.child(text(self.room.preview_error.clone(), 13., p.minus))
                }
            }
        }
        body
    }

    pub(super) fn attach(&mut self, key: &str, cx: &mut Context<Self>) {
        if self.thread.draft.files.len() >= 6 {
            self.notice
                .attention(self.tr("每条消息最多 6 张图", "Up to 6 images per message"));
            cx.notify();
            return;
        }
        let chat = self.chat_key.clone();
        let finish = move |s: &mut Self, uri: Arc<str>, cx: &mut Context<Self>| {
            if s.chat_key != chat {
                return;
            }
            if let Some((header, payload)) = uri.split_once(',')
                && let Some(kind) = header
                    .strip_prefix("data:")
                    .and_then(|x| x.strip_suffix(";base64"))
            {
                let file = pb::Attachment {
                    path: payload.into(),
                    mime_type: kind.into(),
                };
                s.art.invalidate_drafts();
                if s.art
                    .attachment(
                        &format!("draft-{chat}-{}", s.thread.draft.files.len()),
                        &file,
                    )
                    .is_none()
                {
                    s.notice.error(s.tr(
                        "图片内容损坏或超出尺寸限制",
                        "Image is invalid or too large",
                    ));
                    cx.notify();
                    return;
                }
                s.thread.draft.files.push(file);
                s.draft_changed(cx)
            }
        };
        if key.is_empty() {
            self.choose_file(|p| files::image_uri(&p).map(Into::into), finish, cx)
        } else if let Some(asset) = self.lib.settings.media(key) {
            let uri = asset.data_uri.clone();
            finish(self, uri, cx)
        }
    }
}
