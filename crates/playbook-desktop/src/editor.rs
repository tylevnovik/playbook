//! Schemas describe editing and validation. Native input entities (including
//! composition, caret and undo) live for the whole draft, across tab changes.
use super::*;
use anyhow::{Context as _, Result, anyhow, bail, ensure};
use glass::{Checkbox, Choice, Detent, Picker, Sheet};
use serde_json::{Value, json};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Edit {
    Start,
    Chat,
    Character,
    World,
    Entry,
    State,
    Message,
    Rewrite,
    Persona,
    Profile,
    Quick,
    Rule,
    Preset,
    Sampler,
    Media,
}

pub type Choices = Vec<(String, String)>;
pub fn options<const N: usize>(pairs: [(&str, &str); N]) -> Choices {
    pairs
        .into_iter()
        .map(|(key, name)| (key.into(), name.into()))
        .collect()
}

#[derive(Clone, Debug)]
pub enum Kind {
    Text,
    Secret,
    Area(usize),
    Lines,
    Tags,
    Int(i64, i64),
    Float(f64, f64),
    Map,
    Bias,
    Json,
    Bool,
    Choice(Choices),
    Many(Choices),
    Picture,
}

pub struct Field {
    path: String,
    title: String,
    hint: String,
    tab: usize,
    required: bool,
    kind: Kind,
    input: Option<EditorInput>,
}
pub enum EditorInput {
    One(Entity<InputState>),
    Many(Entity<TextareaState>),
}
impl EditorInput {
    fn get(&self, cx: &App) -> String {
        match self {
            Self::One(v) => v.read(cx).value().to_string(),
            Self::Many(v) => v.read(cx).value().to_string(),
        }
    }
}
pub struct Editor {
    pub edit: Edit,
    pub title: &'static str,
    pub commit: &'static str,
    pub doc: Value,
    pub error: String,
    pub discarding: bool,
    pub active: usize,
    pub serial: String,
    pub scroll: ScrollHandle,
    tabs: Vec<&'static str>,
    fields: Vec<Field>,
    initial: Value,
}

fn display(v: &Value, kind: &Kind) -> String {
    match v {
        Value::Null => String::new(),
        Value::String(s) => s.clone(),
        Value::Array(a) => a.iter().filter_map(Value::as_str).collect::<Vec<_>>().join(
            if matches!(kind, Kind::Tags) {
                "，"
            } else {
                "\n"
            },
        ),
        Value::Object(obj) => obj
            .iter()
            .map(|(k, v)| {
                format!(
                    "{k}={}",
                    v.as_str()
                        .map(str::to_owned)
                        .unwrap_or_else(|| v.to_string())
                )
            })
            .collect::<Vec<_>>()
            .join("\n"),
        v => v.to_string(),
    }
}

fn assign(v: &mut Value, path: &str, value: Value) {
    let mut node = v;
    let mut parts = path.split('/').peekable();
    while let Some(part) = parts.next() {
        let key = part.replace("~1", "/").replace("~0", "~");
        if !node.is_object() {
            *node = json!({})
        }
        if parts.peek().is_none() {
            node[key] = value;
            break;
        }
        node = &mut node[key];
    }
}

