use playbook_core::*;
use serde_json::{Value, json};

fn utterance(parent: Option<String>, text: &str) -> Message {
    let mut m = Message::new("story", parent, "assistant", text);
    m.speaker = Some("林夜".into());
    m.sender_id = Some("sample-lin".into());
    m
}
fn fixture() -> Archive {
    let mut data = Archive {
        library: sample::library(),
        ..Archive::default()
    };
    let lib = &mut data.library;
    lib.settings.provider_profiles[0].api_key = "private-example-key".into();
    lib.settings.provider_profiles[0].params.temperature = Some(0.4);
    lib.settings.language = "en".into();
    lib.settings.text_size = 19;
    let mut chat = Chat {
        id: "story".into(),
        title: "The harbor".into(),
        summary: "风停了".into(),
        system_override: "记住港口".into(),
        character_ids: lib
            .characters
            .iter()
            .take(2)
            .map(|c| c.id.clone())
            .collect(),
        world_book_ids: vec![lib.worlds[0].id.clone()],
        pinned: true,
        persona_id: Some("default_user".into()),
        created_at: now(),
        updated_at: now(),
        ..Default::default()
    };
    chat.group_chat_control.activation_mode = "order".into();
    chat.group_chat_control.queued_character_ids = chat.character_ids.clone();
    chat.visual.background_asset_id = Some("sky".into());
    lib.chats.push(chat);
    let first = Message::new("story", None, "user", "🌊 where?");
    let mut a = utterance(Some(first.id.clone()), "草稿 1");
    a.is_canon = true;
    let mut b = utterance(Some(first.id.clone()), "草稿 2");
    b.attachments.push(Attachment {
        mime_type: "image/png".into(),
        path: "data:image/png;base64,aGVsbG8=".into(),
    });
    let leaf = b.id.clone();
    let child = utterance(Some(a.id.clone()), "earlier branch");
    let state = StoryState {
        id: id(),
        chat_id: "story".into(),
        content: "厅堂".into(),
        is_active: true,
        ..Default::default()
    };
    data.threads.insert(
        "story".into(),
        Thread::new(vec![first, a, b, child], vec![state], Some(&leaf)),
    );
    data.prepare().unwrap();
    data
}

#[test]
fn v2_backup_compatible_tables_and_native_extensions() {
    let a = fixture();
    let bytes = a.export().unwrap();
    let text = std::str::from_utf8(&bytes).unwrap();
    assert!(!text.contains("private-example-key"));
    let v: Value = serde_json::from_slice(&bytes).unwrap();
    assert_eq!(v["version"], 2);
    assert!(v["preferences"]["provider_profiles"].is_string());
    assert!(v["chats"][0].get("pinned").is_none());
    assert!(v["messages"][0].get("speaker").is_none());
    assert_eq!(v["messages"][1]["is_canon"], 1);
    assert_eq!(v["world_book_entries"][0]["enabled"], 1);
    assert!(v["world_book_entries"][0]["metadata"].is_string());
    let copy = Archive::import(&bytes).unwrap();
    assert_eq!(copy.library.chats, a.library.chats);
    assert_eq!(copy.library.characters, a.library.characters);
    assert_eq!(copy.library.entries, a.library.entries);
    assert_eq!(copy.library.worlds, a.library.worlds);
    assert!(copy.library.settings == a.library.settings.without_keys());
    let t = &copy.threads["story"];
    assert_eq!(t.messages, a.threads["story"].messages);
    assert_eq!(t.states, a.threads["story"].states);
    assert_eq!(t.last().unwrap().content, "草稿 2");
}

