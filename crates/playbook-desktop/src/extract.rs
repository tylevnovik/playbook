use super::*;
use glass::{Choice, Picker};

pub struct Extractor {
    pub input: Entity<TextareaState>,
    pub book: Entity<InputState>,
    pub target: String,
    pub result: Vec<(bool, pb::Finding)>,
    pub result_source: String,
    pub job: Option<pb::Cancel>,
    pub error: String,
}
impl Extractor {
    pub fn new(w: &mut Window, cx: &mut Context<Studio>) -> Self {
        let input = cx.new(|cx| TextareaState::new(w, cx).rows(11));
        cx.subscribe(
            &input,
            |studio, _, event: &gpui::component::input::InputEvent, cx| {
                if matches!(event, gpui::component::input::InputEvent::Change)
                    && !studio.extract.result.is_empty()
                {
                    cx.notify();
                }
            },
        )
        .detach();
        let book = cx.new(|cx| InputState::new(w, cx));
        Self {
            input,
            book,
            target: String::new(),
            result: vec![],
            result_source: String::new(),
            job: None,
            error: String::new(),
        }
    }
}

impl Studio {
    pub fn extract_current(&mut self, w: &mut Window, cx: &mut Context<Self>) {
        self.source_chat(&self.chat_key.clone(), w, cx);
        self.visit(Page::Extract, w, cx)
    }
    fn source_chat(&mut self, key: &str, w: &mut Window, cx: &mut Context<Self>) {
        if self.extract.job.is_some() {
            self.notice.error(self.tr(
                "请先停止正在进行的提取，再切换原文",
                "Stop extracting before changing the source",
            ));
            cx.notify();
            return;
        }
        let Some(c) = self.lib.chat(key) else { return };
        let Some(t) = (if self.chat_key == key {
            Some(&self.thread)
        } else {
            self.history.get(key)
        }) else {
            return;
        };
        let contents = t
            .active()
            .map(|m| format!("[{}] {}", self.lib.speaker(c, m), m.content))
            .collect::<Vec<_>>()
            .join("\n\n");
        self.extract
            .input
            .update(cx, |s, cx| s.set_value(contents, w, cx));
        cx.notify()
    }
    fn include_selected(&mut self, w: &mut Window, cx: &mut Context<Self>) {
        if self.extract.job.is_some() || !self.extract.result.iter().any(|row| row.0) {
            return;
        }
        let title = self.extract.book.read(cx).value().trim().to_string();
        let mut dest = self.extract.target.clone();
        // A linked character needs a real destination even if no entries
        // were checked. A book may have been deleted while reviewing.
        if !dest.is_empty() && self.lib.world(&dest).is_none() {
            self.extract.target.clear();
            self.extract.error = self
                .tr(
                    "世界书已移除，请重新选择",
                    "Book removed. Choose another destination.",
                )
                .into();
            cx.notify();
            return;
        }
        let has_entries = self
            .extract
            .result
            .iter()
            .any(|(on, v)| *on && matches!(v, pb::Finding::Entry(_)));
        if has_entries || !title.is_empty() {
            if dest.is_empty() {
                if title.is_empty() {
                    self.extract.error = self
                        .tr(
                            "请填写新世界书名称，或选择已有世界书",
                            "Name the new world book or choose an existing one",
                        )
                        .into();
                    cx.notify();
                    return;
                }
                dest = pb::id();
                self.lib.worlds.insert(
                    0,
                    pb::World {
                        id: dest.clone(),
                        name: title,
                        created_at: pb::now(),
                        updated_at: pb::now(),
                        ..Default::default()
                    },
                );
            }
            self.world_key = dest.clone();
        }
        let mut count = 0;
        self.extract.result.retain_mut(|(on, item)| {
            if !*on {
                return true;
            }
            match item {
                pb::Finding::Character(c) => {
                    if !dest.is_empty() {
                        c.world_book_ids = vec![dest.clone()]
                    }
                    self.lib.characters.insert(0, c.clone());
                }
                pb::Finding::Entry(e) => {
                    e.world_book_id = dest.clone();
                    self.lib.entries.insert(0, e.clone())
                }
            }
            count += 1;
            false
        });
        if self.extract.result.is_empty() {
            self.extract.result_source.clear();
        }
        self.extract.target = dest;
        self.save_catalog();
        self.extract.error.clear();
        self.extract.book.update(cx, |v, cx| v.set_value("", w, cx));
        self.notice
            .done(format!("{} {count}", self.tr("已导入", "Imported")));
        cx.notify()
    }

