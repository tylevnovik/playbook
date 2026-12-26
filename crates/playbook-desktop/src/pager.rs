//! Bound the work per frame even for long imports. The header and footer
//! always address the same page, while only one jump field can own focus.
use super::*;
use glass::{
    PageAction, Pagination,
    pagination::{Density, Editor as PageEditor, Language, Seek, parse_page},
};
use gpui::component::input::InputEvent;
use std::ops::Range;

// Complete rows at both gallery widths and both character-card widths.
const PAGE_SIZE: usize = 24;
const TOP: &str = "catalog-top";
const BOTTOM: &str = "catalog-bottom";

#[derive(Clone, Copy)]
struct Jump {
    id: &'static str,
    pages: Pagination,
    editor: PageEditor,
}

pub struct Pager {
    pub offset: usize,
    pub(super) field: Entity<InputState>,
    jump: Option<Jump>,
}

impl Pager {
    pub fn new(w: &mut Window, cx: &mut Context<Studio>) -> Self {
        let field = cx.new(|cx| InputState::new(w, cx));
        cx.subscribe_in(&field, w, |s, input, ev: &InputEvent, w, cx| {
            let Some(jump) = s.pager.jump else { return };
            if s.editor.is_some() || s.dialog.active() || s.viewer.is_some() {
                return;
            }
            match ev {
                InputEvent::PressEnter { .. } if !input.read(cx).is_composing() => {
                    s.turn_page(jump.id, jump.pages, PageAction::Submit, w, cx)
                }
                InputEvent::Change => cx.notify(),
                _ => {}
            }
        })
        .detach();
        Self {
            offset: 0,
            field,
            jump: None,
        }
    }
    pub fn reset(&mut self) {
        self.offset = 0;
        self.jump = None;
    }
    pub fn dismiss(&mut self) {
        self.jump = None;
    }
    pub fn range(&self, total: usize) -> Range<usize> {
        page_range(total, self.offset)
    }
}

fn page_range(total: usize, offset: usize) -> Range<usize> {
    let start = offset.min(total.saturating_sub(1)) / PAGE_SIZE * PAGE_SIZE;
    start..(start + PAGE_SIZE).min(total)
}

impl Studio {
    pub fn page_key(&mut self, key: &str, w: &mut Window, cx: &mut Context<Self>) -> bool {
        let Some(jump) = self.pager.jump else {
            return false;
        };
        let field = &self.pager.field;
        if !field.focus_handle(cx).is_focused(w) || field.read(cx).is_composing() {
            return false;
        }
        match key {
            "escape" => self.turn_page(jump.id, jump.pages, PageAction::Cancel, w, cx),
            "up" | "down" => PageEditor::step(
                field,
                jump.pages.page(),
                jump.pages.last(),
                key == "up",
                w,
                cx,
            ),
            _ => return false,
        }
        true
    }

    fn turn_page(
        &mut self,
        id: &'static str,
        pages: Pagination,
        action: PageAction,
        w: &mut Window,
        cx: &mut Context<Self>,
    ) {
        let pager = &mut self.pager;
        let page = match action {
            PageAction::Edit => {
                pager.jump = Some(Jump {
                    id,
                    pages,
                    editor: PageEditor::default(),
                });
                PageEditor::begin(&pager.field, pages.page(), w, cx);
                None
            }
            PageAction::Go(n) => Some(n),
            PageAction::Cancel => {
                pager.dismiss();
                w.focus(&self.focus, cx);
                None
            }
            PageAction::Submit => {
                let page = parse_page(&pager.field.read(cx).value(), pages.last());
                if page.is_none()
                    && let Some(jump) = &mut pager.jump
                {
                    jump.editor.invalid = true;
                    pager.field.update(cx, |v, cx| {
                        v.focus(w, cx);
                        v.select_all(w, cx);
                    });
                }
                page
            }
            PageAction::Scrub(action) => {
                let Some(jump) = &mut pager.jump else { return };
                match action {
                    Seek::Preview(n) => {
                        jump.editor.preview = Some(n);
                        None
                    }
                    Seek::Cancel => {
                        jump.editor.preview = None;
                        None
                    }
                    Seek::Commit(n) => Some(n),
                }
            }
        };
        if let Some(n) = page {
            pager.offset = pages.offset_for(n);
            pager.dismiss();
            w.focus(&self.focus, cx);
            self.scroller.set_offset(Default::default());
        }
        cx.notify();
    }

    pub fn page_strip(
        &self,
        total: usize,
        top: bool,
        thin: bool,
        cx: &Context<Self>,
    ) -> Option<Div> {
        if total <= PAGE_SIZE {
            return None;
        }
        let id = if top { TOP } else { BOTTOM };
        let density = if thin {
            Density::Compact
        } else {
            Density::Full
        };
        let (language, unit) = if self.english() {
            (Language::English, "items")
        } else {
            (Language::Chinese, "项")
        };
        let pages = Pagination::new(id, total, self.pager.range(total).start, PAGE_SIZE)
            .density(density, if thin { 440. } else { 680. })
            .language(language, unit);
        let editor = self.pager.jump.filter(|j| j.id == id).map(|j| j.editor);
        Some(pages.build(
            &self.pager.field,
            editor,
            &self.scroller,
            cx,
            cx.listener(move |s, a, w, cx| s.turn_page(id, pages, *a, w, cx)),
        ))
    }

    pub fn locate_item(&mut self, kind: Edit, key: &str) {
        let index = match (self.page, kind) {
            (Page::Characters, Edit::Character) => {
                self.lib.characters.iter().position(|a| a.id == key)
            }
            (Page::Media, Edit::Media) => self
                .lib
                .settings
                .media_assets
                .iter()
                .position(|a| a.id == key),
            (Page::Chats, Edit::Chat) => self.lib.chats.iter().position(|c| c.id == key),
            (Page::Worlds, Edit::Entry) => {
                // Same stable descending order as the visible list.
                let Some(item) = self.lib.entry(key) else {
                    return;
                };
                let mut before = true;
                Some(
                    self.lib
                        .entries
                        .iter()
                        .filter(|e| {
                            if e.id == item.id {
                                before = false;
                            }
                            e.world_book_id == item.world_book_id
                                && (e.priority > item.priority
                                    || (before && e.priority == item.priority))
                        })
                        .count(),
                )
            }
            _ => None,
        };
        if let Some(index) = index {
            let offset = index / PAGE_SIZE * PAGE_SIZE;
            if offset != self.pager.offset {
                self.pager.offset = offset;
                self.scroller.set_offset(Default::default());
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{PAGE_SIZE, page_range};
    #[test]
    fn collection_pages_are_complete_even_after_deleting_the_last_item() {
        for n in [0, 1, PAGE_SIZE, PAGE_SIZE + 1, 1025] {
            let actual: Vec<_> = (0..n)
                .step_by(PAGE_SIZE)
                .flat_map(|start| page_range(n, start))
                .collect();
            assert_eq!(actual, (0..n).collect::<Vec<_>>());
            assert_eq!(page_range(n, usize::MAX).end, n);
        }
        assert_eq!(page_range(48, 48), 24..48);
        assert_eq!(page_range(0, 48), 0..0);
    }
}