impl Field {
    fn parse(&self, value: &str) -> Result<Value> {
        let v = value.trim();
        if self.required && v.is_empty() {
            bail!("请填写此项")
        }
        let result = match &self.kind {
            Kind::Int(min, max) => {
                if v.is_empty() {
                    return Ok(Value::Null);
                }
                let x = v.parse::<i64>().context("请输入整数")?;
                ensure!((*min..=*max).contains(&x), "范围 {min} – {max}");
                json!(x)
            }
            Kind::Float(min, max) => {
                if v.is_empty() {
                    return Ok(Value::Null);
                }
                let x = v.parse::<f64>().context("请输入数字")?;
                ensure!(
                    x.is_finite() && (*min..=*max).contains(&x),
                    "范围 {min} – {max}"
                );
                json!(x)
            }
            Kind::Lines | Kind::Tags => {
                let mut items = Vec::new();
                for s in v
                    .split(|c: char| {
                        c == '\n'
                            || (matches!(self.kind, Kind::Tags) && matches!(c, ',' | '，' | '、'))
                    })
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                {
                    if !items.contains(&s) {
                        items.push(s)
                    }
                }
                json!(items)
            }
            Kind::Map | Kind::Bias => {
                let mut map = json!({});
                for line in v.lines().filter(|x| !x.trim().is_empty()) {
                    let (key, val) = line.split_once('=').context("每行填写 键=值")?;
                    let key = key.trim();
                    ensure!(!key.is_empty(), "键不能为空");
                    map[key] = if matches!(self.kind, Kind::Bias) {
                        key.parse::<u64>().context("Token ID 必须为整数")?;
                        let x = val.trim().parse::<f64>().context("偏置应为数字")?;
                        ensure!((-100.0..=100.).contains(&x), "偏置范围 −100 – 100");
                        json!(x)
                    } else {
                        json!(val.trim())
                    };
                }
                map
            }
            Kind::Json => {
                if v.is_empty() {
                    return Ok(Value::Null);
                }
                let parsed: Value = serde_json::from_str(v)?;
                ensure!(
                    parsed
                        .as_array()
                        .is_some_and(|a| a.iter().all(Value::is_object)),
                    "请输入工具对象数组"
                );
                json!(v)
            }
            _ => json!(if matches!(self.kind, Kind::Area(_)) {
                value
            } else {
                v
            }),
        };
        Ok(result)
    }
}

impl Editor {
    pub fn new(edit: Edit, title: &'static str, commit: &'static str, doc: Value) -> Self {
        Self {
            edit,
            title,
            commit,
            doc,
            serial: pb::id(),
            scroll: ScrollHandle::new(),
            fields: vec![],
            tabs: vec![],
            active: 0,
            error: String::new(),
            discarding: false,
            initial: Value::Null,
        }
    }
    pub fn tab(&mut self, name: &'static str) -> &mut Self {
        self.tabs.push(name);
        self
    }
    pub fn add(
        &mut self,
        path: impl Into<String>,
        title: impl Into<String>,
        kind: Kind,
        hint: &str,
    ) -> &mut Self {
        self.fields.push(Field {
            path: path.into(),
            title: title.into(),
            tab: self.tabs.len().saturating_sub(1),
            hint: hint.into(),
            required: false,
            kind,
            input: None,
        });
        self
    }
    pub fn required(&mut self) -> &mut Self {
        self.fields.last_mut().unwrap().required = true;
        self
    }
    pub fn init(&mut self, w: &mut Window, cx: &mut Context<Studio>) {
        self.init_fields(0, w, cx);
        self.initial = self.doc.clone();
    }
    fn init_fields(&mut self, start: usize, w: &mut Window, cx: &mut Context<Studio>) {
        for f in &mut self.fields[start..] {
            let v = self
                .doc
                .pointer(&format!("/{}", f.path))
                .unwrap_or(&Value::Null);
            let hint = f.hint.clone();
            let value = display(v, &f.kind);
            f.input = match &f.kind {
                Kind::Choice(opts) => {
                    if v.is_null() && !opts.is_empty() && !opts[0].0.is_empty() {
                        assign(&mut self.doc, &f.path, json!(opts[0].0))
                    }
                    None
                }
                Kind::Bool | Kind::Many(_) | Kind::Picture => None,
                Kind::Area(_) | Kind::Lines | Kind::Map | Kind::Json | Kind::Bias => {
                    let rows = if let Kind::Area(n) = f.kind { n } else { 4 };
                    Some(EditorInput::Many(cx.new(|cx| {
                        TextareaState::new(w, cx)
                            .rows(rows)
                            .default_value(value)
                            .placeholder(hint)
                    })))
                }
                _ => Some(EditorInput::One(cx.new(|cx| {
                    InputState::new(w, cx)
                        .masked(matches!(f.kind, Kind::Secret))
                        .default_value(value)
                        .placeholder(hint)
                }))),
            }
        }
    }
    pub fn dirty(&self, cx: &App) -> bool {
        self.doc != self.initial
            || self.fields.iter().any(|f| {
                f.input.as_ref().is_some_and(|i| {
                    i.get(cx)
                        != display(
                            self.initial
                                .pointer(&format!("/{}", f.path))
                                .unwrap_or(&Value::Null),
                            &f.kind,
                        )
                })
            })
    }
    pub fn read(&mut self, cx: &App) -> Result<Value> {
        let mut v = self.doc.clone();
        for f in &self.fields {
            if let Some(i) = &f.input {
                let input = i.get(cx);
                let parsed = f.parse(&input).map_err(|err| {
                    self.active = f.tab;
                    anyhow!("{} · {err}", f.title)
                })?;
                assign(&mut v, &f.path, parsed);
            } else if f.required
                && v.pointer(&format!("/{}", f.path))
                    .is_none_or(|x| x.is_null() || x.as_str() == Some(""))
            {
                self.active = f.tab;
                bail!("{} · 请填写此项", f.title);
            }
        }
        Ok(v)
    }
    pub fn set(&mut self, path: &str, v: Value) {
        assign(&mut self.doc, path, v);
        self.error.clear();
        self.discarding = false;
    }

