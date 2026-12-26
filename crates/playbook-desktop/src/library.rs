use super::*;

impl Studio {
    pub fn desk(&self, width: f32, p: Palette, cx: &Context<Self>) -> Div {
        let slim = width < 775.;
        let gap_px = if slim { 16. } else { 24. };
        let (en, zh) = (self.english(), !self.english());
        let first = self.lib.characters.first();
        let demo = self
            .lib
            .character("sample-lin")
            .filter(|_| self.lib.world("sample-harbor").is_some());
        let recent = self.lib.chats.iter().max_by_key(|x| &x.updated_at);
        let story = recent.map(|x| x.label()).unwrap_or_else(|| {
            if demo.is_some() {
                self.tr("雾港旧城", "Fog Harbor")
            } else {
                self.tr("新的故事", "A new story")
            }
        });
        let subtitle = if let Some(c) = recent {
            self.lib
                .previews
                .get(&c.id)
                .map(|(_, m)| pb::excerpt(m, 56))
                .filter(|s| !s.is_empty())
                .unwrap_or_else(|| {
                    self.lib
                        .cast(c)
                        .map(|x| x.name.clone())
                        .collect::<Vec<_>>()
                        .join(" · ")
                })
        } else if demo.is_some() {
            self.tr(
                "档案馆的钟刚敲过十一下。\n林夜把一盏绿色台灯推到你面前。",
                "The clock strikes eleven. Lin Ye slides a green lamp across the desk.",
            )
            .into()
        } else {
            self.tr(
                "选一个角色，或从空白会话开始。",
                "Choose a character or start with a blank page.",
            )
            .into()
        };
        let label = if recent.is_some() {
            self.tr("继续会话", "Continue")
        } else if demo.is_some() {
            self.tr("与林夜对话", "Meet Lin Ye")
        } else {
            self.tr("新建会话", "New chat")
        };
        let dest = recent.map(|v| v.id.clone());
        let cast = demo.map(|v| vec![v.id.clone()]).unwrap_or_default();
        let height = (width * 0.268).clamp(222., 312.);
        let hero = row()
            .relative()
            .w_full()
            .flex_shrink_0()
            .h(px(height))
            .rounded(px(23.))
            .bg(rgb(0x10343f))
            .child(
                img(self.art.harbor.clone())
                    .absolute()
                    .inset_0()
                    .size_full()
                    .rounded(px(23.))
                    .object_fit(ObjectFit::Cover),
            )
            .when(slim, |d| {
                d.child(
                    div()
                        .absolute()
                        .inset_0()
                        .rounded(px(23.))
                        .bg(linear_gradient(
                            90.,
                            linear_color_stop(tint(0x082534, 175), 0.),
                            linear_color_stop(tint(0x082534, 0), 0.8),
                        )),
                )
            })
            .child(
                col()
                    .relative()
                    .pl(px(if slim { 24. } else { 38. }))
                    .w(px((width * 0.46).max(282.)))
                    .gap(px(if slim { 8. } else { 12. }))
                    .items_start()
                    .child(
                        row()
                            .gap(px(7.))
                            .child(icon(I::Feather, 16., 0xffd795))
                            .child(bold(
                                if recent.is_some() {
                                    self.tr("上次写到", "Last opened")
                                } else if demo.is_some() {
                                    self.tr("推荐开局   /   悬疑", "Featured   /   Mystery")
                                } else {
                                    self.tr("开始创作", "Start writing")
                                },
                                13.,
                                0xffdfac,
                            )),
                    )
                    .child(
                        bold(story.to_string(), if slim { 30. } else { 38. }, 0xfffbf1)
                            .font_family(if zh { "SimSun" } else { "Georgia" })
                            .line_height(px(if slim { 38. } else { 46. }))
                            .w_full()
                            .truncate(),
                    )
                    .child(
                        text(subtitle, 14., 0xe3eae5)
                            .line_height(px(23.))
                            .max_w(px(345.))
                            .line_clamp(2),
                    )
                    .child(div().h(px(1.)))
                    .child(target(
                        "hero",
                        glass::components::tap("resume")
                            .aria_label(label)
                            .h(px(38.))
                            .px(px(18.))
                            .gap(px(10.))
                            .rounded_full()
                            .bg(rgb(0xfff8e7))
                            .hover(|d| d.bg(rgb(0xffe9b9)))
                            .active(|d| d.opacity(0.84))
                            .child(bold(label, 14., 0x153938))
                            .child(icon(I::ArrowRight, 16., 0x153938))
                            .on_click(cx.listener(move |s, _, w, cx| {
                                if let Some(k) = dest.clone() {
                                    s.open_chat(k, w, cx)
                                } else {
                                    s.begin(cast.clone(), w, cx)
                                }
                            })),
                    )),
            );
        let group = |page: Page, label: &'static str, count: usize| {
            col().gap(px(11.)).child(
                row()
                    .w_full()
                    .h(px(37.))
                    .gap(px(10.))
                    .child(bold(label, 19., p.ink))
                    .child(text(count.to_string(), 14., p.muted))
                    .child(gap())
                    .child(
                        hit(format!("all-{page:?}"), page.title(en), p)
                            .gap(px(4.))
                            .px(px(9.))
                            .h(px(31.))
                            .child(text(self.tr("查看全部", "View all"), 13., p.blue))
                            .child(icon(I::ChevronRight, 14., p.blue))
                            .on_click(cx.listener(move |s, _, w, cx| s.visit(page, w, cx))),
                    ),
            )
        };
        let mut people = paper(p).p(px(6.));
        for (idx, c) in self.lib.characters.iter().take(4).enumerate() {
            let key = c.id.clone();
            let desc = c
                .tags
                .first()
                .cloned()
                .unwrap_or_else(|| pb::excerpt(&c.description, 25));
            people = people
                .when(idx > 0, |d| {
                    d.child(div().ml(px(83.)).mr(px(16.)).child(line(p)))
                })
                .child(
                    target(
                        format!("desk-{key}"),
                        hit(format!("person-{key}"), c.name.clone(), p)
                            .w_full()
                            .h(px(84.))
                            .gap(px(14.))
                            .px(px(13.))
                            .child(self.art.portrait(c, 54., p))
                            .child(
                                col()
                                    .flex_1()
                                    .gap(px(6.))
                                    .child(bold(c.name.clone(), 16., p.ink).truncate())
                                    .child(text(desc, 13., p.muted).truncate()),
                            )
                            .when(!slim && width >= 913. && c.tags.len() > 1, |d| {
                                d.child(tag(c.tags[1].clone(), p.blue))
                            })
                            .child(icon(I::MessageCircle, 19., p.blue))
                            .on_click(
                                cx.listener(move |s, _, w, cx| s.begin(vec![key.clone()], w, cx)),
                            ),
                    )
                    .w_full(),
                );
        }
        if first.is_none() {
            people = people.child(self.empty_link(Page::Characters, p, cx));
        }
        let mut lore = paper(p).p(px(6.));
        for (idx, b) in self.lib.worlds.iter().take(3).enumerate() {
            let key = b.id.clone();
            let n = self
                .lib
                .entries
                .iter()
                .filter(|v| v.world_book_id == key)
                .count();
            let detail = if en {
                format!("{n} entries")
            } else {
                format!("{n} 个词条")
            };
            lore = lore
                .when(idx > 0, |d| {
                    d.child(div().ml(px(76.)).mr(px(16.)).child(line(p)))
                })
                .child(
                    target(
                        format!("desk-{key}"),
                        hit(format!("book-{key}"), b.name.clone(), p)
                            .w_full()
                            .h(px(84.))
                            .gap(px(16.))
                            .px(px(14.))
                            .child(self.art.cover(b, 55., p))
                            .child(
                                col()
                                    .flex_1()
                                    .gap(px(6.))
                                    .child(bold(b.name.clone(), 15., p.ink).truncate())
                                    .child(text(detail, 13., p.muted)),
                            )
                            .child(icon(I::ChevronRight, 17., p.muted))
                            .on_click(cx.listener(move |s, _, w, cx| {
                                s.world_key = key.clone();
                                s.visit(Page::Worlds, w, cx)
                            })),
                    )
                    .w_full(),
                );
        }
        if self.lib.worlds.is_empty() {
            lore = lore.child(self.empty_link(Page::Worlds, p, cx));
        }
        let chars = group(
            Page::Characters,
            self.tr("与角色对话", "Talk to a character"),
            self.lib.characters.len(),
        )
        .child(people);
        let books = group(Page::Worlds, Page::Worlds.title(en), self.lib.worlds.len()).child(lore);
        let action = hit("extractor", Page::Extract.title(en), p)
            .w_full()
            .p(px(15.))
            .gap(px(12.))
            .rounded(px(17.))
            .bg(tint(p.blue, 18))
            .child(icon(I::WandSparkles, 21., p.blue))
            .child(
                col()
                    .flex_1()
                    .gap(px(3.))
                    .child(bold(self.tr("提取新设定", "Extract lore"), 14., p.blue))
                    .child(
                        text(
                            self.tr(
                                "从文本或会话生成角色与词条",
                                "Turn text or chats into characters and lore",
                            ),
                            12.5,
                            p.muted,
                        )
                        .truncate(),
                    ),
            )
            .child(icon(I::ArrowUpRight, 18., p.blue))
            .on_click(cx.listener(|s, _, w, cx| s.visit(Page::Extract, w, cx)));
        let books = books.child(action);
        let date = chrono::Local::now();
        let day = if en {
            date.format("%b %e, %Y").to_string()
        } else {
            format!(
                "{}  星期{}",
                date.format("%Y 年 %-m 月 %-d 日"),
                ["日", "一", "二", "三", "四", "五", "六"][date
                    .format("%w")
                    .to_string()
                    .parse::<usize>()
                    .unwrap_or_default()]
            )
        };
        col()
            .w_full()
            .flex_shrink_0()
            .max_w(px(1440.))
            .mx_auto()
            .pt(px(6.))
            .pr(px(8.))
            .pb(px(18.))
            .gap(px(gap_px))
            .child(
                row()
                    .gap(px(9.))
                    .child(bold(Page::Desk.title(en), 26., p.ink))
                    .child(gap())
                    .child(icon(I::CalendarDays, 16., p.muted))
                    .child(text(day, 13., p.muted))
                    .child(target(
                        "guide",
                        ActionButton::new(
                            "show-guide",
                            Page::Guide.title(en),
                            cx.listener(|s, _, w, cx| s.toggle_guide(w, cx)),
                        )
                        .icon(I::BookOpen)
                        .small()
                        .style(ButtonStyle::Plain),
                    )),
            )
            .child(hero)
            .child(if slim {
                col().w_full().gap(px(20.)).child(chars).child(books)
            } else {
                row()
                    .items_start()
                    .gap(px(22.))
                    .child(chars.flex_1())
                    .child(books.w(px(width * 0.435)))
            })
    }

    fn empty_link(&self, page: Page, p: Palette, cx: &Context<Self>) -> Stateful<Div> {
        hit(format!("go-{page:?}"), page.title(self.english()), p)
            .gap(px(8.))
            .h(px(60.))
            .justify_center()
            .child(icon(I::Plus, 17., p.blue))
            .child(text(page.title(self.english()), 14., p.blue))
            .on_click(cx.listener(move |s, _, w, cx| s.visit(page, w, cx)))
    }
}

