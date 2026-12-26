//! Some Flutter databases did not enable SQLite foreign-key cascades. A
//! deletion could leave invisible messages, notes and join rows in an export.
//! Never attach those rows to a new chat. Offer the remaining library for
//! explicit review, with exact counts. The ordinary import API stays strict.
use super::*;
use std::collections::HashSet;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Detached {
    pub messages: usize,
    pub states: usize,
    pub entries: usize,
    pub links: usize,
}

#[derive(Clone)]
pub struct ReviewedArchive {
    pub archive: Archive,
    pub detached: Detached,
}

impl ReviewedArchive {
    pub fn backup(bytes: &[u8]) -> Result<Self> {
        Self::read(decode_json(bytes)?)
    }

    pub fn database(path: &Path) -> Result<Self> {
        Self::read(Archive::legacy_tables(path)?)
    }

    fn read(mut doc: Value) -> Result<Self> {
        // Only recognize full Flutter v2 table sets. Treat native files,
        // partial tables and older schemas exactly like strict imports.
        let mut detached = Detached::default();
        if doc["version"] == 2
            && doc.get("native").is_none()
            && TABLES
                .iter()
                .filter(|&&name| name != "settings")
                .all(|&name| doc[name].is_array())
        {
            let ids = |table: &str| -> Result<HashSet<String>> {
                doc[table]
                    .as_array()
                    .unwrap()
                    .iter()
                    .map(|v| {
                        let key = require(v, "id")?;
                        ensure!(v["id"].as_str() == Some(key), "旧版标识含首尾空格");
                        Ok(key.to_owned())
                    })
                    .collect()
            };
            let chats = ids("chats")?;
            let cast = ids("characters")?;
            let worlds = ids("world_books")?;
            let mut filter = |table: &str, columns: &[(&str, &HashSet<String>)]| -> Result<usize> {
                let rows = doc[table].as_array_mut().unwrap();
                let before = rows.len();
                for row in rows.iter() {
                    for &(column, _) in columns {
                        let key = require(row, column)?;
                        ensure!(row[column].as_str() == Some(key), "旧版关联字段含首尾空格");
                    }
                }
                rows.retain(|row| {
                    columns
                        .iter()
                        .all(|&(column, owner)| owner.contains(field(row, column)))
                });
                Ok(before - rows.len())
            };
            let chat = ("chat_id", &chats);
            let actor = ("character_id", &cast);
            let book = ("world_book_id", &worlds);
            detached.messages = filter("messages", &[chat])?;
            detached.states = filter("story_states", &[chat])?;
            detached.entries = filter("world_book_entries", &[book])?;
            detached.links = filter("chat_characters", &[chat, actor])?
                + filter("chat_world_books", &[chat, book])?
                + filter("character_world_books", &[actor, book])?;
        }
        let mut archive = Archive::from_tables(doc)?;
        if detached.links > 0 {
            for room in &mut archive.library.chats {
                let member = |id: &String| room.character_ids.contains(id);
                let group = &mut room.group_chat_control;
                group.queued_character_ids.retain(member);
                group.disabled_character_ids.retain(member);
                group
                    .depth_prompts_by_character_id
                    .retain(|id, _| member(id));
                room.visual
                    .sprite_asset_ids_by_character_id
                    .retain(|id, _| member(id));
            }
        }
        Ok(Self { archive, detached })
    }
}