    #[cfg(feature = "capture")]
    pub fn select_text(
        &self,
        path: &str,
        range: std::ops::Range<usize>,
        cx: &mut App,
    ) -> Result<()> {
        let field = self
            .fields
            .iter()
            .find(|v| v.path == path)
            .context("missing editor field")?;
        let Some(EditorInput::Many(input)) = &field.input else {
            bail!("not a text area")
        };
        input.update(cx, |s, cx| s.set_selected_range(range, cx));
        Ok(())
    }

    #[cfg(feature = "capture")]
    pub fn type_in(&self, key: &str, val: &str, w: &mut Window, cx: &mut App) -> Result<()> {
        let field = self
            .fields
            .iter()
            .find(|f| f.path == key)
            .context("missing field")?;
        match field.input.as_ref().context("not a text field")? {
            EditorInput::One(v) => v.update(cx, |s, cx| s.set_value(val.to_owned(), w, cx)),
            EditorInput::Many(v) => v.update(cx, |s, cx| s.set_value(val.to_owned(), w, cx)),
        }
        Ok(())
    }
}

impl Studio {
    pub fn change(&mut self, path: &str, v: Value, cx: &mut Context<Self>) {
        if let Some(draft) = &mut self.editor {
            draft.set(path, v);
            cx.notify();
        }
    }

