use super::*;
use files::{Export, Import};
use glass::{Choice, action_menu};

impl Studio {
    pub fn edit_button(&self, kind: Edit, key: &str, cx: &Context<Self>) -> ActionButton {
        let k = key.to_owned();
        ActionButton::new(
            SharedString::from(format!("edit-{kind:?}-{k}")),
            self.tr("编辑", "Edit"),
            cx.listener(move |s, _, w, cx| s.edit(kind, &k, w, cx)),
        )
        .symbol_only(I::Pencil)
        .style(ButtonStyle::Plain)
        .small()
    }
    pub fn delete_button(
        &self,
        kind: Edit,
        key: &str,
        title: &str,
        cx: &Context<Self>,
    ) -> ActionButton {
        let (k, name) = (key.to_owned(), title.to_owned());
        ActionButton::new(
            SharedString::from(format!("delete-{kind:?}-{k}")),
            self.tr("删除", "Delete"),
            cx.listener(move |s, _, w, cx| s.remove(kind, &k, &name, w, cx)),
        )
        .symbol_only(I::Trash)
        .style(ButtonStyle::Plain)
        .small()
    }
    pub fn export_button(&self, kind: Export, key: &str, cx: &Context<Self>) -> ActionButton {
        let k = key.to_owned();
        ActionButton::new(
            SharedString::from(format!("export-{kind:?}-{k}")),
            self.tr("导出", "Export"),
            cx.listener(move |s, _, _, cx| s.export_file(kind, &k, cx)),
        )
        .symbol_only(I::Download)
        .style(ButtonStyle::Plain)
        .small()
    }
    pub fn add_button(
        &self,
        id: &'static str,
        caption: &'static str,
        kind: Edit,
        p: Palette,
        cx: &Context<Self>,
    ) -> Div {
        target(
            id,
            primary(id, caption, I::Plus, p)
                .on_click(cx.listener(move |s, _, w, cx| s.edit(kind, "", w, cx))),
        )
    }
    pub fn import_button(&self, kind: Import, cx: &Context<Self>) -> ActionButton {
        ActionButton::new(
            "import",
            self.tr("导入", "Import"),
            cx.listener(move |s, _, _, cx| s.import_file(kind, cx)),
        )
        .icon(I::FileUp)
        .style(ButtonStyle::Gray)
    }
    pub fn heading(&self, page: Page, total: usize, p: Palette) -> Div {
        row()
            .w_full()
            .h(px(49.))
            .flex_shrink_0()
            .gap(px(12.))
            .child(bold(page.title(self.english()), 25., p.ink).truncate())
            .child(text(total.to_string(), 15., p.muted))
            .child(gap())
    }

