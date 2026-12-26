#![cfg_attr(
    all(windows, not(debug_assertions), not(feature = "capture")),
    windows_subsystem = "windows"
)]

mod actions;
mod catalog;
mod chat;
mod design;
mod editor;
mod extract;
mod generation;
mod library;
mod pager;
mod persistence;
mod schemas;
mod settings;
mod shell;
use chat::ChatUi;
use settings::Section;
mod files;
mod guide;
#[cfg(feature = "capture")]
mod replay;
mod viewer;

use actions::Decision;
use editor::{Edit, Editor};

use design::*;
use gpui_liquid_glass::{
    self as glass, ActionButton, ButtonStyle, ControlStyle, Mode, Motion, Notice, Palette,
    Placement, Settings, Surface, Tabs, WindowConfig, WindowShell, appearance,
    components::{bold, col, gap, icon, row, text, tint},
    gpui::{
        self,
        assets::IconName as I,
        component::{
            input::{InputState, TextareaState},
            tooltip::Tooltip,
        },
        prelude::*,
        *,
    },
    surfaces,
};
use playbook_core::{self as pb, Chat, Library, Message, Thread};
use std::{collections::HashMap, sync::Arc};

const WINDOW: WindowConfig = WindowConfig {
    initial_size: (1260., 816.),
    min_size: (670., 520.),
    custom_titlebar: true,
};

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Page {
    Desk,
    Chats,
    Characters,
    Worlds,
    Extract,
    Media,
    Settings,
    Conversation,
    Guide,
}
const NAV: [Page; 6] = [
    Page::Desk,
    Page::Chats,
    Page::Characters,
    Page::Worlds,
    Page::Extract,
    Page::Media,
];

impl Page {
    fn title(self, en: bool) -> &'static str {
        let (zh, us) = match self {
            Self::Desk => ("书桌", "Desk"),
            Self::Guide => ("快速上手", "Getting started"),
            Self::Chats => ("会话", "Chats"),
            Self::Characters => ("角色库", "Characters"),
            Self::Worlds => ("世界书", "World books"),
            Self::Extract => ("设定提取", "Extract lore"),
            Self::Media => ("素材库", "Media"),
            Self::Settings => ("设置", "Settings"),
            Self::Conversation => ("对话", "Story"),
        };
        if en { us } else { zh }
    }
    fn symbol(self) -> I {
        match self {
            Self::Guide => I::BookOpen,
            Self::Desk => I::House,
            Self::Chats | Self::Conversation => I::MessagesSquare,
            Self::Characters => I::Users,
            Self::Worlds => I::BookOpen,
            Self::Extract => I::WandSparkles,
            Self::Media => I::Images,
            Self::Settings => I::Settings,
        }
    }
}

struct Studio {
    lib: Library,
    store: Option<pb::Writer>,
    viewer: Option<viewer::Viewer>,
    save_error: String,
    backup_warning: String,
    page: Page,
    guide_return: Page,
    chat_key: String,
    world_key: String,
    thread: Thread,
    search: Entity<InputState>,
    writer: Entity<TextareaState>,
    query: String,
    matches: pb::Matches,
    limit: usize,
    pager: pager::Pager,
    offline: bool,
    focus: FocusHandle,
    scroller: ScrollHandle,
    collapsed: bool,
    notice: Notice,
    art: Artwork,
    editor: Option<Editor>,
    section: Section,
    pending_profile: Option<String>,
    probe_cancel: Option<pb::Cancel>,
    room: ChatUi,
    home: std::path::PathBuf,
    extract: extract::Extractor,
    dialog: glass::Dialog<Decision>,
    history: HashMap<String, Thread>,
}

