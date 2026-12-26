use super::*;
use files::{Export, Import};
use glass::{Choice, Picker, Question, Switch};

#[derive(Clone, Copy, Default, Debug, PartialEq, Eq)]
pub enum Section {
    #[default]
    Models,
    Personas,
    Presets,
    Samplers,
    Quick,
    Rules,
    Appearance,
    Data,
}

const SECTIONS: [(Section, I, &str, &str); 8] = [
    (Section::Models, I::Cpu, "模型服务", "Models"),
    (Section::Personas, I::UserRound, "玩家身份", "Identities"),
    (Section::Presets, I::ScrollText, "提示词预设", "Prompts"),
    (
        Section::Samplers,
        I::SlidersHorizontal,
        "采样预设",
        "Sampling",
    ),
    (Section::Quick, I::Zap, "快捷回复", "Quick replies"),
    (Section::Rules, I::Replace, "文本替换", "Rules"),
    (Section::Appearance, I::Palette, "外观与输入", "Appearance"),
    (Section::Data, I::Database, "数据管理", "Data"),
];

impl Studio {
    pub fn settings_page(&self, width: f32, p: Palette, cx: &Context<Self>) -> Div {
        let tr = |zh, en| self.tr(zh, en);
        let thin = width < 790.;
        let mut tabs = row().flex_wrap().w_full().gap(px(6.));
        for (page, ic, zh, en) in SECTIONS {
            let active = self.section == page;
            let name = tr(zh, en);
            tabs = tabs.child(target(
                format!("settings-{page:?}"),
                hit(format!("section-{page:?}"), name, p)
                    .h(px(34.))
                    .gap(px(7.))
                    .px(px(12.))
                    .rounded_full()
                    .when(active, |d| d.bg(rgb(p.blue)))
                    .child(icon(ic, 16., if active { on_color(p) } else { p.muted }))
                    .child(text(name, 13.5, if active { on_color(p) } else { p.ink }))
                    .on_click(cx.listener(move |s, _, _, cx| {
                        s.section = page;
                        s.scroller.set_offset(Default::default());
                        cx.notify();
                    })),
            ));
        }
        let prefs = &self.lib.settings;
        let mut body = col()
            .gap(px(15.))
            .flex_shrink_0()
            .w_full()
            .pr(px(12.))
            .pb(px(24.))
            .pt(px(7.))
            .child(bold(Page::Settings.title(self.english()), 25., p.ink))
            .child(tabs)
            .child(line(p));
        let subtitle = |title: &'static str, desc: &'static str| {
            col()
                .flex_1()
                .gap(px(4.))
                .child(bold(title, 18., p.ink))
                .child(text(desc, 13., p.muted))
        };
        let tools = |kind: Edit, key: &str, name: &str, removable: bool| {
            let k = key.to_string();
            row()
                .flex_shrink_0()
                .gap(px(4.))
                .child(target(format!("pref-{k}"), self.edit_button(kind, key, cx)))
                .child(
                    ActionButton::new(
                        SharedString::from(format!("copy-{k}")),
                        tr("复制为新项", "Duplicate"),
                        cx.listener(move |s, _, w, cx| {
                            s.edit(kind, &k, w, cx);
                            if let Some(e) = &mut s.editor {
                                e.duplicate(w, cx)
                            }
                        }),
                    )
                    .symbol_only(I::Copy)
                    .style(ButtonStyle::Plain)
                    .small(),
                )
                .when(removable, |d| {
                    d.child(self.delete_button(kind, key, name, cx))
                })
        };
        let select = |kind: Edit, key: &str, chosen: bool| {
            let k = key.to_string();
            let title = if chosen {
                tr("默认", "Default")
            } else {
                tr("设为默认", "Set default")
            };
            ActionButton::new(
                SharedString::from(format!("set-{key}")),
                title,
                cx.listener(move |s, _, _, cx| {
                    let prefs = &mut s.lib.settings;
                    match kind {
                        Edit::Profile => prefs.default_provider_profile_id = k.clone(),
                        Edit::Persona => prefs.default_persona_id = k.clone(),
                        Edit::Preset => prefs.default_prompt_preset_id = k.clone(),
                        _ => return,
                    }
                    s.save_preferences();
                    s.notice.done(s.tr("已更改默认值", "Default updated"));
                    cx.notify()
                }),
            )
            .icon(if chosen { I::Check } else { I::Circle })
            .disabled(chosen)
            .small()
            .style(if chosen {
                ButtonStyle::Tinted
            } else {
                ButtonStyle::Gray
            })
        };
        match self.section {
            Section::Models => {
                body=body.child(row().gap(px(12.)).child(subtitle(tr("模型服务","Model profiles"),tr("编辑配置填写密钥，再测试连接。会话可单独指定模型。","Edit a profile and test the connection. Chats can override the default.")))
                    .child(self.add_button("new-profile",tr("添加服务","Add profile"),Edit::Profile,p,cx)));
                for item in &prefs.provider_profiles {
                    let active = item.id == prefs.default_provider_profile_id;
                    let key = item.id.clone();
                    let mut card = paper(p)
                        .gap(px(11.))
                        .p(px(17.))
                        .when(active, |d| d.border_color(tint(p.blue, 140)));
                    let key_state = if item.api_key.is_empty() {
                        tr("未填密钥", "No key")
                    } else {
                        tr("密钥已保存", "Key saved")
                    };
                    let short = col()
                        .flex_1()
                        .gap(px(5.))
                        .child(bold(item.name.clone(), 16., p.ink).truncate())
                        .child(text(item.model.clone(), 13.5, p.muted).truncate());
                    card = card.child(
                        row()
                            .w_full()
                            .gap(px(10.))
                            .child(badge_for(&item.name, 42., p))
                            .child(short)
                            .when(!thin, |d| {
                                d.child(tag(
                                    key_state,
                                    if item.api_key.is_empty() {
                                        p.muted
                                    } else {
                                        p.blue
                                    },
                                ))
                            })
                            .child(select(Edit::Profile, &key, active))
                            .child(tools(Edit::Profile, &key, &item.name, !item.is_built_in)),
                    );
                    let test_id = key.clone();
                    let refresh_id = key.clone();
                    let busy = self.pending_profile.as_deref() == Some(&key);
                    card = card.child(
                        row()
                            .gap(px(10.))
                            .child(
                                text(item.base_url.clone(), 12.5, p.muted)
                                    .truncate()
                                    .flex_1(),
                            )
                            .when(busy, |d| {
                                d.child(
                                    ActionButton::new(
                                        "abort-test",
                                        tr("取消请求", "Cancel request"),
                                        cx.listener(|s, _, _, cx| s.cancel_probe(cx)),
                                    )
                                    .symbol_only(I::X)
                                    .small(),
                                )
                            })
                            .child(
                                ActionButton::new(
                                    SharedString::from(format!("check-{key}")),
                                    tr("测试连接", "Test"),
                                    cx.listener(move |s, _, _, cx| s.probe(&test_id, false, cx)),
                                )
                                .icon(I::Activity)
                                .small()
                                .busy(busy)
                                .disabled(self.pending_profile.is_some()),
                            )
                            .child(
                                ActionButton::new(
                                    SharedString::from(format!("fetch-{key}")),
                                    tr("获取模型", "Models"),
                                    cx.listener(move |s, _, _, cx| s.probe(&refresh_id, true, cx)),
                                )
                                .icon(I::RefreshCw)
                                .small()
                                .disabled(self.pending_profile.is_some()),
                            ),
                    );
                    if let Some(catalog) = prefs.model_catalog_snapshots.iter().find(|v| {
                        v.provider_profile_id == item.id
                            && v.base_url == item.base_url
                            && v.provider_type == item.provider_type
                    }) && !catalog.entries.is_empty()
                    {
                        let choices = catalog
                            .entries
                            .iter()
                            .map(|m| Choice::new(m.id.clone(), m.id == item.model, m.clone()))
                            .collect();
                        let mut value = String::new();
                        if let Some(m) = catalog.entries.iter().find(|m| m.id == item.model) {
                            if let Some(n) = m.context_window {
                                value.push_str(&format!("{n} tokens"))
                            }
                            if let (Some(a), Some(b)) =
                                (m.prompt_price_per_million, m.completion_price_per_million)
                            {
                                value.push_str(&format!("  ·  ${a:.2} / ${b:.2}  ·  1M tokens"))
                            }
                        }
                        card = card.child(line(p)).child(
                            row()
                                .gap(px(12.))
                                .child(
                                    Picker::new(
                                        format!("models-{key}"),
                                        tr("已缓存", "Cached"),
                                        choices,
                                        cx.listener(move |s, m: &pb::Model, _, cx| {
                                            if let Some(p) = s
                                                .lib
                                                .settings
                                                .provider_profiles
                                                .iter_mut()
                                                .find(|p| p.id == key)
                                            {
                                                p.model = m.id.clone();
                                                if let Some(n) = m.context_window.filter(|v| *v > 1)
                                                {
                                                    p.context_window = n;
                                                    p.max_tokens = p.max_tokens.min(n - 1)
                                                }
                                                s.save_preferences();
                                                cx.notify();
                                            }
                                        }),
                                    )
                                    .track_scroll(&self.scroller),
                                )
                                .child(text(value, 12., p.muted).truncate()),
                        );
                    }
                    body = body.child(card);
                }
            }
            Section::Personas => {
                body = body.child(
                    row()
                        .gap(px(12.))
                        .child(subtitle(
                            tr("玩家身份", "Identities"),
                            tr(
                                "切换你在故事中的名字、头像和背景。",
                                "Choose who you are in the story.",
                            ),
                        ))
                        .child(self.add_button(
                            "new-persona",
                            tr("创建身份", "New identity"),
                            Edit::Persona,
                            p,
                            cx,
                        )),
                );
                for v in &prefs.personas {
                    body = body.child(
                        paper(p).p(px(18.)).child(
                            row()
                                .gap(px(12.))
                                .child(self.art.persona(v, 48., p))
                                .child(
                                    col()
                                        .flex_1()
                                        .gap(px(5.))
                                        .child(bold(v.name.clone(), 16., p.ink).truncate())
                                        .child(
                                            text(v.description.clone(), 13., p.muted).line_clamp(3),
                                        ),
                                )
                                .child(select(
                                    Edit::Persona,
                                    &v.id,
                                    prefs.default_persona_id == v.id,
                                ))
                                .child(tools(Edit::Persona, &v.id, &v.name, !v.is_built_in)),
                        ),
                    );
                }
            }
            Section::Presets => {
                body = body.child(
                    row()
                        .gap(px(12.))
                        .child(subtitle(
                            tr("提示词预设", "Prompt presets"),
                            tr(
                                "定义上下文顺序、发言格式和宏变量。",
                                "Set the system, turn format and macros.",
                            ),
                        ))
                        .child(self.import_button(Import::Preset, cx))
                        .child(self.add_button(
                            "new-preset",
                            tr("新建预设", "New preset"),
                            Edit::Preset,
                            p,
                            cx,
                        )),
                );
                for v in &prefs.prompt_presets {
                    body = body.child(
                        paper(p).p(px(18.)).child(
                            row()
                                .gap(px(9.))
                                .child(
                                    col()
                                        .flex_1()
                                        .gap(px(5.))
                                        .child(bold(v.name.clone(), 16., p.ink).truncate())
                                        .child(
                                            text(v.description.clone(), 13., p.muted).line_clamp(2),
                                        ),
                                )
                                .child(select(
                                    Edit::Preset,
                                    &v.id,
                                    prefs.default_prompt_preset_id == v.id,
                                ))
                                .child(self.export_button(Export::Preset, &v.id, cx))
                                .child(tools(Edit::Preset, &v.id, &v.name, !v.is_built_in)),
                        ),
                    );
                }
            }

            Section::Samplers => {
                let active = prefs.profile(None);
                body = body.child(
                    row()
                        .gap(px(13.))
                        .child(
                            col()
                                .flex_1()
                                .gap(px(5.))
                                .child(bold(tr("采样参数", "Sampling parameters"), 18., p.ink))
                                .child(text(
                                    format!(
                                        "{} · {}",
                                        tr("应用到默认服务", "Apply to default"),
                                        active.name
                                    ),
                                    13.,
                                    p.muted,
                                )),
                        )
                        .child(self.add_button(
                            "new-sampler",
                            tr("另存当前参数", "Save current"),
                            Edit::Sampler,
                            p,
                            cx,
                        )),
                );
                for v in &prefs.sampler_presets {
                    let k = v.id.clone();
                    let params = &v.params;
                    let val = |n: Option<f64>| n.map_or("—".to_string(), |val| val.to_string());
                    let details = format!(
                        "T {}    Top P {}    Top K {}",
                        val(params.temperature),
                        val(params.top_p),
                        params.top_k.map_or("—".to_string(), |n| n.to_string())
                    );
                    body = body.child(
                        paper(p).p(px(17.)).child(
                            row()
                                .gap(px(10.))
                                .child(
                                    col()
                                        .flex_1()
                                        .gap(px(6.))
                                        .child(bold(v.name.clone(), 16., p.ink).truncate())
                                        .child(text(details, 13., p.muted).truncate()),
                                )
                                .child(
                                    ActionButton::new(
                                        SharedString::from(format!("apply-{k}")),
                                        tr("应用", "Apply"),
                                        cx.listener(move |s, _, _, cx| {
                                            let prefs = &mut s.lib.settings;
                                            if let Some(sample) =
                                                prefs.sampler_presets.iter().find(|v| v.id == k)
                                                && let Some(p) =
                                                    prefs.provider_profiles.iter_mut().find(|v| {
                                                        v.id == prefs.default_provider_profile_id
                                                    })
                                            {
                                                p.params = sample.params.clone()
                                            }
                                            s.save_preferences();
                                            s.notice.done(s.tr(
                                                "已应用到默认服务",
                                                "Applied to default profile",
                                            ));
                                            cx.notify()
                                        }),
                                    )
                                    .icon(I::Check)
                                    .small(),
                                )
                                .child(tools(Edit::Sampler, &v.id, &v.name, !v.is_built_in)),
                        ),
                    );
                }
            }
            Section::Quick => {
                body = body.child(
                    row()
                        .gap(px(12.))
                        .child(subtitle(
                            tr("快捷回复", "Quick replies"),
                            tr(
                                "从输入区选择短语，自动填入当前角色和日期。",
                                "Insert dynamic text from the composer.",
                            ),
                        ))
                        .child(self.add_button(
                            "add-reply",
                            tr("新增回复", "New reply"),
                            Edit::Quick,
                            p,
                            cx,
                        )),
                );
                for v in &prefs.quick_replies {
                    body = body.child(
                        paper(p).p(px(17.)).child(
                            row()
                                .gap(px(10.))
                                .child(
                                    col()
                                        .flex_1()
                                        .gap(px(6.))
                                        .child(bold(v.title.clone(), 16., p.ink).truncate())
                                        .child(text(v.content.clone(), 14., p.muted).line_clamp(4)),
                                )
                                .child(tools(Edit::Quick, &v.id, &v.title, true)),
                        ),
                    );
                }
            }
            Section::Rules => {
                body = body.child(
                    row()
                        .gap(px(12.))
                        .child(subtitle(
                            tr("文本替换", "Text replacement"),
                            tr(
                                "只处理发往模型的历史，保留会话原文。",
                                "Rules affect outgoing history only.",
                            ),
                        ))
                        .child(self.add_button(
                            "new-rule",
                            tr("新增规则", "New rule"),
                            Edit::Rule,
                            p,
                            cx,
                        )),
                );
                for v in &prefs.text_replacement_rules {
                    let key = v.id.clone();
                    body = body.child(
                        paper(p).p(px(17.)).child(
                            row()
                                .gap(px(10.))
                                .child(
                                    col()
                                        .flex_1()
                                        .gap(px(6.))
                                        .child(bold(v.name.clone(), 16., p.ink).truncate())
                                        .child(
                                            text(
                                                format!("{}  →  {}", v.pattern, v.replacement),
                                                14.,
                                                p.muted,
                                            )
                                            .truncate(),
                                        ),
                                )
                                .child(glass::Checkbox::new(
                                    SharedString::from(format!("enable-rule-{key}")),
                                    tr("启用", "On"),
                                    v.enabled,
                                    cx.listener(move |s, on: &bool, _, cx| {
                                        if let Some(v) = s
                                            .lib
                                            .settings
                                            .text_replacement_rules
                                            .iter_mut()
                                            .find(|v| v.id == key)
                                        {
                                            v.enabled = *on;
                                            s.save_preferences();
                                            cx.notify()
                                        }
                                    }),
                                ))
                                .child(tools(Edit::Rule, &v.id, &v.name, true)),
                        ),
                    );
                }
                if prefs.text_replacement_rules.is_empty() {
                    body = body.child(self.empty(
                        tr("没有替换规则", "No rules"),
                        tr(
                            "可添加普通文本或正则表达式规则。",
                            "Use literal text or a regular expression.",
                        ),
                        p,
                    ))
                }
            }
            Section::Appearance => {
                let setting = |name: &'static str| {
                    row()
                        .w_full()
                        .gap(px(12.))
                        .min_h(px(48.))
                        .child(bold(name, 14.5, p.ink))
                        .child(gap())
                };
                let changes =
                    |id: &'static str, selected: &str, items: &[(&'static str, &'static str)]| {
                        Tabs::labels(
                            id,
                            p,
                            items.iter().map(|&(v, l)| (l, v == selected, v)),
                            false,
                            cx.listener(move |s, v: &&'static str, w, cx| s.style(id, v, w, cx)),
                        )
                    };
                body = body.child(
                    paper(p)
                        .gap(px(10.))
                        .p(px(20.))
                        .child(setting(tr("主题", "Theme")).child(changes(
                            "theme-mode",
                            &prefs.theme_mode,
                            &[
                                ("system", tr("系统", "Auto")),
                                ("light", tr("浅色", "Light")),
                                ("dark", tr("深色", "Dark")),
                            ],
                        )))
                        .child(line(p))
                        .child(setting(tr("强调色", "Accent")).child(changes(
                            "accent",
                            &prefs.accent,
                            &[
                                ("jade", tr("松绿", "Jade")),
                                ("indigo", tr("靛蓝", "Indigo")),
                                ("amber", tr("茶褐", "Amber")),
                                ("system", tr("系统", "Auto")),
                            ],
                        )))
                        .child(setting(tr("窗口材质", "Surface")).child(changes(
                            "surface",
                            &prefs.surface,
                            &[
                                ("glass", tr("玻璃", "Glass")),
                                ("mica", tr("云母", "Mica")),
                                ("solid", tr("实体", "Solid")),
                            ],
                        )))
                        .child(setting(tr("动效", "Motion")).child(changes(
                            "motion",
                            &prefs.motion,
                            &[
                                ("system", tr("系统", "Auto")),
                                ("full", tr("完整", "Full")),
                                ("reduced", tr("减少", "Reduced")),
                            ],
                        )))
                        .child(line(p))
                        .child(setting(tr("界面语言", "Language")).child(changes(
                            "language",
                            &prefs.language,
                            &[("zh", "简体中文"), ("en", "English")],
                        )))
                        .child(
                            setting(tr("对话字号", "Text size"))
                                .child(text(format!("{} px", prefs.text_size), 14., p.muted))
                                .child(glass::Stepper::new(
                                    "text-size",
                                    tr("对话字号", "Text size"),
                                    i64::from(prefs.text_size),
                                    13..=24,
                                    cx.listener(|s, n: &i64, _, cx| {
                                        s.lib.settings.text_size = *n as u8;
                                        s.save_preferences();
                                        cx.notify()
                                    }),
                                )),
                        )
                        .child(text(
                            tr(
                                "档案馆的钟刚敲过十一下。",
                                "The clock has just struck eleven.",
                            ),
                            prefs.text_size as f32,
                            p.muted,
                        ))
                        .child(line(p))
                        .child(
                            setting(tr("按 Enter 发送", "Enter to send")).child(
                                Switch::new(
                                    "enter",
                                    tr("按 Enter 发送", "Enter to send"),
                                    prefs.enter_to_send,
                                    cx.listener(|s, _, _, cx| {
                                        s.lib.settings.enter_to_send =
                                            !s.lib.settings.enter_to_send;
                                        s.writer.update(cx, |v, cx| {
                                            v.set_submit_on_enter(s.lib.settings.enter_to_send, cx)
                                        });
                                        s.save_preferences();
                                        cx.notify()
                                    }),
                                )
                                .accessory(),
                            ),
                        )
                        .child(text(
                            tr(
                                "始终可以用 Ctrl + Enter 发送，Shift + Enter 换行。",
                                "Ctrl + Enter always sends. Shift + Enter adds a line.",
                            ),
                            13.,
                            p.muted,
                        )),
                );
            }
            Section::Data => {
                let data = |name, desc, export, import| {
                    row()
                        .w_full()
                        .gap(px(9.))
                        .child(subtitle(name, desc))
                        .child(
                            ActionButton::new(
                                SharedString::from(format!("backup-{export:?}")),
                                tr("导出", "Export"),
                                cx.listener(move |s, _, _, cx| s.export_file(export, "", cx)),
                            )
                            .icon(I::Download),
                        )
                        .child(
                            ActionButton::new(
                                SharedString::from(format!("recover-{import:?}")),
                                tr("导入", "Import"),
                                cx.listener(move |s, _, _, cx| s.import_file(import, cx)),
                            )
                            .icon(I::FileUp)
                            .style(ButtonStyle::Gray),
                        )
                };
                let full = data(
                    tr("完整备份", "Full backup"),
                    tr(
                        "包含角色、世界书、所有分支与偏好设置。",
                        "Characters, books, every branch and preferences.",
                    ),
                    Export::Backup,
                    Import::Backup,
                );
                let prefs_file = data(
                    tr("设置快照", "Settings snapshot"),
                    tr(
                        "可导入旧版设置快照或 shared_preferences.json。",
                        "Import settings snapshots or shared_preferences.json.",
                    ),
                    Export::Settings,
                    Import::Settings,
                );
                let note = tr(
                    "JSON 备份不含密钥和草稿。恢复前会保留本机副本。",
                    "Portable backups omit keys and drafts. A local copy is kept before restore.",
                );
                let migrate = subtitle(
                    tr("从数据库恢复", "Restore from database"),
                    tr(
                        "选择本机 .sqlite3 备份，或只读导入旧版 playbook.db。",
                        "Open a local .sqlite3 backup or import a legacy playbook.db read-only.",
                    ),
                );
                let auto = subtitle(
                    tr("自动备份会话", "Automatic chat backups"),
                    tr(
                        "回复完成后在本机保存可恢复的会话 JSON。",
                        "Save local chat JSON after a completed reply.",
                    ),
                );
                let toggle = Switch::new(
                    "backup",
                    tr("自动备份", "Automatic backup"),
                    prefs.auto_backup,
                    cx.listener(|s, _, _, cx| {
                        s.lib.settings.auto_backup = !s.lib.settings.auto_backup;
                        s.save_preferences();
                        cx.notify()
                    }),
                )
                .accessory();
                let local = subtitle(
                    tr("本机数据", "Local files"),
                    tr("查看数据库与备份。", "View the database and backups."),
                );
                let reveal = ActionButton::new(
                    "open-home",
                    tr("打开文件夹", "Open folder"),
                    cx.listener(|s, _, _, cx| s.reveal_home(cx)),
                )
                .icon(I::FolderOpen);
                let reset = subtitle(
                    tr("清空当前资料库", "Reset library"),
                    tr("保留备份目录。", "The backup folder is kept."),
                );
                let clear=ActionButton::new("clear",tr("清空数据","Clear data"),cx.listener(|s,_,w,cx|{
                    let title=s.tr("清空当前资料库？","Clear library?");
                    let message=s.tr("所有角色、会话、世界书、草稿、素材与配置将被清空。操作前会保留一份本机备份。","Remove all chats, drafts, characters, lore, media and settings. A local backup will be kept.");
                    let question=Question::new(title,message,s.tr("清空","Clear")).destructive();
                    s.dialog.open(question,Decision::Clear,w,cx);
                    cx.notify();
                })).style(ButtonStyle::Destructive);
                body = body.child(
                    paper(p)
                        .gap(px(18.))
                        .p(px(20.))
                        .child(full)
                        .child(line(p))
                        .child(prefs_file)
                        .child(text(note, 13., p.muted))
                        .child(line(p))
                        .child(
                            row()
                                .gap(px(10.))
                                .child(migrate)
                                .child(self.import_button(Import::Database, cx)),
                        )
                        .child(line(p))
                        .child(row().gap(px(10.)).child(auto).child(toggle))
                        .child(line(p))
                        .child(row().gap(px(10.)).child(local).child(reveal))
                        .child(line(p))
                        .child(row().gap(px(10.)).child(reset).child(clear)),
                );
            }
        }
        body
    }

    fn style(&mut self, id: &str, v: &str, w: &mut Window, cx: &mut Context<Self>) {
        let prefs = &mut self.lib.settings;
        match id {
            "theme-mode" => {
                prefs.theme_mode = v.into();
                appearance::set_mode(
                    match v {
                        "light" => Mode::Light,
                        "dark" => Mode::Dark,
                        _ => Mode::System,
                    },
                    w,
                    cx,
                )
            }
            "surface" => {
                prefs.surface = v.into();
                appearance::set_material(
                    match v {
                        "mica" => Surface::Mica,
                        "solid" => Surface::Solid,
                        _ => Surface::Glass,
                    },
                    w,
                    cx,
                )
            }
            "motion" => {
                prefs.motion = v.into();
                appearance::set_motion(
                    match v {
                        "full" => Motion::Full,
                        "reduced" => Motion::Reduced,
                        _ => Motion::System,
                    },
                    w,
                    cx,
                )
            }
            "accent" => {
                prefs.accent = v.into();
                if v == "system" {
                    appearance::set_mode(appearance::current(cx).mode, w, cx)
                }
            }
            "language" => {
                prefs.language = v.into();
                let en = v == "en";
                cx.set_global(if en {
                    glass::components::Labels::default()
                } else {
                    glass::components::Labels::chinese()
                });
                self.search.update(cx, |s, cx| {
                    s.set_placeholder(
                        if en {
                            "Search your library"
                        } else {
                            "搜索会话、角色和世界书"
                        },
                        w,
                        cx,
                    )
                });
                self.writer.update(cx, |s, cx| {
                    s.set_placeholder(
                        if en {
                            "Write a message…"
                        } else {
                            "写下你的行动或对话…"
                        },
                        w,
                        cx,
                    )
                });
            }
            _ => {}
        }
        sync_accent(&self.lib.settings.accent, cx);
        self.save_preferences();
        cx.notify();
    }
}
