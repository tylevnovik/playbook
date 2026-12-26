//! Counterpart of test/interop/native_exchange.dart. Only accepts that script's
//! synthetic fixture, and writes to a newly created directory inside it.
use anyhow::{Context as _, Result, ensure};
use playbook_core::*;
use std::{fs, path::PathBuf};

fn main() -> Result<()> {
    let dir = PathBuf::from(
        std::env::args_os()
            .nth(1)
            .context("Run test/interop/native_exchange.dart")?,
    );
    let src = |name: &str| fs::read(dir.join(name));
    let archive = Archive::import(&src("full.json")?)?;
    let l = &archive.library;
    let chat = l.chat("room").context("missing chat")?;
    let thread = &archive.threads["room"];
    ensure!(chat.title == "第三十封信" && chat.character_ids.len() == 2);
    ensure!(
        chat.world_book_ids == ["harbor"]
            && chat.group_chat_control.queued_character_ids == ["night", "day"]
    );
    ensure!(thread.messages.len() == 3 && thread.last().unwrap().content == "向左 🌊");
    ensure!(thread.states.len() == 1 && thread.states[0].content == "逆流");
    ensure!(l.character("night").unwrap().world_book_ids == ["harbor"]);
    ensure!(l.entry("tide").unwrap().keywords == ["潮汐"]);
    let profile = l.settings.profile(None);
    ensure!(profile.id == "test-profile" && profile.api_key == "synthetic-never-send");
    ensure!(profile.params.temperature == Some(0.31) && profile.params.top_k == Some(23));
    ensure!(l.settings.persona(None).name == "阿岚");

    let prefs = Snapshot::import(&src("settings.json")?)?;
    ensure!(prefs.settings == l.settings);
    let mut db_copy = Archive::legacy_database(&dir.join("clean.db"))?;
    let after = src("after-delete.json")?;
    let expected = Detached {
        messages: 1,
        states: 1,
        links: 2,
        entries: 0,
    };
    for input in [
        ReviewedArchive::backup(&after)?,
        ReviewedArchive::database(&dir.join("playbook.db"))?,
    ] {
        ensure!(
            input.detached == expected,
            "Unexpected old-client residue {:?}",
            input.detached
        );
        let recovered = input.archive;
        ensure!(recovered.library.chats.len() == 1 && recovered.threads.len() == 1);
        ensure!(recovered.threads["room"].messages == thread.messages);
        ensure!(recovered.threads["room"].states == thread.states);
        ensure!(!String::from_utf8(recovered.export()?)?.contains("discarded-turn"));
    }
    prefs.apply(&mut db_copy.library);
    ensure!(db_copy.library.characters == l.characters && db_copy.library.chats == l.chats);
    ensure!(db_copy.threads["room"].messages == thread.messages);
    ensure!(db_copy.threads["room"].states == thread.states);

    for name in ["chat.json", "auto.json", "story.jsonl", "group.json"] {
        let restored =
            ImportedChat::parse(&src(name)?).with_context(|| format!("Reading {name}"))?;
        ensure!(
            restored.chat.character_ids.len() == 2 && restored.chat.world_book_ids == ["harbor"],
            "Broken links in {name}"
        );
        ensure!(
            restored.chat.group_chat_control == chat.group_chat_control,
            "Group settings in {name}"
        );
        if name == "group.json" {
            ensure!(restored.thread.messages.is_empty());
        } else {
            ensure!(
                restored.thread.last().unwrap().content == "向左 🌊",
                "Wrong branch in {name}"
            );
            if name != "story.jsonl" {
                ensure!(restored.thread.messages.len() == 3);
            }
        }
    }

    let out = dir.join("native");
    fs::create_dir(&out)?;
    {
        let mut db = Database::open(&out)?;
        db.replace(&archive, false)?;
    }
    let mut reopened = Database::open(&out)?.load()?;
    ensure!(reopened.library.settings == l.settings);
    let room = reopened.threads.get_mut("room").unwrap();
    let revision = room.edit_content("m2", "向左 🌊 · 修订".into()).unwrap();
    ensure!(revision.content.ends_with("修订"));
    let room = &reopened.threads["room"];
    let lib = &reopened.library;
    let chat = lib.chat("room").unwrap();
    let saved = [
        ("full.json", reopened.export()?),
        ("settings.json", Snapshot::capture(lib).export()?),
        ("chat.json", lib.session_export(chat, room, false)?),
        ("auto.json", lib.session_export(chat, room, true)?),
        ("story.jsonl", lib.jsonl_export(chat, room)?),
        ("group.json", lib.group_export(chat)?),
    ];
    for (name, value) in saved {
        ensure!(
            !std::str::from_utf8(&value)?.contains("synthetic-never-send"),
            "Credentials in {name}"
        );
        fs::write(out.join(name), value)?;
    }
    Ok(())
}