#[test]
fn flutter_v7_sqlite_is_read_only_and_accepts_nullable_columns() {
    let temp = tempfile::tempdir().unwrap();
    let file = temp.path().join("playbook.db");
    let db = rusqlite::Connection::open(&file).unwrap();
    db.execute_batch(r#"
        PRAGMA user_version=7;
        CREATE TABLE characters(id TEXT PRIMARY KEY,name TEXT,description TEXT,greeting TEXT,example_messages TEXT,system_prompt TEXT,tags TEXT,avatar_path TEXT);
        INSERT INTO characters VALUES('c','Lin','role','hi',NULL,NULL,'["tag"]',NULL);
        CREATE TABLE chats(id TEXT PRIMARY KEY,title TEXT,summary TEXT,group_chat_control TEXT);
        INSERT INTO chats VALUES('r',NULL,NULL,'{"activation_mode":"list"}');
        CREATE TABLE chat_characters(chat_id TEXT,character_id TEXT);
        INSERT INTO chat_characters VALUES('r','c');
        CREATE TABLE world_books(id TEXT PRIMARY KEY,name TEXT,description TEXT);
        INSERT INTO world_books VALUES('book','港口',NULL);
        CREATE TABLE character_world_books(character_id TEXT,world_book_id TEXT);
        INSERT INTO character_world_books VALUES('c','book');
        CREATE TABLE world_book_entries(id TEXT PRIMARY KEY,world_book_id TEXT,name TEXT,content TEXT,keywords TEXT,enabled INTEGER,metadata TEXT);
        INSERT INTO world_book_entries VALUES('k','book','key','fact','["harbor"]',1,'{"constant":true}');
        CREATE TABLE messages(id TEXT PRIMARY KEY,chat_id TEXT,parent_id TEXT,role TEXT,content TEXT,attachments TEXT,is_canon INTEGER,sender_id TEXT);
        INSERT INTO messages VALUES('m','r',NULL,'user','hello',NULL,0,NULL);
        INSERT INTO messages VALUES('n','r','m','assistant','hey','[{"path":"old_path.png","mime_type":"image/png"}]',1,'st:Lin');
        CREATE TABLE story_states(id TEXT PRIMARY KEY,chat_id TEXT,category TEXT,target_id TEXT,content TEXT,is_active INTEGER);
        INSERT INTO story_states VALUES('s','r','event',NULL,'Rain',1);
    "#).unwrap();
    drop(db);
    let before = std::fs::read(&file).unwrap();
    let archive = Archive::legacy_database(&file).unwrap();
    assert_eq!(before, std::fs::read(&file).unwrap());
    let c = &archive.library.chats[0];
    assert_eq!(c.character_ids, vec!["c"]);
    assert_eq!(archive.library.linked_worlds(c), vec!["book"]);
    assert_eq!(c.group_chat_control.activation_mode, "list");
    assert!(archive.library.entries[0].enabled);
    let t = &archive.threads["r"];
    assert!(t.states[0].is_active);
    assert_eq!(t.last().unwrap().speaker.as_deref(), Some("Lin"));
    assert!(t.last().unwrap().attachments[0].image_data().is_none());
}

#[test]
fn snapshot_and_legacy_strings() {
    let data = fixture();
    let bytes = Snapshot::capture(&data.library).export().unwrap();
    assert!(
        !std::str::from_utf8(&bytes)
            .unwrap()
            .contains("private-example-key")
    );
    let snap = Snapshot::import(&bytes).unwrap();
    assert!(snap.settings == data.library.settings.without_keys());
    assert_eq!(
        snap.visuals["story"].background_asset_id.as_deref(),
        Some("sky")
    );
    let doc = json!({"type":"playbook_settings_snapshot","version":1,"preferences":{
        "username":"Writer","user_description":"historian","default_provider":"deepseek","deepseek_model":"favorite",
        "chat_visual_settings":"{\"story\":\"asset\"}","quick_replies":"[{\"id\":\"q\",\"title\":\"Go\",\"content\":\"ok\"}]"
    }});
    let snap = Snapshot::import(doc.to_string().as_bytes()).unwrap();
    assert_eq!(snap.settings.profile(None).model, "favorite");
    assert_eq!(snap.settings.persona(None).name, "Writer");
    assert_eq!(snap.settings.quick_replies[0].title, "Go");
    assert_eq!(
        snap.visuals["story"].background_asset_id.as_deref(),
        Some("asset")
    );
}

#[test]
fn session_has_all_branches_while_jsonl_has_selected_swipes() {
    let archive = fixture();
    let lib = &archive.library;
    let c = &lib.chats[0];
    let t = &archive.threads["story"];
    for auto in [false, true] {
        let bytes = lib.session_export(c, t, auto).unwrap();
        assert!(
            !std::str::from_utf8(&bytes)
                .unwrap()
                .contains("private-example-key")
        );
        let copy = ImportedChat::parse(&bytes).unwrap();
        assert_ne!(copy.chat.id, c.id);
        assert_eq!(copy.thread.messages.len(), 4);
        assert!(
            copy.thread
                .messages
                .iter()
                .all(|m| t.message(&m.id).is_none())
        );
        assert_eq!(copy.thread.last().unwrap().content, "草稿 2");
        assert_eq!(copy.thread.states[0].chat_id, copy.chat.id);
        assert_eq!(copy.thread.siblings(copy.thread.last().unwrap()).len(), 2);
        let mut fresh = Library::default();
        let (chat, t) = copy.attach(&mut fresh);
        assert_eq!(fresh.characters.len(), 2);
        assert_eq!(
            chat.character_ids[0],
            *t.last().unwrap().sender_id.as_ref().unwrap()
        );
    }
    let lines = lib.jsonl_export(c, t).unwrap();
    let copy = ImportedChat::parse(&lines).unwrap();
    assert_eq!(copy.thread.messages.len(), 3);
    assert_eq!(copy.thread.active().count(), 2);
    assert_eq!(copy.thread.last().unwrap().content, "草稿 2");
    assert_eq!(
        copy.thread.last().unwrap().attachments,
        t.last().unwrap().attachments
    );
    let group = ImportedChat::parse(&lib.group_export(c).unwrap()).unwrap();
    assert_eq!(group.chat.group_chat_control, c.group_chat_control);
    assert!(group.thread.messages.is_empty());
}

#[test]
fn rejects_nonbackups_orphans_and_cycles() {
    for text in [
        r#"{}"#,
        r#"{"version":2}"#,
        r#"{"type":"playbook_settings_snapshot","version":1,"preferences":{}}"#,
        "not json",
    ] {
        assert!(Archive::import(text.as_bytes()).is_err());
        assert!(ImportedChat::parse(text.as_bytes()).is_err());
        assert!(CardFile::parse(text.as_bytes()).is_err());
        assert!(WorldFile::parse(text.as_bytes()).is_err());
    }
    let v = fixture();
    let mut doc: Value = serde_json::from_slice(&v.export().unwrap()).unwrap();
    doc["messages"][0]["parent_id"] = doc["messages"][1]["id"].clone();
    assert!(Archive::import(doc.to_string().as_bytes()).is_err());
    doc["messages"][0]["parent_id"] = json!("missing");
    assert!(Archive::import(doc.to_string().as_bytes()).is_err());
}

fn test_png() -> Vec<u8> {
    let mut data = vec![];
    {
        let mut encoder = png::Encoder::new(&mut data, 1, 1);
        encoder.set_color(png::ColorType::Rgba);
        encoder.set_depth(png::BitDepth::Eight);
        let mut w = encoder.write_header().unwrap();
        w.write_image_data(&[3, 111, 98, 255]).unwrap();
    }
    data
}

#[test]
fn png_json_and_embedded_lore_do_not_grow_recursively() {
    let v = json!({"spec":"chara_card_v2","data":{"name":"Tester","description":"Lives at sea","personality":"Quiet",
        "scenario":"Storm","first_mes":"hello","tags":["一","二"],"extensions":{"vendor":{"field":17}},
        "character_book":{"entries":[{"keys":["wave"],"content":"a small wave","name":"sea"}]}}});
    let src = CardFile::parse(v.to_string().as_bytes()).unwrap();
    assert_eq!(src.book.unwrap().entries[0].name, "sea");
    let mut c = src.character;
    let png = c.export_png(&test_png()).unwrap();
    let mut damaged = png.clone();
    damaged[52] ^= 1;
    assert!(CardFile::parse(&damaged).is_err());
    for _ in 0..5 {
        let data = c.export_png(&png).unwrap();
        assert!(data.len() <= png.len() + 256);
        c = CardFile::parse(&data).unwrap().character;
        c.world_book_ids.clear();
        assert_eq!(c.description.matches("Quiet").count(), 1);
        assert_eq!(c.greeting, "hello");
        assert!(
            c.avatar_path
                .as_deref()
                .unwrap()
                .starts_with("data:image/png;base64,")
        );
    }
    let doc: Value = serde_json::from_slice(&c.export_json().unwrap()).unwrap();
    assert_eq!(doc["data"]["extensions"]["vendor"]["field"], 17);
    assert_eq!(doc["data"]["description"], "Lives at sea");
}

#[test]
fn world_metadata_and_prompt_presets_roundtrip() {
    let doc = json!({"name":"Coast","entries":{"3":{
        "key":["tide"],"keysecondary":["sea"],"content":"high tide","comment":"Tide",
        "order":15,"selective":true,"sticky":5,"delay":1,"depth":9,"position":1,
        "extensions":{"vendor":"unrelated"},"probability":99,"useProbability":true
    }}});
    let mut book = WorldFile::parse(doc.to_string().as_bytes()).unwrap();
    for _ in 0..3 {
        let e = &book.entries[0];
        assert_eq!(e.priority, 15);
        assert!(e.after() && e.flag(&["selective"], false));
        assert_eq!(e.number(&["scan_depth"], 0), 9);
        assert_eq!(e.metadata["raw"]["extensions"]["vendor"], "unrelated");
        book = WorldFile::parse(&book.export().unwrap()).unwrap();
    }
    let p = PromptPreset::import(br#"{"name":"Quick","contextTemplate":"{user}","stop":["END"]}"#)
        .unwrap();
    let copy = PromptPreset::import(&p.export().unwrap()).unwrap();
    assert_ne!(p.id, copy.id);
    assert_eq!(copy.context_template, "{user}");
    assert_eq!(copy.stop_strings, vec!["END"]);
    assert!(!copy.is_built_in);
}

#[test]
fn flutter_windows_shared_preferences_and_nested_strings_are_recognized() {
    let raw = json!({
        "flutter.theme_mode":"dark","flutter.language":"zh","flutter.default_provider_profile_id":"m",
        "flutter.provider_profiles":json!([{
            "id":"m","name":"Test","provider_type":"openai","api_key":"synthetic-secret","base_url":"https://example.invalid/v1","model":"proto",
            "context_window":4096,"max_tokens":1000,"temperature":0.67,"logit_bias":null,
            "tool_choice":null,"is_built_in":false
        }]).to_string(),
        "flutter.personas":json!([{"id":"p","name":"流萤","avatar_path":null}]).to_string(),
        "flutter.default_persona_id":"p",
        "flutter.media_assets":json!([{"id":"a","type":"background","title":"背景","data_uri":"data:image/png;base64,aGVsbG8="}]).to_string(),
        "flutter.chat_visual_settings":json!([{"chat_id":"story","background_asset_id":"a","sprite_asset_ids_by_character_id":{}}]).to_string()
    });
    let prefs = Snapshot::import(&serde_json::to_vec(&raw).unwrap()).unwrap();
    assert_eq!(prefs.settings.theme_mode, "dark");
    assert_eq!(prefs.settings.profile(None).model, "proto");
    assert_eq!(prefs.settings.profile(None).params.temperature, Some(0.67));
    assert_eq!(prefs.settings.persona(None).name, "流萤");
    assert_eq!(
        prefs.visuals["story"].background_asset_id.as_deref(),
        Some("a")
    );
    assert!(
        !String::from_utf8(prefs.export().unwrap())
            .unwrap()
            .contains("synthetic-secret")
    );
    for invalid in [
        r#"{"flutter.language":"en"}"#,
        r#"{"flutter.personas":"[]","personas":[]}"#,
        r#"{"flutter.personas":"not-json"}"#,
    ] {
        assert!(Snapshot::import(invalid.as_bytes()).is_err());
    }
}

#[test]
fn png_card_metadata_supports_ztxt_itxt_and_prefers_v3() {
    use base64::{Engine as _, engine::general_purpose::STANDARD};
    for v3 in [false, true] {
        let mut bytes = vec![];
        {
            let mut e = png::Encoder::new(&mut bytes, 1, 1);
            e.set_color(png::ColorType::Rgba);
            e.set_depth(png::BitDepth::Eight);
            let old = json!({"name":"旧卡","first_mes":"潮起"}).to_string();
            e.add_ztxt_chunk("chara".into(), STANDARD.encode(old))
                .unwrap();
            if v3 {
                let new = json!({"spec":"chara_card_v3","data":{
                    "name":"新卡","first_mes":"潮落","extensions":{"custom":"保留"}
                }})
                .to_string();
                e.add_itxt_chunk("ccv3".into(), new).unwrap();
            }
            let mut w = e.write_header().unwrap();
            w.write_image_data(&[22, 61, 104, 255]).unwrap();
            w.finish().unwrap();
        }
        let mut c = CardFile::parse(&bytes).unwrap().character;
        assert_eq!(c.name, if v3 { "新卡" } else { "旧卡" });
        c.name = "重写".into();
        let clean = c.export_png(&bytes).unwrap();
        let again = CardFile::parse(&clean).unwrap().character;
        assert_eq!(again.name, "重写");
        if v3 {
            assert_eq!(again.card.unwrap()["extensions"]["custom"], "保留");
        }
        for n in [8, 15, 33, bytes.len() - 1] {
            assert!(CardFile::parse(&bytes[..n]).is_err());
        }
    }
}

#[test]
fn wrong_file_shapes_are_rejected_without_panicking() {
    for bytes in [
        b"".as_slice(), b"null", b"42", b"false", br#""data""#, b"{}", b"[]",
        b"[{}]", b"\xef\xbb\xbf[]", b"\xff\xfe", b"\x89PNG\r\n\x1a\n",
        br#"{"messages":[1],"characters":[false],"chats":[],"version":2}"#,
        br#"{"entries":[null],"character_book":2}"#,
        br#"{"type":"playbook_settings_snapshot","version":1,"preferences":{"provider_profiles":"[null]"}}"#,
        br#"{"type":"playbook_chat_session","version":1,"chat":{},"messages":[[1]]}"#,
        br#"{"data":{"extensions":3,"name":"no description"}}"#,
        br#"{"entries":"bad","preset":{"context_template":1}}"#,
    ] {
        assert!(Archive::import(bytes).is_err(), "archive {bytes:?}");
        assert!(ImportedChat::parse(bytes).is_err(), "chat {bytes:?}");
        assert!(WorldFile::parse(bytes).is_err(), "world {bytes:?}");
        assert!(PromptPreset::import(bytes).is_err(), "preset {bytes:?}");
        assert!(Snapshot::import(bytes).is_err(), "settings {bytes:?}");
        assert!(CardFile::parse(bytes).is_err(), "card {bytes:?}");
    }
}

#[test]
fn legacy_opening_branch_uses_the_first_chronological_reply_unless_pinned() {
    let a = fixture();
    let mut backup: Value = serde_json::from_slice(&a.export().unwrap()).unwrap();
    backup.as_object_mut().unwrap().remove("native");
    let mut session: Value = serde_json::from_slice(
        &a.library
            .session_export(&a.library.chats[0], &a.threads["story"], false)
            .unwrap(),
    )
    .unwrap();
    session.as_object_mut().unwrap().remove("selected");
    for (is_session, mut doc) in [(false, backup), (true, session)] {
        // A canonical, later child takes precedence. With no canon, the
        // earlier of the two siblings wins even in an unordered input file.
        doc["messages"][1]["created_at"] = json!("2026-02-03T12:00:00.000");
        doc["messages"][2]["created_at"] = json!("2026-02-03T09:00:00.000");
        for (pinned, last) in [(true, "earlier branch"), (false, "草稿 2")] {
            doc["messages"][1]["is_canon"] = json!(pinned);
            let encoded = serde_json::to_vec(&doc).unwrap();
            let t = if is_session {
                ImportedChat::parse(&encoded).unwrap().thread
            } else {
                Archive::import(&encoded)
                    .unwrap()
                    .threads
                    .remove("story")
                    .unwrap()
            };
            assert_eq!(t.last().unwrap().content, last);
            assert_eq!(t.messages.len(), 4);
            assert_eq!(t.messages[1].is_canon, pinned);
            assert!(!t.messages[2].is_canon);
        }
    }
}

#[test]
fn review_counts_only_unowned_legacy_rows_and_keeps_active_history() {
    let source = fixture();
    let mut doc: Value = serde_json::from_slice(&source.export().unwrap()).unwrap();
    let removed = doc["characters"].as_array_mut().unwrap().remove(1)["id"].clone();
    let world = doc["world_books"].as_array_mut().unwrap().remove(1)["id"].clone();
    let count = source
        .library
        .entries
        .iter()
        .filter(|e| e.world_book_id == world)
        .count();
    doc["messages"].as_array_mut().unwrap().push(json!({
        "id":"discarded","chat_id":"missing","role":"user","content":"not in the archive"
    }));
    doc["story_states"].as_array_mut().unwrap().push(json!({
        "id":"discarded-note","chat_id":"missing","category":"event","content":"private"
    }));
    doc["chat_world_books"]
        .as_array_mut()
        .unwrap()
        .push(json!({"chat_id":"missing","world_book_id":world}));
    let mut expected_links = 2;
    expected_links += doc["character_world_books"]
        .as_array()
        .unwrap()
        .iter()
        .filter(|row| row["character_id"] == removed || row["world_book_id"] == world)
        .count();
    // Native backups never go through the legacy review path.
    assert!(ReviewedArchive::backup(&serde_json::to_vec(&doc).unwrap()).is_err());
    doc.as_object_mut().unwrap().remove("native");
    let bytes = serde_json::to_vec(&doc).unwrap();
    assert!(Archive::import(&bytes).is_err());
    let result = ReviewedArchive::backup(&bytes).unwrap();
    assert_eq!(
        result.detached,
        Detached {
            messages: 1,
            states: 1,
            entries: count,
            links: expected_links
        }
    );
    let saved = &result.archive;
    assert_eq!(saved.threads["story"].messages.len(), 4);
    assert_eq!(saved.threads["story"].states.len(), 1);
    let c = &saved.library.chats[0];
    assert_eq!(c.character_ids, ["sample-lin"]);
    assert_eq!(c.group_chat_control.queued_character_ids, c.character_ids);
    let exported = saved.export().unwrap();
    assert!(
        !std::str::from_utf8(&exported)
            .unwrap()
            .contains("discarded")
    );
    assert_eq!(
        ReviewedArchive::backup(&exported).unwrap().detached,
        Detached::default()
    );

    // With a missing parent inside a live chat it would be unsafe to guess.
    doc["messages"][1]["parent_id"] = json!("discarded");
    assert!(ReviewedArchive::backup(&serde_json::to_vec(&doc).unwrap()).is_err());
    doc["messages"][1]["parent_id"] = Value::Null;
    doc["messages"][4]["chat_id"] = Value::Null;
    assert!(ReviewedArchive::backup(&serde_json::to_vec(&doc).unwrap()).is_err());
    doc["messages"][4]["chat_id"] = json!("missing");
    doc.as_object_mut().unwrap().remove("world_books");
    assert!(ReviewedArchive::backup(&serde_json::to_vec(&doc).unwrap()).is_err());
}