    pub fn collection(&self, width: f32, p: Palette, cx: &Context<Self>) -> Div {
        let thin = width < 760.;
        let mut body = col()
            .w_full()
            .flex_shrink_0()
            .gap(px(15.))
            .pr(px(10.))
            .pb(px(22.));
        match self.page {
            Page::Characters => {
                body = body.child(
                    self.heading(Page::Characters, self.lib.characters.len(), p)
                        .child(self.import_button(Import::Character, cx))
                        .child(self.add_button(
                            "add-actor",
                            self.tr("创建角色", "New character"),
                            Edit::Character,
                            p,
                            cx,
                        )),
                );
                if self.lib.characters.is_empty() {
                    body = body.child(self.empty(
                        self.tr("还没有角色", "No characters yet"),
                        self.tr(
                            "创建一张角色卡，或导入 SillyTavern PNG / JSON。",
                            "Create a character or import SillyTavern PNG / JSON.",
                        ),
                        p,
                    ))
                }
                let total = self.lib.characters.len();
                body = body.children(self.page_strip(total, true, thin, cx));
                for chunk in
                    self.lib.characters[self.pager.range(total)].chunks(if thin { 1 } else { 2 })
                {
                    let mut pair = row().w_full().items_stretch().gap(px(16.));
                    for actor in chunk {
                        let key = actor.id.clone();
                        let start = key.clone();
                        let export = key.clone();
                        let menu = action_menu(
                            format!("share-{key}"),
                            self.tr("导出", "Export"),
                            vec![
                                Choice::command("SillyTavern JSON", Export::Character),
                                Choice::command("SillyTavern PNG", Export::Png),
                            ],
                            cx.listener(move |s, kind: &Export, _, cx| {
                                s.export_file(*kind, &export, cx)
                            }),
                        )
                        .track_scroll(&self.scroller);
                        let mut tags = row().w_full().gap(px(6.)).overflow_hidden().h(px(24.));
                        for v in actor.tags.iter().take(4) {
                            tags = tags.child(tag(pb::excerpt(v, 11), p.blue))
                        }
                        let linked = actor
                            .world_book_ids
                            .iter()
                            .filter_map(|v| self.lib.world(v))
                            .map(|v| v.name.clone())
                            .collect::<Vec<_>>()
                            .join(" · ");
                        let hero = row()
                            .gap(px(15.))
                            .w_full()
                            .child(self.art.portrait(actor, 68., p))
                            .child(
                                col()
                                    .flex_1()
                                    .gap(px(7.))
                                    .child(bold(actor.name.clone(), 19., p.ink).truncate())
                                    .child(tags),
                            );
                        let card = paper(p)
                            .p(px(19.))
                            .gap(px(14.))
                            .flex_1()
                            .child(hero)
                            .child(
                                text(actor.description.clone(), 14., p.muted)
                                    .line_height(px(23.))
                                    .line_clamp(3)
                                    .h(px(69.))
                                    .overflow_hidden(),
                            )
                            .child(
                                row()
                                    .gap(px(7.))
                                    .child(icon(I::BookOpen, 15., p.muted))
                                    .child(
                                        text(
                                            if linked.is_empty() {
                                                self.tr("未关联世界书", "No world book").to_string()
                                            } else {
                                                linked
                                            },
                                            12.5,
                                            p.muted,
                                        )
                                        .truncate(),
                                    ),
                            )
                            .child(line(p))
                            .child(
                                row()
                                    .w_full()
                                    .gap(px(6.))
                                    .child(target(
                                        format!("edit-{key}"),
                                        self.edit_button(Edit::Character, &key, cx),
                                    ))
                                    .child(self.delete_button(
                                        Edit::Character,
                                        &key,
                                        &actor.name,
                                        cx,
                                    ))
                                    .child(menu)
                                    .child(gap())
                                    .child(target(
                                        format!("talk-{key}"),
                                        primary(
                                            "talk",
                                            self.tr("对话", "Chat"),
                                            I::MessageCircle,
                                            p,
                                        )
                                        .h(px(34.))
                                        .on_click(
                                            cx.listener(move |s, _, w, cx| {
                                                s.begin(vec![start.clone()], w, cx)
                                            }),
                                        ),
                                    )),
                            );
                        pair = pair.child(
                            div()
                                .id(SharedString::from(format!("actor-{key}")))
                                .min_w_0()
                                .flex_1()
                                .child(card),
                        );
                    }
                    if !thin && chunk.len() == 1 {
                        pair = pair.child(div().flex_1())
                    }
                    body = body.child(pair);
                }
            }
            Page::Chats => {
                body = body.child(
                    self.heading(Page::Chats, self.lib.chats.len(), p)
                        .child(self.import_button(Import::Chat, cx))
                        .child(self.add_button(
                            "add-chat",
                            self.tr("新建会话", "New chat"),
                            Edit::Start,
                            p,
                            cx,
                        )),
                );
                if self.lib.chats.is_empty() {
                    body = body.child(self.empty(
                        self.tr("还没有会话", "No chats yet"),
                        self.tr(
                            "新建空白会话，或从角色库开始对话。",
                            "Start a blank chat or pick someone from Characters.",
                        ),
                        p,
                    ))
                }
                let total = self.lib.chats.len();
                body = body.children(self.page_strip(total, true, thin, cx));
                for chat in &self.lib.chats[self.pager.range(total)] {
                    let key = chat.id.clone();
                    let preview = self.lib.previews.get(&key);
                    let draft = self
                        .thread_for(&key)
                        .map(|t| &t.draft)
                        .filter(|d| !d.is_empty());
                    let snippet = if let Some(d) = draft {
                        let detail = if d.text.is_empty() {
                            self.tr("图片附件", "Image attachment").to_string()
                        } else {
                            pb::excerpt(&d.text, 90)
                        };
                        format!("{} · {detail}", self.tr("草稿", "Draft"))
                    } else {
                        preview.map_or(String::new(), |x| x.1.clone())
                    };
                    let avatar = self
                        .lib
                        .cast(chat)
                        .next()
                        .map(|c| self.art.portrait(c, 53., p))
                        .unwrap_or_else(|| badge_for(chat.label(), 53., p));
                    let when = chat.updated_at.get(..10).unwrap_or_default().to_string();
                    let count = preview.map_or(0, |x| x.0);
                    let info = if self.english() {
                        format!("{count} messages")
                    } else {
                        format!("{count} 条消息")
                    };
                    let label = chat.label().to_string();
                    let link = hit(format!("chat-{key}"), label.clone(), p)
                        .h(px(87.))
                        .flex_1()
                        .px(px(13.))
                        .gap(px(15.))
                        .child(avatar)
                        .child(
                            col()
                                .flex_1()
                                .gap(px(6.))
                                .child(
                                    row()
                                        .gap(px(9.))
                                        .when(chat.pinned, |d| d.child(icon(I::Pin, 14., p.blue)))
                                        .child(bold(label, 16., p.ink).truncate())
                                        .when(chat.character_ids.len() > 1, |d| {
                                            d.child(tag(self.tr("群聊", "Group"), p.blue))
                                        }),
                                )
                                .child(
                                    text(
                                        snippet,
                                        13.5,
                                        if draft.is_some() { p.blue } else { p.muted },
                                    )
                                    .truncate(),
                                ),
                        )
                        .on_click(cx.listener(move |s, _, w, cx| s.open_chat(key.clone(), w, cx)));
                    body = body.child(
                        paper(p).p(px(6.)).child(
                            row()
                                .gap(px(7.))
                                .pr(px(8.))
                                .child(link)
                                .when(!thin, |d| {
                                    d.child(
                                        col()
                                            .items_end()
                                            .mr(px(16.))
                                            .gap(px(6.))
                                            .child(text(when, 12.5, p.muted))
                                            .child(text(info, 12.5, p.muted)),
                                    )
                                })
                                .child(self.edit_button(Edit::Chat, &chat.id, cx))
                                .child(self.export_button(Export::Chat, &chat.id, cx))
                                .child(self.delete_button(Edit::Chat, &chat.id, chat.label(), cx)),
                        ),
                    );
                }
            }
            Page::Worlds => body = body.child(self.worlds(thin, p, cx)),
            Page::Media => {
                body = body.child(
                    self.heading(Page::Media, self.lib.settings.media_assets.len(), p)
                        .child(self.add_button(
                            "add-media",
                            self.tr("添加图片", "Add image"),
                            Edit::Media,
                            p,
                            cx,
                        )),
                );
                if self.lib.settings.media_assets.is_empty() {
                    body = body.child(self.empty(
                        self.tr("为故事添一幅画面", "Give your story a scene"),
                        self.tr(
                            "在这里添加聊天背景、角色立绘或随消息发送的图片。",
                            "Add a background, a character sprite, or a gallery attachment.",
                        ),
                        p,
                    ))
                }
                let n = if thin { 2 } else { 3 };
                let total = self.lib.settings.media_assets.len();
                let range = self.pager.range(total);
                let first = range.start;
                body = body.children(self.page_strip(total, true, thin, cx));
                for (batch, chunk) in self.lib.settings.media_assets[range].chunks(n).enumerate() {
                    let mut cards = row().gap(px(14.)).w_full();
                    for (i, asset) in chunk.iter().enumerate() {
                        let kind = match asset.kind.as_str() {
                            "background" => self.tr("背景", "Background"),
                            "sprite" => self.tr("立绘", "Sprite"),
                            _ => self.tr("图库", "Gallery"),
                        };
                        let img = self.art.load(&asset.id, &asset.data_uri);
                        cards = cards.child(
                            paper(p)
                                .flex_1()
                                .p(px(10.))
                                .gap(px(10.))
                                .child(if let Some(im) = img {
                                    self.picture(
                                        im,
                                        viewer::Album::Media,
                                        first + batch * n + i,
                                        p,
                                        cx,
                                    )
                                } else {
                                    col()
                                        .w_full()
                                        .h(px(170.))
                                        .items_center()
                                        .justify_center()
                                        .bg(rgb(p.soft))
                                        .rounded(px(12.))
                                        .child(text(
                                            self.tr("图片不可用", "Unavailable image"),
                                            13.,
                                            p.muted,
                                        ))
                                })
                                .child(
                                    row()
                                        .gap(px(7.))
                                        .pl(px(4.))
                                        .child(
                                            col()
                                                .flex_1()
                                                .gap(px(4.))
                                                .child(
                                                    bold(asset.title.clone(), 14., p.ink)
                                                        .truncate(),
                                                )
                                                .child(text(kind, 12., p.muted)),
                                        )
                                        .child(self.edit_button(Edit::Media, &asset.id, cx))
                                        .child(self.delete_button(
                                            Edit::Media,
                                            &asset.id,
                                            &asset.title,
                                            cx,
                                        )),
                                ),
                        );
                    }
                    for _ in chunk.len()..n {
                        cards = cards.child(div().flex_1())
                    }
                    body = body.child(cards);
                }
            }
            _ => {}
        }
        let total = match self.page {
            Page::Media => self.lib.settings.media_assets.len(),
            Page::Characters => self.lib.characters.len(),
            Page::Chats => self.lib.chats.len(),
            _ => return body,
        };
        body.children(self.page_strip(total, false, thin, cx))
    }
    pub fn empty(&self, title: &str, desc: &str, p: Palette) -> Div {
        paper(p)
            .p(px(34.))
            .gap(px(12.))
            .items_center()
            .child(icon(self.page.symbol(), 36., p.blue))
            .child(bold(title.to_string(), 19., p.ink))
            .child(text(desc.to_string(), 14., p.muted))
    }
}