impl Studio {
    fn new(lib: Library, w: &mut Window, cx: &mut Context<Self>) -> Self {
        let en = lib.settings.language == "en";
        if !en {
            cx.set_global(glass::components::Labels::chinese())
        }
        sync_accent(&lib.settings.accent, cx);
        let weak = cx.weak_entity();
        w.observe_window_appearance(move |_, cx| {
            let _ = weak.update(cx, |s, cx| sync_accent(&s.lib.settings.accent, cx));
        })
        .detach();
        persistence::observe_network(cx);
        let focus = cx.focus_handle().tab_stop(true);
        w.focus(&focus, cx);
        let search = cx.new(|cx| {
            InputState::new(w, cx).placeholder(if en {
                "Search your library"
            } else {
                "搜索会话、角色和世界书"
            })
        });
        cx.observe(&search, |this, field, cx| {
            let v = field.read(cx).value().trim().to_lowercase();
            if v != this.query {
                this.query = v;
                this.pager.dismiss();
                this.limit = 60;
                this.search_library();
                this.scroller = ScrollHandle::new();
                cx.notify();
            }
        })
        .detach();
        cx.subscribe_in(
            &search,
            w,
            |s, field, ev: &gpui::component::input::InputEvent, w, cx| {
                if matches!(ev, gpui::component::input::InputEvent::PressEnter { .. })
                    && !field.read(cx).is_composing()
                    && let Some(item) = s.matches.hits.first().cloned()
                {
                    s.jump(&item, w, cx)
                }
            },
        )
        .detach();
        let writer = cx.new(|cx| {
            TextareaState::new(w, cx).rows(3).placeholder(if en {
                "Write a message…"
            } else {
                "写下你的行动或对话…"
            })
        });
        writer.update(cx, |s, cx| {
            s.set_submit_on_enter(lib.settings.enter_to_send, cx)
        });
        cx.subscribe_in(
            &writer,
            w,
            |s, editor, ev: &gpui::component::input::InputEvent, w, cx| match ev {
                gpui::component::input::InputEvent::PressEnter { secondary, shift }
                    if !*shift
                        && (*secondary || s.lib.settings.enter_to_send)
                        && !editor.read(cx).is_composing()
                        && s.page == Page::Conversation
                        && s.editor.is_none() =>
                {
                    s.send(true, w, cx)
                }
                gpui::component::input::InputEvent::Change => s.draft_changed(cx),
                _ => {}
            },
        )
        .detach();
        let world_key = lib.worlds.first().map(|v| v.id.clone()).unwrap_or_default();
        Self {
            lib,
            store: None,
            viewer: None,
            save_error: String::new(),
            backup_warning: String::new(),
            page: Page::Desk,
            guide_return: Page::Desk,
            chat_key: String::new(),
            world_key,
            thread: Thread::default(),
            search,
            writer,
            query: String::new(),
            matches: Default::default(),
            limit: 60,
            pager: pager::Pager::new(w, cx),
            offline: false,
            focus,
            scroller: ScrollHandle::new(),
            collapsed: false,
            notice: Notice::default(),
            art: Artwork::new(),
            editor: None,
            dialog: Default::default(),
            history: HashMap::new(),
            room: ChatUi::default(),
            pending_profile: None,
            probe_cancel: None,
            section: Section::default(),
            home: std::path::PathBuf::new(),
            extract: extract::Extractor::new(w, cx),
        }
    }