impl Studio {
    pub fn search_library(&mut self) {
        self.matches = pb::find(
            &self.lib,
            |key| self.thread_for(key),
            &self.query,
            self.limit,
        )
    }
    pub fn jump(&mut self, row: &pb::Hit, w: &mut Window, cx: &mut Context<Self>) {
        use pb::Scope;
        match row.kind {
            Scope::Chat => self.open_chat(row.key.clone(), w, cx),
            Scope::Message => {
                let Some(chat) = row.parent.as_ref().filter(|k| self.lib.chat(k).is_some()) else {
                    return;
                };
                self.open_chat(chat.clone(), w, cx);
                if !self.thread.active().any(|m| m.id == row.key) {
                    self.thread.select(Some(&row.key));
                    self.lib
                        .previews
                        .insert(chat.clone(), self.thread.summary_line());
                    self.current_room(false);
                }
                let position = self.thread.active().position(|m| m.id == row.key);
                if let Some(i) = position {
                    self.room.highlight = Some(row.key.clone());
                    self.room.list.reset(
                        self.thread.path.len() + usize::from(self.room.runs.contains_key(chat)),
                    );
                    self.room.list.set_follow_mode(FollowMode::Normal);
                    self.room.list.scroll_to(ListOffset {
                        item_ix: i,
                        offset_in_item: px(0.),
                    });
                }
            }
            Scope::Character => {
                self.visit(Page::Characters, w, cx);
                self.edit(Edit::Character, &row.key, w, cx)
            }
            Scope::Media => {
                self.visit(Page::Media, w, cx);
                self.edit(Edit::Media, &row.key, w, cx)
            }
            Scope::World => {
                self.world_key = row.key.clone();
                self.visit(Page::Worlds, w, cx)
            }
            Scope::Entry => {
                self.world_key = row.parent.clone().unwrap_or_default();
                self.visit(Page::Worlds, w, cx);
                self.edit(Edit::Entry, &row.key, w, cx)
            }
        }
        cx.notify()
    }
    pub fn results(&self, p: Palette, cx: &Context<Self>) -> Div {
        use pb::Scope;
        let mut content = col()
            .w_full()
            .flex_shrink_0()
            .gap(px(14.))
            .pr(px(12.))
            .pt(px(8.))
            .pb(px(15.));
        for kind in [
            Scope::Chat,
            Scope::Character,
            Scope::World,
            Scope::Entry,
            Scope::Media,
            Scope::Message,
        ] {
            let label = match kind {
                Scope::Chat => Page::Chats.title(self.english()),
                Scope::Character => Page::Characters.title(self.english()),
                Scope::World => Page::Worlds.title(self.english()),
                Scope::Entry => self.tr("世界书词条", "Lore entries"),
                Scope::Media => Page::Media.title(self.english()),
                Scope::Message => self.tr("历史消息 · 含其他分支", "Messages across branches"),
            };
            let mut list = paper(p).p(px(7.));
            let mut count = 0;
            for item in self.matches.hits.iter().filter(|v| v.kind == kind) {
                let item = item.clone();
                let avatar = match kind {
                    Scope::Character => self
                        .lib
                        .character(&item.key)
                        .map(|c| self.art.portrait(c, 46., p)),
                    Scope::World | Scope::Entry => self
                        .lib
                        .world(item.parent.as_deref().unwrap_or(&item.key))
                        .map(|b| self.art.cover(b, 46., p)),
                    _ => None,
                }
                .unwrap_or_else(|| badge_for(&item.title, 40., p));
                let button = hit(
                    format!("result-{kind:?}-{}", item.key),
                    item.title.clone(),
                    p,
                )
                .w_full()
                .h(px(74.))
                .gap(px(14.))
                .px(px(12.))
                .child(avatar)
                .child(
                    col()
                        .flex_1()
                        .gap(px(4.))
                        .child(bold(item.title.clone(), 15., p.ink).truncate())
                        .child(text(item.detail.clone(), 13., p.muted).truncate()),
                )
                .child(icon(I::ChevronRight, 16., p.muted))
                .on_click(cx.listener(move |s, _, w, cx| s.jump(&item, w, cx)));
                list = list.child(target(format!("result-{kind:?}-{count}"), button).w_full());
                count += 1;
            }
            if count > 0 {
                content = content
                    .child(
                        row()
                            .gap(px(10.))
                            .child(bold(label, 19., p.ink))
                            .child(text(count.to_string(), 13., p.muted)),
                    )
                    .child(list);
            }
        }
        content
            .when(self.matches.more, |d| {
                d.child(ActionButton::new(
                    "more-results",
                    self.tr("显示更多", "Show more"),
                    cx.listener(|s, _, _, cx| {
                        s.limit += 60;
                        s.search_library();
                        cx.notify()
                    }),
                ))
            })
            .when(self.matches.hits.is_empty(), |d| {
                d.child(glass::empty_state(
                    I::Search,
                    self.tr("没有找到内容", "Nothing found"),
                    self.tr("换一个关键词试试", "Try a different search"),
                    p,
                ))
            })
    }
}
