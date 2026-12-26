use super::*;

impl Studio {
    pub fn titlebar(&self, width: f32, p: Palette, w: &Window, cx: &Context<Self>) -> AnyElement {
        let lead = row()
            .gap(px(10.))
            .pl(px(20.))
            .child(img(self.art.logo.clone()).size(px(32.)))
            .child(bold("Playbook", 22., p.ink).font_family("Georgia"))
            .when(width >= 940., |d| {
                d.child(div().w(px(6.))).child(target(
                    "collapse",
                    ActionButton::new(
                        "collapse",
                        self.tr("收起或展开侧栏", "Toggle sidebar"),
                        cx.listener(|s, _, _, cx| {
                            s.collapsed = !s.collapsed;
                            cx.notify()
                        }),
                    )
                    .symbol_only(I::PanelLeft)
                    .small()
                    .style(ButtonStyle::Plain),
                ))
            });
        let focused = self.search.focus_handle(cx).is_focused(w);
        let search = surfaces::search_field(p, &self.search)
            .aria_label(self.tr("全局搜索", "Search library"))
            .bg(rgba(0))
            .when(!focused && self.query.is_empty() && width > 950., |q| {
                q.suffix(text("Ctrl K", 12., p.faint))
            })
            .into_any_element();
        let tools = row()
            .gap(px(4.))
            .child(target(
                "theme",
                ActionButton::new(
                    "theme",
                    self.tr("切换深浅模式", "Toggle theme"),
                    cx.listener(|s, _, w, cx| s.theme(w, cx)),
                )
                .symbol_only(if p.dark { I::Sun } else { I::Moon })
                .small()
                .style(ButtonStyle::Plain),
            ))
            .when(width >= 820., |d| {
                d.child(target(
                    "settings",
                    ActionButton::new(
                        "settings",
                        Page::Settings.title(self.english()),
                        cx.listener(|s, _, w, cx| s.visit(Page::Settings, w, cx)),
                    )
                    .symbol_only(I::Settings)
                    .style(ButtonStyle::Plain)
                    .small(),
                ))
            });
        WindowShell::titlebar(
            width,
            w.is_maximized(),
            lead,
            Some((search, focused)),
            tools,
            cx,
        )
        .into_any_element()
    }

    pub fn sidebar(&self, compact: bool, p: Palette, cx: &Context<Self>) -> Div {
        let mut rail = Tabs::new("sections", col().w_full().gap(px(5.))).vertical();
        for (i, page) in NAV.into_iter().enumerate() {
            let selected =
                self.page == page || (self.page == Page::Conversation && page == Page::Chats);
            let label = page.title(self.english());
            rail.item(
                selected,
                WindowShell::entry(
                    ("nav", i),
                    p,
                    page.symbol(),
                    label,
                    selected,
                    if compact { 0. } else { 1. },
                )
                .h(px(39.)),
                cx.listener(move |s, _, w, cx| s.visit(page, w, cx)),
            );
        }
        let add = self.tr("新建会话", "New chat");
        let new = if compact {
            hit("create", add, p)
                .size(px(40.))
                .rounded_full()
                .justify_center()
                .bg(rgb(p.blue))
                .child(icon(I::Plus, 20., on_color(p)))
                .tooltip(move |w, cx| Tooltip::new(add).build(w, cx))
        } else {
            primary("create", add, I::Plus, p)
                .h(px(42.))
                .rounded(px(21.))
                .w_full()
        };
        let mut sidebar = surfaces::sidebar(p)
            .w(px(if compact { 62. } else { 216. }))
            .pt(px(14.))
            .gap(px(16.))
            .child(
                target(
                    "new",
                    new.on_click(cx.listener(|s, _, w, cx| s.edit(Edit::Start, "", w, cx))),
                )
                .w_full(),
            )
            .child(rail);
        if !compact {
            let mut recent = col().flex_1().px(px(3.)).gap(px(7.)).child(line(p)).child(
                row()
                    .h(px(30.))
                    .px(px(8.))
                    .child(text(self.tr("最近会话", "Recent chats"), 12.5, p.muted))
                    .child(gap())
                    .child(icon(I::Clock, 14., p.muted)),
            );
            if self.lib.chats.is_empty() {
                recent = recent.child(
                    text(
                        self.tr("新会话会显示在这里", "Your chats will appear here"),
                        13.,
                        p.muted,
                    )
                    .px(px(8.)),
                )
            } else {
                let mut list = col()
                    .id("sidebar-recent")
                    .min_h_0()
                    .flex_1()
                    .gap(px(3.))
                    .overflow_y_scroll();
                for chat in self.lib.chats.iter().take(18) {
                    let key = chat.id.clone();
                    let active = self.chat_key == chat.id && self.page == Page::Conversation;
                    let avatar = self
                        .lib
                        .cast(chat)
                        .next()
                        .map(|c| self.art.portrait(c, 25., p))
                        .unwrap_or_else(|| badge_for(chat.label(), 25., p));
                    list = list.child(
                        hit(format!("recent-{key}"), chat.label().to_owned(), p)
                            .w_full()
                            .flex_shrink_0()
                            .h(px(39.))
                            .gap(px(9.))
                            .px(px(7.))
                            .when(active, |d| d.bg(rgb(p.selected)))
                            .child(avatar)
                            .child(
                                text(chat.label().to_owned(), 13., p.ink)
                                    .truncate()
                                    .flex_1(),
                            )
                            .when(chat.pinned, |d| d.child(icon(I::Pin, 12., p.blue)))
                            .on_click(
                                cx.listener(move |s, _, w, cx| s.open_chat(key.clone(), w, cx)),
                            ),
                    );
                }
                recent = recent.child(list);
            }
            sidebar = sidebar.child(recent);
        } else {
            sidebar = sidebar.child(gap())
        }
        let persona = self.lib.settings.persona(None);
        sidebar
            .child(line(p))
            .child(target(
                "profile",
                hit("profile", self.tr("身份与设置", "Profile & settings"), p)
                    .w_full()
                    .px(px(if compact { 3. } else { 6. }))
                    .gap(px(10.))
                    .h(px(47.))
                    .child(self.art.persona(persona, 34., p))
                    .when(!compact, |d| {
                        d.child(
                            col()
                                .flex_1()
                                .gap(px(2.))
                                .child(bold(persona.name.clone(), 14., p.ink).truncate())
                                .child(
                                    text(
                                        self.lib.settings.profile(None).model.clone(),
                                        12.,
                                        p.muted,
                                    )
                                    .truncate(),
                                ),
                        )
                        .child(icon(I::SlidersHorizontal, 16., p.muted))
                    })
                    .on_click(cx.listener(|s, _, w, cx| s.visit(Page::Settings, w, cx))),
            ))
            .pb(px(11.))
    }
}