    fn field(&self, f: &Field, draft: &Editor, p: Palette, cx: &Context<Self>) -> Div {
        let key = f.path.clone();
        let title = f.title.clone();
        let v = draft
            .doc
            .pointer(&format!("/{key}"))
            .unwrap_or(&Value::Null);
        let label = bold(
            format!("{title}{}", if f.required { " *" } else { "" }),
            13.5,
            p.ink,
        )
        .flex_shrink_0();
        let mut body = col().gap(px(7.)).flex_shrink_0().w_full();
        let value = match &f.kind {
            Kind::Bool => {
                return row()
                    .gap(px(6.))
                    .h(px(35.))
                    .flex_shrink_0()
                    .child(Checkbox::new(
                        SharedString::from(format!("toggle-{key}")),
                        title,
                        v.as_bool().unwrap_or(false),
                        cx.listener(move |s, val: &bool, _, cx| s.change(&key, json!(*val), cx)),
                    ));
            }
            Kind::Choice(opts) => {
                let choice = v.as_str().unwrap_or("");
                let caption = opts
                    .iter()
                    .find(|(k, _)| k == choice)
                    .map(|(_, l)| l.as_str())
                    .unwrap_or("—");
                let values = opts
                    .iter()
                    .map(|(k, t)| Choice::new(t.clone(), k == choice, k.clone()))
                    .collect();
                let picker = Picker::new(
                    format!("pick-{key}"),
                    pb::excerpt(caption, 16),
                    values,
                    cx.listener(move |s, val: &String, _, cx| {
                        s.change(
                            &key,
                            if val.is_empty() {
                                Value::Null
                            } else {
                                json!(val)
                            },
                            cx,
                        )
                    }),
                )
                .style(glass::PickerStyle::Caption)
                .track_scroll(&draft.scroll);
                return row()
                    .w_full()
                    .justify_between()
                    .gap(px(12.))
                    .min_h(px(39.))
                    .flex_shrink_0()
                    .child(label)
                    .child(div().w(px(290.)).child(picker));
            }
            Kind::Many(opts) => {
                let values = v.as_array().cloned().unwrap_or_default();
                let mut items = row().w_full().flex_wrap().gap(px(6.));
                for (i, (id, caption)) in opts.iter().enumerate() {
                    let k = key.clone();
                    let value = json!(id);
                    let on = values.contains(&value);
                    let mut next = values.clone();
                    if on {
                        next.retain(|x| x != &value)
                    } else {
                        next.push(value)
                    }
                    let n = values.iter().position(|x| x == id).map(|x| x + 1);
                    let caption = if k.ends_with("queued_character_ids") && on {
                        format!("{}. {caption}", n.unwrap())
                    } else {
                        caption.clone()
                    };
                    items = items.child(target(
                        format!("option-{k}-{i}"),
                        hit(format!("choose-{k}-{i}"), caption.clone(), p)
                            .max_w(px(270.))
                            .gap(px(6.))
                            .rounded(px(16.))
                            .px(px(12.))
                            .h(px(32.))
                            .bg(rgb(if on { p.selected } else { p.soft }))
                            .child(icon(
                                if on { I::Check } else { I::Plus },
                                15.,
                                if on { p.blue } else { p.muted },
                            ))
                            .child(text(caption, 13.5, if on { p.blue } else { p.ink }).truncate())
                            .on_click(
                                cx.listener(move |s, _, _, cx| s.change(&k, json!(&next), cx)),
                            ),
                    ));
                }
                if opts.is_empty() {
                    items = items.child(text(
                        self.tr("暂无可选项", "No items available"),
                        13.,
                        p.muted,
                    ))
                }
                items.into_any_element()
            }
            Kind::Picture => {
                let upload = key.clone();
                let img = v.as_str().and_then(|s| self.art.load(&draft.serial, s));
                row()
                    .gap(px(12.))
                    .children(img.map(|im| {
                        gpui::img(im)
                            .size(px(68.))
                            .rounded(px(13.))
                            .object_fit(ObjectFit::Cover)
                    }))
                    .child(
                        ActionButton::new(
                            "picture",
                            self.tr("选择图片", "Choose image"),
                            cx.listener(move |s, _, _, cx| s.pick_picture(upload.clone(), cx)),
                        )
                        .icon(I::Image),
                    )
                    .when(!v.is_null(), |d| {
                        d.child(
                            ActionButton::new(
                                "remove-picture",
                                self.tr("移除", "Remove"),
                                cx.listener(move |s, _, _, cx| {
                                    s.art.invalidate();
                                    s.change(&key, Value::Null, cx)
                                }),
                            )
                            .style(ButtonStyle::Plain),
                        )
                    })
                    .into_any_element()
            }
            _ => match f.input.as_ref().expect("field initialized") {
                EditorInput::One(input) => glass::text_field(input, matches!(f.kind, Kind::Secret))
                    .aria_label(title)
                    .w_full()
                    .min_h(px(36.))
                    .into_any_element(),
                EditorInput::Many(input) => glass::text_view(input)
                    .aria_label(title)
                    .w_full()
                    .into_any_element(),
            },
        };
        body = body.child(label).child(value);
        if !f.hint.is_empty()
            && (matches!(
                f.kind,
                Kind::Many(_) | Kind::Picture | Kind::Map | Kind::Bias | Kind::Json
            ) || f.required)
        {
            body = body.child(text(f.hint.clone(), 12., p.muted))
        }
        body
    }

