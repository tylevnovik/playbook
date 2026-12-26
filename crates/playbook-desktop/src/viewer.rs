//! Full-window read-only preview for images already in the local library.
use super::*;

#[derive(Clone)]
pub enum Album {
    Media,
    Message(String),
}
pub struct Viewer {
    album: Album,
    pub(super) index: usize,
    focus: Option<FocusHandle>,
}
impl Studio {
    pub fn picture(
        &self,
        source: Arc<Image>,
        album: Album,
        index: usize,
        p: Palette,
        cx: &Context<Self>,
    ) -> Div {
        let label = self.tr("查看大图", "View image");
        let (id, height) = match &album {
            Album::Media => (format!("picture-{index}"), 170.),
            Album::Message(msg) => (format!("attachment-{msg}-{index}"), 164.),
        };
        let card = hit(id.clone(), label, p)
            .relative()
            .w_full()
            .h(px(height))
            .overflow_hidden()
            .bg(rgb(p.soft))
            .child(
                img(source)
                    .absolute()
                    .inset_0()
                    .w_full()
                    .h(px(height))
                    .object_fit(ObjectFit::Contain),
            )
            .on_click(cx.listener(move |s, _, w, cx| {
                s.viewer = Some(Viewer {
                    album: album.clone(),
                    index,
                    focus: w.focused(cx),
                });
                w.focus(&s.focus, cx);
                cx.notify();
            }));
        target(id, card)
    }
    pub fn close_viewer(&mut self, w: &mut Window, cx: &mut Context<Self>) {
        if let Some(viewer) = self.viewer.take()
            && let Some(handle) = viewer.focus
        {
            w.focus(&handle, cx)
        }
        cx.notify();
    }
    fn image_count(&self, album: &Album) -> usize {
        match album {
            Album::Media => self.lib.settings.media_assets.len(),
            Album::Message(key) => self.thread.message(key).map_or(0, |m| m.attachments.len()),
        }
    }
    pub fn step_viewer(&mut self, by: isize, cx: &mut Context<Self>) {
        if let Some(v) = &self.viewer {
            let n = self.image_count(&v.album);
            if n > 0 {
                let index = (v.index as isize + by).rem_euclid(n as isize) as usize;
                self.viewer.as_mut().unwrap().index = index;
                cx.notify();
            }
        }
    }
    pub fn lightbox(&self, p: Palette, cx: &Context<Self>) -> Option<impl IntoElement + use<>> {
        let v = self.viewer.as_ref()?;
        let n = self.image_count(&v.album);
        let index = v.index;
        let (title, image) = match &v.album {
            Album::Media => {
                let a = self.lib.settings.media_assets.get(index)?;
                (a.title.clone(), self.art.load(&a.id, &a.data_uri))
            }
            Album::Message(key) => {
                let m = self.thread.message(key)?;
                let a = m.attachments.get(index)?;
                (
                    self.tr("消息附件", "Attachment").to_owned(),
                    self.art.attachment(&format!("message-{key}-{index}"), a),
                )
            }
        };
        let toolbar = row()
            .w_full()
            .gap(px(12.))
            .flex_shrink_0()
            .p(px(10.))
            .bg(rgb(p.sheet))
            .rounded(px(15.))
            .child(bold(title, 15., p.ink).truncate().flex_1())
            .when(n > 1, |d| {
                d.child(
                    ActionButton::new(
                        "previous-photo",
                        self.tr("上一张", "Previous"),
                        cx.listener(|s, _, _, cx| s.step_viewer(-1, cx)),
                    )
                    .symbol_only(I::ArrowLeft),
                )
                .child(text(format!("{} / {n}", index + 1), 14., p.muted))
                .child(
                    ActionButton::new(
                        "next-photo",
                        self.tr("下一张", "Next"),
                        cx.listener(|s, _, _, cx| s.step_viewer(1, cx)),
                    )
                    .symbol_only(I::ArrowRight),
                )
            })
            .child(target(
                "close-photo",
                ActionButton::new(
                    "close-photo",
                    self.tr("关闭", "Close"),
                    cx.listener(|s, _, w, cx| s.close_viewer(w, cx)),
                )
                .symbol_only(I::X),
            ));
        let stage = div()
            .relative()
            .flex_1()
            .w_full()
            .min_h_0()
            .overflow_hidden()
            .flex()
            .items_center()
            .justify_center();
        let stage = match image {
            Some(im) => stage.child(
                img(im)
                    .absolute()
                    .inset_0()
                    .size_full()
                    .object_fit(ObjectFit::Contain),
            ),
            None => stage.child(text(
                self.tr("无法显示图片", "Image unavailable"),
                16.,
                0xffffff,
            )),
        };
        Some(
            col()
                .absolute()
                .inset_0()
                .size_full()
                .id("lightbox")
                .occlude()
                .p(px(24.))
                .pt(px(48.))
                .gap(px(14.))
                .bg(tint(0x071114, 236))
                .child(stage)
                .child(toolbar),
        )
    }
}