    pub fn extractor(&self, width: f32, p: Palette, cx: &Context<Self>) -> Div {
        let tr = |zh, en| self.tr(zh, en);
        let thin = width < 808.;
        let run = self.extract.job.is_some();
        let profile = self.lib.settings.profile(None);
        let source = row()
            .gap(px(7.))
            .child(bold(tr("原文", "Source"), 17., p.ink))
            .child(gap())
            .when(!run && !self.lib.chats.is_empty(), |r| {
                let rows = self
                    .lib
                    .chats
                    .iter()
                    .map(|c| Choice::command(c.label().to_string(), c.id.clone()))
                    .collect();
                r.child(
                    glass::action_menu(
                        "from-chat",
                        tr("从会话填入", "Use chat"),
                        rows,
                        cx.listener(|s, key: &String, w, cx| s.source_chat(key, w, cx)),
                    )
                    .track_scroll(&self.scroller),
                )
            });
        let explanation = tr(
            "粘贴背景故事或选择会话。点击提取后，原文会发送到当前模型。",
            "Paste a story or choose a chat. Extract sends this text to the selected model.",
        );
        let mut controls = row()
            .gap(px(8.))
            .child(icon(I::Cpu, 16., p.muted))
            .child(text(profile.name.clone(), 13., p.muted).truncate())
            .child(gap());
        if run {
            controls = controls
                .child(glass::ActivityIndicator::new())
                .child(ActionButton::new(
                    "stop-extract",
                    tr("停止", "Stop"),
                    cx.listener(|s, _, _, cx| {
                        if let Some(job) = s.extract.job.take() {
                            job.cancel()
                        }
                        cx.notify()
                    }),
                ));
        } else if profile.api_key.trim().is_empty() && !profile.local() {
            controls = controls.child(target(
                "extract-model",
                ActionButton::new(
                    "configure-extract",
                    tr("配置模型", "Set up model"),
                    cx.listener(|s, _, w, cx| {
                        s.section = Section::Models;
                        s.visit(Page::Settings, w, cx)
                    }),
                )
                .icon(I::Settings),
            ));
        } else {
            let button = primary(
                "start-extract",
                tr("提取设定", "Extract"),
                I::WandSparkles,
                p,
            )
            .on_click(cx.listener(|s, _, _, cx| s.start_extraction(cx)));
            controls = controls.child(target("extract", button));
        }
        let mut input = paper(p)
            .p(px(19.))
            .gap(px(14.))
            .child(source)
            .child(text(explanation, 13.5, p.muted).line_height(px(21.)))
            .child(
                glass::text_view(&self.extract.input)
                    .aria_label(tr("待分析原文", "Source text"))
                    .w_full()
                    .disabled(run),
            )
            .child(controls);
        if !self.extract.error.is_empty() {
            input = input.child(glass::field_message(p, self.extract.error.clone(), true))
        }
        let mut review =
            paper(p)
                .p(px(19.))
                .gap(px(14.))
                .child(bold(tr("确认导入", "Review"), 17., p.ink));
        if self.extract.result.is_empty() {
            review = review.child(
                col()
                    .items_center()
                    .gap(px(15.))
                    .p(px(27.))
                    .child(icon(I::BookOpen, 38., p.blue))
                    .child(bold(
                        tr("角色卡与世界书词条", "Characters and lore"),
                        16.,
                        p.ink,
                    ))
                    .child(
                        text(
                            tr(
                                "结果会先显示在这里。勾选要保留的内容，再导入资料库。",
                                "Review each suggestion here before saving to your library.",
                            ),
                            13.5,
                            p.muted,
                        )
                        .line_height(px(22.)),
                    ),
            );
        } else {
            if self.extract.input.read(cx).value().as_ref() != self.extract.result_source.as_str() {
                let warning = tr(
                    "原文已修改。下方仍是上次的提取结果，重新提取可更新。",
                    "Source changed. These are the previous results. Extract again to refresh.",
                );
                review = review.child(text(warning, 13.5, p.amber).line_height(px(21.)));
            }
            let mut choices = vec![Choice::new(
                tr("新建世界书", "New world book"),
                self.extract.target.is_empty(),
                String::new(),
            )];
            for book in &self.lib.worlds {
                choices.push(Choice::new(
                    book.name.clone(),
                    book.id == self.extract.target,
                    book.id.clone(),
                ))
            }
            review = review.child(
                Picker::new(
                    "destination",
                    tr("导入到", "Save in"),
                    choices,
                    cx.listener(|s, key: &String, _, cx| {
                        s.extract.target = key.clone();
                        cx.notify()
                    }),
                )
                .track_scroll(&self.scroller),
            );
            if self.extract.target.is_empty() {
                review = review
                    .child(text(tr("新世界书名称", "New book title"), 13.5, p.muted))
                    .child(
                        glass::text_field(&self.extract.book, false)
                            .aria_label(tr("世界书名称", "Book name")),
                    )
            }
            for (i, (on, item)) in self.extract.result.iter().enumerate() {
                let (label, desc, category) = match item {
                    pb::Finding::Character(v) => (&v.name, &v.description, tr("角色", "Character")),
                    pb::Finding::Entry(v) => (&v.name, &v.content, tr("词条", "Entry")),
                };
                review = review
                    .child(line(p))
                    .child(
                        row()
                            .gap(px(8.))
                            .child(glass::Checkbox::new(
                                ("finding", i),
                                pb::excerpt(label, 15),
                                *on,
                                cx.listener(move |s, v: &bool, _, cx| {
                                    if let Some(item) = s.extract.result.get_mut(i) {
                                        item.0 = *v;
                                        cx.notify()
                                    }
                                }),
                            ))
                            .child(gap())
                            .child(tag(category, p.blue)),
                    )
                    .child(text(desc.clone(), 13.5, p.muted).line_height(px(21.)));
            }
            review = review.child(target(
                "import-selected",
                ActionButton::new(
                    "store-results",
                    tr("导入选中项", "Import selected"),
                    cx.listener(|s, _, w, cx| s.include_selected(w, cx)),
                )
                .icon(I::Check)
                .style(ButtonStyle::Filled)
                .disabled(run || !self.extract.result.iter().any(|v| v.0)),
            ));
        }
        col()
            .flex_shrink_0()
            .w_full()
            .gap(px(20.))
            .pr(px(12.))
            .pt(px(6.))
            .pb(px(18.))
            .child(bold(Page::Extract.title(self.english()), 25., p.ink))
            .child(if thin {
                col().gap(px(16.)).child(input).child(review)
            } else {
                row()
                    .items_start()
                    .gap(px(17.))
                    .w_full()
                    .child(input.flex_1())
                    .child(review.flex_1())
            })
    }
}
