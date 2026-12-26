//! Editable examples shared with the mobile app. Never write a fake conversation.
use crate::*;
use serde::Deserialize;

#[derive(Deserialize)]
struct Samples {
    characters: Vec<Character>,
    worlds: Vec<World>,
    entries: Vec<Entry>,
}

pub fn library() -> Library {
    let mut s: Samples =
        serde_json::from_str(include_str!("../data/examples.json")).expect("bundled examples");
    let stamp = now();
    for c in &mut s.characters {
        c.created_at = stamp.clone();
        c.updated_at = stamp.clone();
    }
    for b in &mut s.worlds {
        b.created_at = stamp.clone();
        b.updated_at = stamp.clone();
    }
    Library {
        characters: s.characters,
        worlds: s.worlds,
        entries: s.entries,
        ..Library::default()
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn examples_are_linked() {
        let lib = super::library();
        assert_eq!(lib.characters.len(), 3);
        assert_eq!(lib.entries.len(), 6);
        assert!(
            lib.characters
                .iter()
                .all(|c| lib.world(&c.world_book_ids[0]).is_some())
        );
    }
}
