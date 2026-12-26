//! First-run guidance is reachable from the desk and F1 at any time.
use super::*;

impl Studio {
    pub fn toggle_guide(&mut self, w: &mut Window, cx: &mut Context<Self>) {
        if self.page == Page::Guide {
            self.visit(self.guide_return, w, cx);
            if self.page == Page::Conversation {
                w.focus(&self.writer.focus_handle(cx), cx)
            }
        } else {
            self.guide_return = self.page;
            self.visit(Page::Guide, w, cx);
        }
    }
    pub fn guide(&self, width: f32, p: Palette, cx: &Context<Self>) -> Div {
        let tr = |zh, en| self.tr(zh, en);
        let back = target(
            "guide-back",
            ActionButton::new(
                "back",
                tr("返回", "Back"),
                cx.listener(|s, _, w, cx| s.toggle_guide(w, cx)),
            )
            .icon(I::ArrowLeft)
            .small(),
        );
        let mut content = col()
            .w_full()
            .flex_shrink_0()
            .max_w(px(1180.))
            .mx_auto()
            .pt(px(6.))
            .pr(px(9.))
            .pb(px(22.))
            .gap(px(22.))
            .child(
                row()
                    .gap(px(15.))
                    .child(back)
                    .child(bold(Page::Guide.title(self.english()), 25., p.ink))
                    .child(gap())
                    .child(text(
                        format!("Playbook  {}", env!("CARGO_PKG_VERSION")),
                        13.,
                        p.muted,
                    )),
            );
        let mut steps = paper(p).p(px(20.)).gap(px(15.));
        let chapters = [
            (
                I::Feather,
                tr("先写一段", "Start with a scene"),
                tr(
                    "留空角色可自由写作。选两位以上就能群聊。写好台词后点「仅记录」，不用连接模型。",
                    "Choose any cast, or leave it empty. Pick two or more for a group. Add a line locally without a model.",
                ),
                tr("新建会话", "New chat"),
            ),
            (
                I::Cpu,
                tr("让模型接话", "Connect a model"),
                tr(
                    "编辑模型服务，填写地址、模型 ID 和密钥，保存后测试连接。本机免密服务可以留空密钥。",
                    "Edit a profile, fill in its endpoint, model ID and key, save and test. Local endpoints can omit the key.",
                ),
                tr("模型服务", "Models"),
            ),
            (
                I::BookOpen,
                tr("让设定随故事出现", "Add background knowledge"),
                tr(
                    "把世界书关联到角色或会话。词条关键词命中时，打开「提示词预览」就能看到模型将读到的设定。",
                    "Link a world book to a character or chat. Check Prompt preview to see which keywords brought lore into context.",
                ),
                tr("世界书", "World books"),
            ),
            (
                I::Database,
                tr("带上原来的资料", "Bring your library"),
                tr(
                    "可恢复旧版完整备份，或依次导入 playbook.db 和设置文件。恢复前会在本机保留一份副本。",
                    "Restore a full backup, or import playbook.db followed by settings. A local copy is saved before restore.",
                ),
                tr("数据管理", "Data"),
            ),
        ];
        for (idx, (symbol, title, detail, action)) in chapters.into_iter().enumerate() {
            if idx > 0 {
                steps = steps.child(line(p));
            }
            let listener = cx.listener(move |s, _, w, cx| match idx {
                0 => s.edit(Edit::Start, "", w, cx),
                2 => s.visit(Page::Worlds, w, cx),
                _ => {
                    s.section = if idx == 1 {
                        Section::Models
                    } else {
                        Section::Data
                    };
                    s.visit(Page::Settings, w, cx)
                }
            });
            let jump = ActionButton::new(
                SharedString::from(format!("guide-go-{idx}")),
                action,
                listener,
            )
            .small()
            .icon(I::ArrowUpRight);
            let title = row()
                .gap(px(9.))
                .child(icon(symbol, 18., p.blue))
                .child(bold(title, 16., p.ink).flex_1())
                .child(target(format!("step-{idx}"), jump));
            steps = steps.child(
                col()
                    .gap(px(8.))
                    .flex_shrink_0()
                    .child(title)
                    .child(text(detail, 14., p.muted).line_height(px(23.))),
            );
        }
        let mut keys = paper(p).p(px(19.)).gap(px(12.)).child(bold(
            tr("常用快捷键", "Keyboard shortcuts"),
            17.,
            p.ink,
        ));
        for (key, title) in [
            ("Ctrl + Enter", tr("发送并生成", "Send to model")),
            ("Shift + Enter", tr("换行", "New line")),
            ("Ctrl + N", tr("新建会话", "New chat")),
            (
                "Ctrl + K / F",
                tr("搜索资料和历史消息", "Search library and messages"),
            ),
            ("Ctrl + S", tr("保存编辑表单", "Save a form")),
            ("Ctrl + B", tr("折叠或展开侧栏", "Toggle sidebar")),
            ("F1", tr("打开或关闭此指南", "Toggle guide")),
            ("Esc", tr("关闭、取消或返回", "Close, cancel or return")),
        ] {
            keys = keys.child(
                row()
                    .gap(px(8.))
                    .child(text(title, 13.5, p.muted).flex_1())
                    .child(tag(key, p.blue)),
            )
        }
        let mut commands = paper(p).p(px(19.)).gap(px(11.)).child(bold(
            tr("切换发言人", "Switch speakers"),
            17.,
            p.ink,
        ));
        for (line, desc) in [
            (
                tr("/dm 风吹开了门。", "/dm The door blows open."),
                tr("旁白", "Narrator"),
            ),
            (
                tr("/as 林夜 你好。", "/as 林夜 Hello."),
                tr("指定角色", "Character"),
            ),
            (
                tr("/user 我推门进去。", "/user I go in."),
                tr("当前玩家", "Player"),
            ),
        ] {
            commands = commands.child(
                row()
                    .gap(px(12.))
                    .child(text(line, 13.5, p.blue).flex_1())
                    .child(text(desc, 13., p.muted)),
            )
        }
        let tips = col().gap(px(16.)).child(keys).child(commands);
        content = content.child(if width > 846. {
            row()
                .items_start()
                .gap(px(20.))
                .child(steps.flex_1())
                .child(tips.w(px((width * 0.38).min(430.))))
        } else {
            col().w_full().gap(px(18.)).child(steps).child(tips)
        });
        content
    }
}