    pub fn sheet(&self, p: Palette, cx: &Context<Self>) -> Sheet {
        let mut content = col().gap(px(14.)).w_full().pb(px(12.)).px(px(4.));
        let mut header = col().gap(px(8.)).px(px(4.)).w_full();
        let mut label = "";
        let mut save = "";
        let mut height = 640.;
        if let Some(draft) = &self.editor {
            label = draft.title;
            save = draft.commit;
            if draft.tabs.len() > 1 {
                header = header.child(Tabs::labels(
                    "draft-tabs",
                    p,
                    draft
                        .tabs
                        .iter()
                        .enumerate()
                        .map(|(i, name)| (*name, i == draft.active, i)),
                    false,
                    cx.listener(|s, idx: &usize, w, cx| {
                        s.sync_cast(w, cx);
                        if let Some(e) = s.editor.as_mut() {
                            e.active = *idx;
                            e.scroll.set_offset(Default::default());
                            e.discarding = false;
                            cx.notify()
                        }
                    }),
                ));
            }
            if !draft.error.is_empty() {
                header = header.child(glass::field_message(p, draft.error.clone(), true))
            }
            if draft.discarding {
                header = header.child(
                    row()
                        .w_full()
                        .gap(px(12.))
                        .child(bold(
                            self.tr("放弃未保存的更改？", "Discard unsaved changes?"),
                            14.,
                            p.ink,
                        ))
                        .child(gap())
                        .child(ActionButton::new(
                            "keep",
                            self.tr("继续编辑", "Keep editing"),
                            cx.listener(|s, _, _, cx| {
                                if let Some(e) = s.editor.as_mut() {
                                    e.discarding = false;
                                    cx.notify()
                                }
                            }),
                        ))
                        .child(
                            ActionButton::new(
                                "discard",
                                self.tr("放弃", "Discard"),
                                cx.listener(|s, _, w, cx| s.close_editor(w, cx)),
                            )
                            .style(ButtonStyle::Destructive),
                        ),
                );
            }
            for f in draft.fields.iter().filter(|v| v.tab == draft.active) {
                let actor = actor_field(&f.path);
                if actor.as_deref().is_some_and(|id| !draft.in_cast(id)) {
                    continue;
                }
                content = content.child(self.field(f, draft, p, cx));
                if f.path.starts_with("visual/")
                    && let Some(key) = draft
                        .doc
                        .pointer(&format!("/{}", f.path))
                        .and_then(Value::as_str)
                    && let Some(source) = self.art.scene_image(&self.lib, key, actor.as_deref())
                {
                    // Constrain the image itself as well as its frame. A
                    // percentage width can otherwise make the bitmap's intrinsic
                    // aspect ratio grow a portrait past the viewport.
                    let preview = if actor.is_none() {
                        img(source)
                            .w_full()
                            .h(px(156.))
                            .max_h(px(156.))
                            .rounded(px(13.))
                            .object_fit(ObjectFit::Cover)
                    } else {
                        img(source)
                            .size(px(116.))
                            .rounded(px(13.))
                            .object_fit(ObjectFit::Contain)
                    };
                    content = content.child(
                        row()
                            .w_full()
                            .justify_center()
                            .flex_shrink_0()
                            .rounded(px(13.))
                            .bg(rgb(p.soft))
                            .child(preview),
                    );
                }
            }
            if matches!(
                draft.edit,
                Edit::World | Edit::Quick | Edit::State | Edit::Message | Edit::Rewrite
            ) {
                height = 490.
            }
        }
        let sheet = Sheet::new(
            "draft",
            label,
            self.editor.as_ref().map(|_| Detent::Medium),
            content,
            cx.listener(|s, level: &Option<Detent>, w, cx| {
                if level.is_none() {
                    s.cancel_editor(w, cx)
                }
            }),
        )
        .width(670.)
        .medium_height(height)
        .expandable(false)
        .close_label(self.tr("取消", "Cancel"))
        .trailing(target(
            "save",
            primary("save", save, I::Check, p)
                .h(px(34.))
                .on_click(cx.listener(|s, _, w, cx| s.save_editor(w, cx))),
        ));
        if let Some(e) = &self.editor {
            sheet.fixed_header(header).track_scroll(&e.scroll)
        } else {
            sheet
        }
    }

