use super::*;
use base64::{Engine as _, engine::general_purpose::STANDARD};
use std::cell::RefCell;

pub fn palette(cx: &App, accent: &str) -> Palette {
    let mut p = Palette::get(cx);
    let (light, dark) = match accent {
        "indigo" => (0x5257a1, 0xb7bcff),
        "amber" => (0x944f26, 0xf8bd81),
        "system" => (p.blue, p.blue),
        _ => (0x14695e, 0x85d8bd),
    };
    if p.dark {
        p.canvas = 0x101b20;
        p.sheet = 0x1a292e;
        p.soft = 0x203236;
        p.muted = 0xafc1c3;
        p.faint = 0x9bb0b1;
        p.ink = 0xecf3f1;
        p.divider = 0x304246;
        p.border = 0x395055;
        p.blue = dark;
        p.hover = 0x25383c;
    } else {
        p.canvas = 0xf5f7f5;
        p.sheet = 0xffffff;
        p.soft = 0xf0f4f2;
        p.muted = 0x596c69;
        p.faint = 0x657470;
        p.ink = 0x182e2d;
        p.divider = 0xe2ebe6;
        p.border = 0xd8e2de;
        p.blue = light;
        p.hover = 0xe7efeb;
    }
    p.selected = u32::from(rgb(p.sheet).blend(tint(p.blue, if p.dark { 44 } else { 27 }))) >> 8;
    p
}

pub fn on_color(p: Palette) -> u32 {
    if p.dark { 0x112928 } else { 0xffffff }
}

pub fn gradient(start: u32, end: u32, angle: f32) -> Background {
    linear_gradient(
        angle,
        linear_color_stop(rgb(start), 0.),
        linear_color_stop(rgb(end), 1.),
    )
}

pub fn paper(p: Palette) -> Div {
    col()
        .flex_shrink_0()
        .bg(rgb(p.sheet))
        .rounded(px(18.))
        .border_1()
        .border_color(rgb(p.divider))
}

pub fn tag(value: impl Into<SharedString>, color: u32) -> Div {
    text(value, 12., color)
        .whitespace_nowrap()
        .flex_shrink_0()
        .line_height(px(22.))
        .px(px(8.))
        .rounded(px(7.))
        .bg(tint(color, 22))
}

pub fn line(p: Palette) -> Div {
    div().h(px(1.)).w_full().flex_shrink_0().bg(rgb(p.divider))
}

pub fn hit(
    id: impl Into<SharedString>,
    label: impl Into<SharedString>,
    p: Palette,
) -> Stateful<Div> {
    glass::components::tap(id.into())
        .aria_label(label.into())
        .rounded(px(12.))
        .with_feedback(p.row_feedback())
}

pub fn primary(id: &'static str, label: &'static str, symbol: I, p: Palette) -> Stateful<Div> {
    glass::components::tap(id)
        .aria_label(label)
        .flex_shrink_0()
        .h(px(38.))
        .gap(px(8.))
        .justify_center()
        .px(px(16.))
        .rounded(px(19.))
        .bg(rgb(p.blue))
        .hover(move |s| s.opacity(0.88))
        .active(|s| s.opacity(0.77))
        .child(icon(symbol, 17., on_color(p)))
        .child(bold(label, 14., on_color(p)).whitespace_nowrap())
}

pub fn target(_name: impl AsRef<str> + 'static, el: impl IntoElement) -> Div {
    let d = div().flex_shrink_0().child(el);
    #[cfg(feature = "capture")]
    let d = d.on_children_prepainted(move |bounds, _, cx| {
        glass::capture::record(_name.as_ref(), &bounds, cx)
    });
    d
}

pub fn badge_for(name: &str, size: f32, p: Palette) -> Div {
    let i = name
        .bytes()
        .fold(0usize, |h, b| h.wrapping_mul(31) + b as usize)
        % 4;
    let color = [p.blue, p.amber, p.card[3], p.card[1]][i];
    row()
        .size(px(size))
        .flex_shrink_0()
        .rounded_full()
        .bg(rgb(p.sheet).blend(tint(color, 37)))
        .justify_center()
        .child(bold(
            name.chars().next().unwrap_or('·').to_string(),
            size * 0.43,
            color,
        ))
}

// Stable references survive archive round trips without copying the same image
// into every room. Custom image IDs continue to resolve through the media table.
pub const HARBOR_SCENE: &str = "playbook:art/harbor";
pub const ACTOR_PORTRAIT: &str = "playbook:art/portrait";