    fn tr(&self, zh: &'static str, en: &'static str) -> &'static str {
        if self.english() { en } else { zh }
    }
    fn english(&self) -> bool {
        self.lib.settings.language == "en"
    }
    fn visit(&mut self, page: Page, w: &mut Window, cx: &mut Context<Self>) {
        self.page = page;
        self.pager.reset();
        self.scroller = ScrollHandle::new();
        self.notice.clear();
        if !self.search.read(cx).value().is_empty() {
            self.search.update(cx, |s, cx| s.set_value("", w, cx));
            self.query.clear();
            self.matches = Default::default();
        }
        w.focus(&self.focus, cx);
        cx.notify();
    }
    fn open_chat(&mut self, key: String, w: &mut Window, cx: &mut Context<Self>) {
        self.room.highlight = None;
        self.persist_draft();
        if !self.chat_key.is_empty() {
            self.history
                .insert(self.chat_key.clone(), std::mem::take(&mut self.thread));
        }
        self.thread = self.history.remove(&key).unwrap_or_default();
        self.chat_key = key;
        self.room.switch(&self.thread.draft, &self.writer, w, cx);
        self.visit(Page::Conversation, w, cx);
        self.room.reset(self.thread.path.len());
        w.focus(&self.writer.focus_handle(cx), cx);
    }
    fn begin(&mut self, keys: Vec<String>, w: &mut Window, cx: &mut Context<Self>) {
        let stamp = pb::now();
        let mut visual = pb::Visual::default();
        if let [key] = keys.as_slice()
            && key == "sample-lin"
        {
            visual.background_asset_id = Some(HARBOR_SCENE.into());
            visual
                .sprite_asset_ids_by_character_id
                .insert(key.clone(), ACTOR_PORTRAIT.into());
        }
        self.start_chat(
            Chat {
                id: pb::id(),
                character_ids: keys,
                visual,
                created_at: stamp.clone(),
                updated_at: stamp,
                ..Default::default()
            },
            w,
            cx,
        );
    }
    fn start_chat(&mut self, mut chat: Chat, w: &mut Window, cx: &mut Context<Self>) {
        let mut messages = Vec::new();
        for actor in self.lib.cast(&chat).collect::<Vec<_>>() {
            if !actor.greeting.is_empty() {
                let mut m = Message::new(
                    &chat.id,
                    messages.last().map(|v: &Message| v.id.clone()),
                    "assistant",
                    &actor.greeting,
                );
                m.sender_id = Some(actor.id.clone());
                m.speaker = Some(actor.name.clone());
                messages.push(m);
            }
        }
        if chat.title.is_empty() {
            chat.title = self
                .lib
                .cast(&chat)
                .map(|a| a.name.clone())
                .collect::<Vec<_>>()
                .join(" · ");
        }
        self.lib.previews.insert(
            chat.id.clone(),
            (
                messages.len(),
                messages
                    .last()
                    .map_or(String::new(), |m| pb::excerpt(&m.content, 90)),
            ),
        );
        self.history
            .insert(chat.id.clone(), Thread::new(messages, vec![], None));
        self.lib.chats.insert(0, chat.clone());
        self.sort_chats();
        self.open_chat(chat.id, w, cx);
        self.current_room(true);
    }

    fn theme(&mut self, w: &mut Window, cx: &mut Context<Self>) {
        let dark = !Palette::get(cx).dark;
        self.lib.settings.theme_mode = if dark { "dark" } else { "light" }.into();
        self.save_preferences();
        appearance::set_mode(if dark { Mode::Dark } else { Mode::Light }, w, cx);
        sync_accent(&self.lib.settings.accent, cx);
        cx.notify();
    }

    fn key(&mut self, e: &KeyDownEvent, w: &mut Window, cx: &mut Context<Self>) {
        let k = e.keystroke.key.as_str();
        let mods = e.keystroke.modifiers;
        if self.viewer.is_some() {
            match k {
                "escape" => self.close_viewer(w, cx),
                "left" => self.step_viewer(-1, cx),
                "right" => self.step_viewer(1, cx),
                _ => {}
            }
            cx.stop_propagation();
            w.prevent_default();
            return;
        }
        if self.dialog.active() {
            if let Some(yes) = self.dialog.key(e, w, cx) {
                self.answer(yes, w, cx)
            }
            return;
        }
        if self.editor.is_some() {
            if k == "s" && mods.control {
                self.save_editor(w, cx);
                cx.stop_propagation();
                w.prevent_default();
            }
            return;
        }
        if self.page_key(k, w, cx) {
            cx.stop_propagation();
            w.prevent_default();
            return;
        }
        match k {
            "f1" => self.toggle_guide(w, cx),
            "f" | "k" if mods.control => {
                self.pager.dismiss();
                w.focus(&self.search.focus_handle(cx), cx);
                self.search.update(cx, |v, cx| v.select_all(w, cx));
            }
            "n" if mods.control => self.edit(Edit::Start, "", w, cx),
            "b" if mods.control => {
                self.collapsed = !self.collapsed;
                cx.notify()
            }
            "escape" if !self.query.is_empty() || self.search.focus_handle(cx).is_focused(w) => {
                self.visit(self.page, w, cx)
            }
            "escape" if self.page == Page::Guide => self.toggle_guide(w, cx),
            "escape" if self.page == Page::Conversation && self.room.panel.is_some() => {
                self.room.panel = None;
                self.room.list.remeasure();
                cx.notify()
            }
            "escape" if self.page == Page::Conversation => self.visit(Page::Chats, w, cx),
            _ => return,
        }
        cx.stop_propagation();
        w.prevent_default();
    }
}

fn main() {
    persistence::main()
}