    pub fn cancel_editor(&mut self, w: &mut Window, cx: &mut Context<Self>) {
        if let Some(e) = &mut self.editor
            && !e.discarding
            && e.dirty(cx)
        {
            e.discarding = true;
            cx.notify();
            return;
        }
        self.close_editor(w, cx)
    }
    pub fn close_editor(&mut self, w: &mut Window, cx: &mut Context<Self>) {
        self.editor = None;
        if self.page == Page::Conversation {
            w.focus(&self.writer.focus_handle(cx), cx)
        } else {
            w.focus(&self.focus, cx)
        }
        cx.notify();
    }
}

impl Editor {
    pub fn duplicate(&mut self, w: &mut Window, cx: &mut Context<Studio>) {
        self.set("id", json!(pb::id()));
        self.set("is_built_in", json!(false));
        if self.edit == Edit::Profile {
            self.set("api_key", json!(""))
        }
        let field = if self.edit == Edit::Quick {
            "title"
        } else {
            "name"
        };
        let name = self.doc[field].as_str().unwrap_or_default().to_string();
        self.set(field, json!(format!("{name} (2)")));
        self.init(w, cx);
        cx.notify();
    }
    pub fn selection(&self, field: &str, cx: &App) -> Option<std::ops::Range<usize>> {
        match self
            .fields
            .iter()
            .find(|v| v.path == field)?
            .input
            .as_ref()?
        {
            EditorInput::Many(v) => Some(v.read(cx).selected_range()).filter(|r| !r.is_empty()),
            _ => None,
        }
    }
}

const DEPTH: &str = "group_chat_control/depth_prompts_by_character_id/";
const SPRITE: &str = "visual/sprite_asset_ids_by_character_id/";

fn actor_field(path: &str) -> Option<String> {
    path.strip_prefix(DEPTH)
        .or_else(|| path.strip_prefix(SPRITE))
        .map(|id| id.replace("~1", "/").replace("~0", "~"))
}
impl Editor {
    fn in_cast(&self, id: &str) -> bool {
        self.doc["character_ids"]
            .as_array()
            .is_some_and(|ids| ids.iter().any(|v| v == id))
    }
}
impl Studio {
    pub fn art_options(&self, kind: &str) -> Choices {
        let built_in = if kind == "background" {
            (
                HARBOR_SCENE.into(),
                self.tr("内置 · 雾港旧城", "Built-in · Fog Harbor").into(),
            )
        } else {
            (
                ACTOR_PORTRAIT.into(),
                self.tr("使用角色头像", "Use character portrait").into(),
            )
        };
        [(String::new(), self.tr("无", "None").into()), built_in]
            .into_iter()
            .chain(
                self.lib
                    .settings
                    .media_assets
                    .iter()
                    .filter(|m| m.kind == kind)
                    .map(|m| (m.id.clone(), m.title.clone())),
            )
            .collect()
    }

    /// Keep existing input entities (including undo stacks) when the cast
    /// changes. Only create depth and sprite controls for selected actors.
    pub fn sync_cast(&mut self, w: &mut Window, cx: &mut Context<Self>) {
        let Some(e) = self
            .editor
            .as_ref()
            .filter(|e| matches!(e.edit, Edit::Chat | Edit::Start))
        else {
            return;
        };
        let cast: Choices = e.doc["character_ids"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|v| self.lib.character(v.as_str()?))
            .map(|c| (c.id.clone(), c.name.clone()))
            .collect();
        let sprites = self.art_options("sprite");
        let depth = self.tr("深度提示词", "Depth prompt");
        let sprite = self.tr("立绘", "Sprite");
        let editor = self.editor.as_mut().unwrap();
        for f in &mut editor.fields {
            if matches!(
                f.path.as_str(),
                "group_chat_control/disabled_character_ids"
                    | "group_chat_control/queued_character_ids"
            ) {
                f.kind = Kind::Many(cast.clone());
            }
        }
        let start = editor.fields.len();
        for (key, name) in cast {
            let k = schemas::escape_path(&key);
            let field = format!("{DEPTH}{k}");
            if editor.fields.iter().any(|f| f.path == field) {
                continue;
            }
            editor.add(field, format!("{name} · {depth}"), Kind::Area(2), "");
            editor.fields.last_mut().unwrap().tab = 2;
            editor.add(
                format!("{SPRITE}{k}"),
                format!("{name} · {sprite}"),
                Kind::Choice(sprites.clone()),
                "",
            );
        }
        editor.init_fields(start, w, cx);
    }
}