type ImageCache = RefCell<HashMap<(String, usize), Arc<Image>>>;
pub struct Artwork {
    pub harbor: Arc<Image>,
    pub logo: Arc<Image>,
    portraits: HashMap<&'static str, Arc<Image>>,
    images: ImageCache,
}
impl Artwork {
    pub fn new() -> Self {
        macro_rules! png {
            ($name:literal) => {
                Arc::new(Image::from_bytes(
                    ImageFormat::Png,
                    include_bytes!(concat!(env!("OUT_DIR"), "/", $name, ".png")).to_vec(),
                ))
            };
        }
        Self {
            harbor: png!("harbor"),
            logo: png!("logo"),
            portraits: HashMap::from([
                ("sample-lin", png!("lin")),
                ("sample-carter", png!("carter")),
                ("sample-sean", png!("sean")),
            ]),
            images: RefCell::new(HashMap::new()),
        }
    }
    pub fn invalidate(&self) {
        self.images.borrow_mut().clear()
    }
    pub fn invalidate_drafts(&self) {
        self.images
            .borrow_mut()
            .retain(|(k, _), _| !k.starts_with("draft-"))
    }
    pub fn attachment(&self, key: &str, file: &pb::Attachment) -> Option<Arc<Image>> {
        let cache_key = (key.to_owned(), file.path.len());
        if let Some(im) = self.images.borrow().get(&cache_key) {
            return Some(im.clone());
        }
        let (mime, b64) = file.image_data()?;
        self.decode(cache_key, mime, b64)
    }
    pub fn load(&self, key: &str, uri: &str) -> Option<Arc<Image>> {
        let cache_key = (key.to_owned(), uri.len());
        if let Some(im) = self.images.borrow().get(&cache_key) {
            return Some(im.clone());
        }
        let (prefix, b64) = uri.split_once(',')?;
        if !prefix.starts_with("data:image/")
            || !prefix.ends_with(";base64")
            || b64.len() > 24 * 1024 * 1024
        {
            return None;
        }
        self.decode(
            cache_key,
            prefix.strip_prefix("data:")?.strip_suffix(";base64")?,
            b64,
        )
    }
    fn decode(&self, cache_key: (String, usize), mime: &str, b64: &str) -> Option<Arc<Image>> {
        let bytes = STANDARD.decode(b64).ok()?;
        let reader = image::ImageReader::new(std::io::Cursor::new(&bytes))
            .with_guessed_format()
            .ok()?;
        if reader.format()?.to_mime_type() != mime {
            return None;
        }
        let (w, h) = reader.into_dimensions().ok()?;
        if w == 0 || h == 0 || u64::from(w) * u64::from(h) > 32_000_000 {
            return None;
        }
        let format = match image::guess_format(&bytes).ok()? {
            image::ImageFormat::Png => ImageFormat::Png,
            image::ImageFormat::Jpeg => ImageFormat::Jpeg,
            image::ImageFormat::Gif => ImageFormat::Gif,
            image::ImageFormat::WebP => ImageFormat::Webp,
            _ => return None,
        };
        let im = Arc::new(Image::from_bytes(format, bytes));
        let mut cache = self.images.borrow_mut();
        if cache.len() >= 96 {
            cache.clear()
        }
        cache.insert(cache_key, im.clone());
        Some(im)
    }
    pub fn actor_image(&self, actor: &pb::Character) -> Option<Arc<Image>> {
        actor
            .avatar_path
            .as_deref()
            .and_then(|src| self.load(&format!("actor-{}", actor.id), src))
            .or_else(|| self.portraits.get(actor.id.as_str()).cloned())
    }
    pub fn scene_image(&self, lib: &Library, key: &str, actor: Option<&str>) -> Option<Arc<Image>> {
        match key {
            HARBOR_SCENE => Some(self.harbor.clone()),
            ACTOR_PORTRAIT => self.actor_image(lib.character(actor?)?),
            _ => self.load(key, &lib.settings.media(key)?.data_uri),
        }
    }
    pub fn portrait(&self, actor: &pb::Character, size: f32, p: Palette) -> Div {
        let source = self.actor_image(actor);
        match source {
            Some(source) => div().size(px(size)).flex_shrink_0().child(
                img(source)
                    .size_full()
                    .rounded(px(size * 0.31))
                    .object_fit(ObjectFit::Cover),
            ),
            None => badge_for(&actor.name, size, p),
        }
    }
    pub fn persona(&self, persona: &pb::Persona, size: f32, p: Palette) -> Div {
        if let Some(im) = persona
            .avatar_path
            .as_deref()
            .and_then(|v| self.load(&format!("persona-{}", persona.id), v))
        {
            div().size(px(size)).flex_shrink_0().child(
                img(im)
                    .size_full()
                    .rounded_full()
                    .object_fit(ObjectFit::Cover),
            )
        } else {
            badge_for(&persona.name, size, p)
        }
    }
    pub fn cover(&self, world: &pb::World, size: f32, p: Palette) -> Div {
        let color = if world.id == "sample-ritual" {
            (0x745445, 0x343044)
        } else {
            (0x428579, 0x123948)
        };
        row()
            .relative()
            .flex_shrink_0()
            .w(px(size * 0.77))
            .h(px(size))
            .justify_center()
            .rounded(px(5.))
            .bg(gradient(color.0, color.1, 135.))
            .child(
                div()
                    .absolute()
                    .top_0()
                    .bottom_0()
                    .left(px(4.))
                    .w(px(1.))
                    .bg(tint(0xffffff, 70)),
            )
            .child(icon(
                if world.id == "sample-ritual" {
                    I::Moon
                } else if world.id == "sample-harbor" {
                    I::Compass
                } else {
                    I::BookOpen
                },
                size * 0.37,
                if p.dark { 0xffdfaf } else { 0xffe8b6 },
            ))
    }
}

/// Match built-in buttons, menus, switches and focus rings to the book's
/// accent in both appearances. "System" is reset by appearance::set_mode.
pub fn sync_accent(name: &str, cx: &mut App) {
    if name == "system" {
        return;
    }
    let accent = palette(cx, name).blue;
    cx.global_mut::<appearance::Desktop>().accent = accent;
    gpui::component::Theme::update(cx, |theme| {
        theme.colors.primary = rgb(accent).into();
        theme.colors.ring = rgb(accent).into();
    });
}