impl Studio {
    fn worlds(&self, thin: bool, p: Palette, cx: &Context<Self>) -> Div {
        let mut page = col().gap(px(17.)).w_full().flex_shrink_0().child(
            self.heading(Page::Worlds, self.lib.worlds.len(), p)
                .child(self.import_button(Import::World, cx))
                .child(self.add_button(
                    "new-world",
                    self.tr("新建世界书", "New book"),
                    Edit::World,
                    p,
                    cx,
                )),
        );
        let Some(world) = self
            .lib
            .world(&self.world_key)
            .or_else(|| self.lib.worlds.first())
        else {
            return page.child(self.empty(
                self.tr("建立你的世界", "Build a world"),
                self.tr(
                    "添加世界书后，可以编写人物、物件和地点的触发规则。",
                    "Create a book, then add entries about people, items and places.",
                ),
                p,
            ));
        };
        let select = cx.listener(|s, key: &String, _, cx| {
            s.world_key = key.clone();
            s.pager.reset();
            s.scroller.set_offset(Default::default());
            cx.notify();
        });
        if self.lib.worlds.len() <= 3 && !thin {
            page = page.child(Tabs::labels(
                "worlds",
                p,
                self.lib
                    .worlds
                    .iter()
                    .map(|b| (pb::excerpt(&b.name, 13), world.id == b.id, b.id.clone())),
                false,
                select,
            ));
        } else {
            page = page.child(
                row().child(
                    glass::Picker::new(
                        "worlds",
                        self.tr("选择世界书", "Browse"),
                        self.lib
                            .worlds
                            .iter()
                            .map(|b| Choice::new(b.name.clone(), b.id == world.id, b.id.clone()))
                            .collect(),
                        select,
                    )
                    .track_scroll(&self.scroller),
                ),
            );
        }
        let key = world.id.clone();
        let chat_key = key.clone();
        let head = paper(p).p(px(19.)).gap(px(14.)).child(
            row()
                .gap(px(14.))
                .child(self.art.cover(world, 79., p))
                .child(
                    col()
                        .flex_1()
                        .gap(px(8.))
                        .child(bold(world.name.clone(), 21., p.ink).truncate())
                        .child(
                            text(world.description.clone(), 14., p.muted)
                                .line_height(px(22.))
                                .line_clamp(4),
                        ),
                )
                .child(self.edit_button(Edit::World, &key, cx))
                .child(self.export_button(Export::World, &key, cx))
                .child(self.delete_button(Edit::World, &key, &world.name, cx)),
        );
        let mut entries = self
            .lib
            .entries
            .iter()
            .filter(|e| e.world_book_id == key)
            .collect::<Vec<_>>();
        entries.sort_by_key(|v| std::cmp::Reverse(v.priority));
        page = page.child(head).child(
            row()
                .w_full()
                .gap(px(10.))
                .child(bold(self.tr("词条", "Entries"), 19., p.ink))
                .child(text(entries.len().to_string(), 14., p.muted))
                .child(gap())
                .child(
                    ActionButton::new(
                        "world-chat",
                        self.tr("在此世界对话", "Start in this world"),
                        cx.listener(move |s, _, w, cx| {
                            s.edit(Edit::Start, "", w, cx);
                            s.change("world_book_ids", serde_json::json!([&chat_key]), cx)
                        }),
                    )
                    .icon(I::MessagesSquare)
                    .style(ButtonStyle::Gray),
                )
                .child(self.add_button(
                    "add-entry",
                    self.tr("添加词条", "Add entry"),
                    Edit::Entry,
                    p,
                    cx,
                )),
        );
        if entries.is_empty() {
            page = page.child(self.empty(
                self.tr("尚无词条", "This book is empty"),
                self.tr(
                    "设置关键词，随后在提示词预览中检查匹配结果。",
                    "Set keywords and inspect matches in Prompt preview.",
                ),
                p,
            ))
        }
        let total = entries.len();
        page = page.children(self.page_strip(total, true, thin, cx));
        for &e in &entries[self.pager.range(total)] {
            let k = e.id.clone();
            let enabled = e.enabled;
            let mut row_tags = row().flex_wrap().w_full().gap(px(6.));
            if e.metadata
                .get("constant")
                .and_then(|v| v.as_bool())
                .unwrap_or(false)
            {
                row_tags = row_tags.child(tag(self.tr("常驻", "Always"), p.amber))
            }
            for keyword in e.keywords.iter().take(12) {
                row_tags = row_tags.child(tag(pb::excerpt(keyword, 26), p.blue))
            }
            page = page.child(
                paper(p)
                    .p(px(18.))
                    .gap(px(10.))
                    .child(
                        row()
                            .gap(px(10.))
                            .child(bold(e.name.clone(), 16., p.ink).truncate().flex_1())
                            .when(!thin, |d| {
                                d.child(
                                    text(format!("{} · {}", e.category, e.priority), 13., p.muted)
                                        .truncate(),
                                )
                            })
                            .child(glass::Checkbox::new(
                                SharedString::from(format!("active-{k}")),
                                self.tr("启用", "Active"),
                                enabled,
                                cx.listener(move |s, val: &bool, _, cx| {
                                    if let Some(v) = s.lib.entries.iter_mut().find(|v| v.id == k) {
                                        v.enabled = *val;
                                        v.updated_at = pb::now();
                                        s.save_catalog();
                                        cx.notify()
                                    }
                                }),
                            ))
                            .child(self.edit_button(Edit::Entry, &e.id, cx))
                            .child(self.delete_button(Edit::Entry, &e.id, &e.name, cx)),
                    )
                    .child(
                        text(e.content.clone(), 14.5, p.muted)
                            .line_height(px(24.))
                            .line_clamp(4),
                    )
                    .child(row_tags),
            );
        }
        page.children(self.page_strip(total, false, thin, cx))
    }
}