#[cfg(test)]
mod tests {
    use super::{Field, Kind, assign, display};
    use serde_json::{Value, json};

    fn field(kind: Kind) -> Field {
        Field {
            kind,
            path: "test".into(),
            title: String::new(),
            hint: String::new(),
            tab: 0,
            required: false,
            input: None,
        }
    }

    #[test]
    fn nested_keys_follow_json_pointer_escaping() {
        let mut value = json!({"visual": {"sprites": {"unrelated": 42}}, "other": [1]});
        let path = "visual/sprites/a~1b~0c~01";
        assign(&mut value, path, json!("portrait"));
        assert_eq!(value["visual"]["sprites"]["a/b~c~1"], "portrait");
        assert_eq!(value.pointer(&format!("/{path}")).unwrap(), "portrait");
        assert_eq!(value["visual"]["sprites"]["unrelated"], 42);
        assert_eq!(value["other"], json!([1]));
        assign(&mut value, "notes/new", Value::Null);
        assert!(value["notes"].get("new").is_some());
    }

    #[test]
    fn numbers_are_optional_but_reject_non_finite_values() {
        let mut number = field(Kind::Float(-2., 2.));
        for invalid in ["nan", "NaN", "inf", "-inf", "-2.001", "3", "0x10"] {
            assert!(number.parse(invalid).is_err(), "{invalid}");
        }
        assert_eq!(number.parse(" \t ").unwrap(), Value::Null);
        assert_eq!(number.parse(" -1.5 ").unwrap(), json!(-1.5));
        number.required = true;
        assert!(number.parse("   ").is_err());
        let integer = field(Kind::Int(0, 12));
        assert!(integer.parse("4.2").is_err());
        assert!(integer.parse("-1").is_err());
        assert_eq!(integer.parse(" 12 ").unwrap(), 12);
    }

    #[test]
    fn form_types_preserve_prose_and_normalize_lists() {
        let prose = "  雾又来了。\n\n    indent  \n";
        assert_eq!(field(Kind::Area(4)).parse(prose).unwrap(), prose);
        assert_eq!(
            field(Kind::Secret).parse(" key-test \r\n").unwrap(),
            "key-test"
        );
        assert_eq!(
            field(Kind::Tags).parse("潮，海、潮,水\n雾").unwrap(),
            json!(["潮", "海", "水", "雾"])
        );
        let lines = field(Kind::Lines);
        let stops = json!(["1,2", "{stop}", "。"]);
        assert_eq!(lines.parse(&display(&stops, &lines.kind)).unwrap(), stops);
        let macros = field(Kind::Map);
        let values = json!({"user":"Alex","note":"a=b"});
        assert_eq!(
            macros.parse(&display(&values, &macros.kind)).unwrap(),
            values
        );
        assert!(macros.parse("only a name").is_err());
    }

    #[test]
    fn provider_controls_validate_bias_and_tool_shapes() {
        let bias = field(Kind::Bias);
        assert_eq!(
            bias.parse("123=100\n0=-0.25").unwrap(),
            json!({"123":100., "0":-0.25})
        );
        for line in ["=42", "-1=2", "1=NaN", "2=-101", "1=101", "1=foo"] {
            assert!(bias.parse(line).is_err(), "{line}");
        }
        let tools = field(Kind::Json);
        assert_eq!(tools.parse(" ").unwrap(), Value::Null);
        for invalid in ["{", "{}", "null", "[null]", "[1]"] {
            assert!(tools.parse(invalid).is_err());
        }
        let valid = r#"[{"type":"function","function":{"name":"note"}}]"#;
        assert_eq!(tools.parse(valid).unwrap(), valid);
    }
}
