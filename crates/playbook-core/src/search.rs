use crate::*;
use regex::RegexBuilder;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Scope {
    Chat,
    Character,
    World,
    Entry,
    Media,
    Message,
}

#[derive(Clone, Debug)]
pub struct Hit {
    pub kind: Scope,
    pub key: String,
    pub parent: Option<String>,
    pub title: String,
    pub detail: String,
}

#[derive(Default)]
pub struct Matches {
    pub hits: Vec<Hit>,
    pub more: bool,
}

/// Literal Unicode search over loaded text only. The result stores small
/// excerpts and IDs. No image bytes, access tokens or regular expressions
/// supplied by imports are searched or interpreted here.
pub fn find<'a>(
    lib: &Library,
    room: impl Fn(&str) -> Option<&'a Thread>,
    needle: &str,
    limit: usize,
) -> Matches {
    let needle = needle.trim();
    if needle.is_empty() || needle.len() > 4096 {
        return Matches::default();
    }
    let Ok(query) = RegexBuilder::new(&regex::escape(needle))
        .case_insensitive(true)
        .build()
    else {
        return Matches::default();
    };
    let mut result = Matches::default();
    let snippet = |source: &str| -> Option<String> {
        let m = query.find(source)?;
        let start = source[..m.start()]
            .char_indices()
            .rev()
            .nth(19)
            .map_or(0, |(i, _)| i);
        let prefix = if start == 0 { "" } else { "…" };
        Some(format!("{prefix}{}", excerpt(&source[start..], 90)))
    };
    let mut add = |kind: Scope, key: &str, parent: Option<&str>, title: &str, detail: String| {
        if result.hits.len() >= limit {
            result.more = true;
            return false;
        }
        result.hits.push(Hit {
            kind,
            key: key.to_string(),
            parent: parent.map(str::to_owned),
            title: excerpt(title, 96),
            detail,
        });
        true
    };
    for c in &lib.chats {
        if query.is_match(c.label()) || query.is_match(&c.summary) {
            let desc = snippet(&c.summary)
                .or_else(|| lib.previews.get(&c.id).map(|v| v.1.clone()))
                .unwrap_or_default();
            if !add(Scope::Chat, &c.id, None, c.label(), desc) {
                return result;
            }
        }
    }
    for c in &lib.characters {
        if query.is_match(&c.name)
            || c.tags.iter().any(|t| query.is_match(t))
            || query.is_match(&c.description)
            || query.is_match(&c.greeting)
        {
            let desc = snippet(&c.description)
                .or_else(|| snippet(&c.greeting))
                .unwrap_or_else(|| excerpt(&c.description, 90));
            if !add(Scope::Character, &c.id, None, &c.name, desc) {
                return result;
            }
        }
    }
    for b in &lib.worlds {
        if (query.is_match(&b.name) || query.is_match(&b.description))
            && !add(
                Scope::World,
                &b.id,
                None,
                &b.name,
                excerpt(&b.description, 90),
            )
        {
            return result;
        }
    }
    for e in &lib.entries {
        let detail = snippet(&e.content);
        if detail.is_some()
            || query.is_match(&e.name)
            || e.keywords.iter().any(|k| query.is_match(k))
        {
            let title = lib
                .world(&e.world_book_id)
                .map(|v| format!("{}  ·  {}", v.name, e.name))
                .unwrap_or_else(|| e.name.clone());
            if !add(
                Scope::Entry,
                &e.id,
                Some(&e.world_book_id),
                &title,
                detail.unwrap_or_else(|| excerpt(&e.content, 90)),
            ) {
                return result;
            }
        }
    }
    for item in &lib.settings.media_assets {
        if query.is_match(&item.title)
            && !add(
                Scope::Media,
                &item.id,
                None,
                &item.title,
                item.mime_type.clone(),
            )
        {
            return result;
        }
    }
    for c in &lib.chats {
        let Some(t) = room(&c.id) else { continue };
        for m in t.messages.iter().rev() {
            if let Some(desc) = snippet(&m.content) {
                let title = format!("{}  ·  {}", c.label(), lib.speaker(c, m));
                if !add(Scope::Message, &m.id, Some(&c.id), &title, desc) {
                    return result;
                }
            }
        }
    }
    result
}