impl Render for Studio {
    fn render(&mut self, w: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let p = palette(cx, &self.lib.settings.accent);
        let width = f32::from(w.viewport_size().width);
        let compact = self.collapsed || width < 940.;
        let tight = width < 940. || f32::from(w.viewport_size().height) < 650.;
        let inset = if tight { 10. } else { 18. };
        let body_w =
            width - if compact { 62. } else { 216. } - inset * 2. - if tight { 14. } else { 26. };
        let bg = if p.dark {
            gradient(0x1b3438, 0x11191f, 118.)
        } else {
            gradient(0xddebe5, 0xfaf9f5, 118.)
        };
        let content = if !self.query.is_empty() {
            self.results(p, cx)
        } else {
            match self.page {
                Page::Desk => self.desk(body_w, p, cx),
                Page::Guide => self.guide(body_w, p, cx),
                Page::Settings => self.settings_page(body_w, p, cx),
                Page::Extract => self.extractor(body_w, p, cx),
                Page::Conversation => self.conversation(body_w, p, cx),
                _ => self.collection(body_w, p, cx),
            }
        };
        let page = if self.page == Page::Conversation && self.query.is_empty() {
            col().flex_1().h_full().child(content)
        } else {
            col()
                .flex_1()
                .h_full()
                .relative()
                .child(
                    col()
                        .id("document")
                        .h_full()
                        .w_full()
                        .track_scroll(&self.scroller)
                        .overflow_y_scroll()
                        .child(content),
                )
                .child(gpui::component::scroll::Scrollbar::vertical(&self.scroller))
        };
        let offline = self.tr(
            "系统当前离线。可继续记录、编辑或使用本机模型。",
            "Offline. Keep writing, editing or using a local model.",
        );
        let warning = self.tr(
            "已写入资料库，自动备份失败。下次回复后重试",
            "Saved locally. Automatic backup failed and will retry after the next reply.",
        );
        let error = self.tr(
            "更改尚未保存，请勿关闭窗口",
            "Unsaved changes. Keep this window open.",
        );
        let banner = |color| {
            row()
                .mx(px(15.))
                .p(px(10.))
                .gap(px(9.))
                .rounded(px(10.))
                .bg(tint(color, 25))
                .child(icon(I::CircleAlert, 17., color))
        };
        let body = row()
            .flex_1()
            .min_h_0()
            .items_stretch()
            .px(px(inset))
            .pt(px(6.))
            .pb(px(inset))
            .gap(px(if tight { 14. } else { 26. }))
            .child(self.sidebar(compact, p, cx))
            .child(page);
        col()
            .id("studio")
            .relative()
            .size_full()
            .track_focus(&self.focus)
            .on_key_down(cx.listener(Self::key))
            .font_family("Microsoft YaHei UI")
            .text_color(rgb(p.ink))
            .bg(bg)
            .child(self.titlebar(width, p, w, cx))
            .when(self.offline, |d| {
                d.child(
                    row()
                        .mx(px(16.))
                        .p(px(8.))
                        .gap(px(8.))
                        .rounded(px(12.))
                        .bg(tint(p.amber, 23))
                        .child(icon(I::WifiOff, 16., p.amber))
                        .child(text(offline, 13., p.ink)),
                )
            })
            .when(
                !self.backup_warning.is_empty() && self.save_error.is_empty(),
                |d| {
                    let dismiss = ActionButton::new(
                        "dismiss-backup",
                        self.tr("知道了", "Dismiss"),
                        cx.listener(|s, _, _, cx| {
                            s.backup_warning.clear();
                            cx.notify()
                        }),
                    )
                    .small();
                    let message = format!("{warning} · {}", self.backup_warning);
                    d.child(
                        banner(p.amber)
                            .child(text(message, 13., p.ink).flex_1())
                            .child(dismiss),
                    )
                },
            )
            .when(!self.save_error.is_empty(), |d| {
                let retry = ActionButton::new(
                    "save-again",
                    self.tr("重试", "Retry"),
                    cx.listener(|s, _, _, cx| s.retry_save(cx)),
                )
                .small();
                let message = format!("{error} · {}", self.save_error);
                d.child(
                    banner(p.minus)
                        .child(text(message, 13., p.minus).flex_1())
                        .child(retry),
                )
            })
            .child(body)
            .child(self.sheet(p, cx))
            .children(self.lightbox(p, cx))
            .children(self.dialog.layer(w, cx, Self::answer))
            .children(
                self.notice
                    .layer(Placement::Bottom, w, cx, |v| &mut v.notice),
            )
    }
}
