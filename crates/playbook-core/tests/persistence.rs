use playbook_core::*;
use std::{fs, path::Path};

fn fixture() -> Archive {
    let mut archive = Archive {
        library: sample::library(),
        ..Archive::default()
    };
    let chat = Chat {
        id: id(),
        title: "试写 · 風".into(),
        character_ids: vec![archive.library.characters[0].id.clone()],
        created_at: now(),
        updated_at: now(),
        ..Chat::default()
    };
    let first = Message::new(&chat.id, None, "user", "夜色已深");
    let mut original = Message::new(&chat.id, Some(first.id.clone()), "assistant", "旧稿");
    original.is_canon = true;
    let variant = Message::new(&chat.id, Some(first.id.clone()), "assistant", "另一个方向");
    let leaf = variant.id.clone();
    let state = StoryState {
        id: id(),
        chat_id: chat.id.clone(),
        category: "location".into(),
        content: "钟楼".into(),
        is_active: true,
        ..StoryState::default()
    };
    archive.threads.insert(
        chat.id.clone(),
        Thread::new(vec![first, original, variant], vec![state], Some(&leaf)),
    );
    archive.library.chats.push(chat);
    archive.prepare().unwrap();
    archive
}
fn fresh(dir: &Path) -> (Database, Archive) {
    let mut db = Database::open(dir).unwrap();
    assert_eq!(db.load().unwrap().library.characters.len(), 3);
    let archive = fixture();
    db.replace(&archive, false).unwrap();
    (db, archive)
}

#[test]
fn write_drain_reopen_and_resume_branch() {
    let temp = tempfile::tempdir().unwrap();
    let (db, data) = fresh(temp.path());
    assert!(
        Database::open(temp.path()).is_err(),
        "two writers acquired the same lease"
    );
    let chat = &data.library.chats[0];
    let mut thread = data.threads[&chat.id].clone();
    let (writer, errors) = Writer::start(db).unwrap();
    for i in 0..150 {
        let m = Message::new(
            &chat.id,
            Some(thread.last().unwrap().id.clone()),
            "user",
            format!("line {i}"),
        );
        thread.push(m.clone(), true);
        let mut update = RoomUpdate::new(chat, &thread, Delta::Upsert(vec![m]));
        update.auto_backup = i == 149;
        writer.save(Change::Room(Box::new(update))).unwrap();
    }
    drop(writer);
    assert!(errors.is_empty());
    let mut db = Database::open(temp.path()).unwrap();
    let archive = db.load().unwrap();
    let t = &archive.threads[&chat.id];
    assert_eq!(t.messages.len(), 153);
    assert_eq!(t.path.len(), 152);
    assert_eq!(t.states, thread.states);
    assert_eq!(t.active().nth(1).unwrap().content, "另一个方向");
    assert_eq!(t.last().unwrap().content, "line 149");
    let backup = temp
        .path()
        .join(format!("backups/sessions/chat-{}.json", chat.id));
    let doc: serde_json::Value = serde_json::from_slice(&fs::read(backup).unwrap()).unwrap();
    assert_eq!(doc["messages"].as_array().unwrap().len(), 153);
    assert_eq!(doc["selected"], t.last().unwrap().id);
}

#[test]
fn unknown_file_and_newer_schema_are_never_overwritten() {
    let temp = tempfile::tempdir().unwrap();
    let path = temp.path().join(DATABASE);
    fs::write(&path, b"not a database").unwrap();
    assert!(Database::open(temp.path()).is_err());
    assert_eq!(fs::read(&path).unwrap(), b"not a database");
    let temp = tempfile::tempdir().unwrap();
    drop(fresh(temp.path()));
    let db = rusqlite::Connection::open(temp.path().join(DATABASE)).unwrap();
    db.pragma_update(None, "user_version", 800).unwrap();
    drop(db);
    assert!(Database::open(temp.path()).is_err());
}

#[test]
fn invalid_graphs_abort_restore_and_recovery_is_readable() {
    let temp = tempfile::tempdir().unwrap();
    let (mut db, mut data) = fresh(temp.path());
    let chat = &data.library.chats[0];
    let t = data.threads.get_mut(&chat.id).unwrap();
    t.messages[0].parent_id = Some(t.messages[1].id.clone());
    assert!(db.replace(&data, true).is_err());
    assert_eq!(db.load().unwrap().threads[&chat.id].messages.len(), 3);
    let recovery = db.checkpoint().unwrap();
    db.replace(&Archive::default(), true).unwrap();
    assert!(db.load().unwrap().library.characters.is_empty());
    assert_eq!(
        Database::read_backup(&recovery).unwrap().threads[&chat.id]
            .states
            .len(),
        1
    );
    assert_eq!(
        fs::read_dir(temp.path().join("backups")).unwrap().count(),
        2
    );
}

#[test]
fn failed_batch_is_atomic_and_resync_recovers() {
    let temp = tempfile::tempdir().unwrap();
    let (db, data) = fresh(temp.path());
    let chat = &data.library.chats[0];
    let mut bad = chat.clone();
    bad.title = "uncommitted".into();
    let m = Message::new("wrong-id", None, "user", "x");
    let update = RoomUpdate::new(&bad, &data.threads[&chat.id], Delta::Replace(vec![m]));
    let (writer, errors) = Writer::start(db).unwrap();
    writer.save(Change::Room(Box::new(update))).unwrap();
    assert!(writer.flush().is_err());
    assert!(errors.try_recv().is_ok());
    let prior = Database::read_backup(&temp.path().join(DATABASE)).unwrap();
    assert_eq!(prior.library.chats[0].title, chat.title);
    assert_eq!(prior.threads[&chat.id].messages.len(), 3);
    writer.replace(data, false).unwrap();
    writer.flush().unwrap();
}

#[cfg(windows)]
#[test]
fn dpapi_roundtrip_and_no_plaintext_in_db_or_wal() {
    let temp = tempfile::tempdir().unwrap();
    let (mut db, mut data) = fresh(temp.path());
    let secret = format!("test-not-real-{}", id());
    data.library.settings.provider_profiles[0].api_key = secret.clone();
    db.commit(Change::Preferences(Box::new(data.library.settings.clone())))
        .unwrap();
    assert_eq!(
        db.load().unwrap().library.settings.profile(None).api_key,
        secret
    );
    let scan = |path: &Path| {
        let bytes = fs::read(path).unwrap();
        assert!(
            !bytes
                .windows(secret.len())
                .any(|chunk| chunk == secret.as_bytes()),
            "secret leaked into {}",
            path.display()
        );
    };
    for item in fs::read_dir(temp.path()).unwrap().flatten() {
        if item.path().is_file() && !item.path().ends_with("playbook.lock") {
            scan(&item.path())
        }
    }
    let checkpoint = db.checkpoint().unwrap();
    scan(&checkpoint);
    drop(db);
    let mut db = Database::open(temp.path()).unwrap();
    assert_eq!(
        db.load().unwrap().library.settings.profile(None).api_key,
        secret
    );
    let mut clean = data.library.settings.without_keys();
    clean.provider_profiles[0].base_url = "https://example.invalid".into();
    clean.retain_matching_keys(&data.library.settings);
    assert!(clean.profile(None).api_key.is_empty());
}

#[test]
fn unreadable_backup_destination_does_not_block_sqlite() {
    let temp = tempfile::tempdir().unwrap();
    let (db, data) = fresh(temp.path());
    let chat = &data.library.chats[0];
    let mut thread = data.threads[&chat.id].clone();
    let (writer, events) = Writer::start(db).unwrap();
    let blocker = temp.path().join("backups");
    fs::write(&blocker, "simulated path conflict").unwrap();
    for (i, auto) in [true, false, true].into_iter().enumerate() {
        let line = Message::new(
            &chat.id,
            Some(thread.last().unwrap().id.clone()),
            "user",
            format!("saved-{i}"),
        );
        thread.push(line.clone(), true);
        let mut update = RoomUpdate::new(chat, &thread, Delta::Upsert(vec![line]));
        update.auto_backup = auto;
        writer.save(Change::Room(Box::new(update))).unwrap();
        writer.flush().unwrap();
        match i {
            0 => assert!(matches!(
                events.try_recv(),
                Ok(StorageEvent::BackupFailed(_))
            )),
            1 => {
                assert!(events.is_empty());
                fs::remove_file(&blocker).unwrap()
            }
            _ => assert!(matches!(
                events.try_recv(),
                Ok(StorageEvent::BackupRecovered)
            )),
        }
    }
    drop(writer);
    let db = Database::read_backup(&temp.path().join(DATABASE)).unwrap();
    assert_eq!(db.threads[&chat.id].messages.len(), 6);
    let doc: serde_json::Value = serde_json::from_slice(
        &fs::read(blocker.join(format!("sessions/chat-{}.json", chat.id))).unwrap(),
    )
    .unwrap();
    assert_eq!(doc["messages"][5]["content"], "saved-2");
}
#[test]
fn failed_session_import_rolls_back_its_catalog_as_well() {
    let temp = tempfile::tempdir().unwrap();
    let (mut db, mut data) = fresh(temp.path());
    let old = data.library.characters[0].name.clone();
    data.library.characters[0].name = "uncommitted".into();
    let next = Chat {
        id: id(),
        title: "Imported".into(),
        ..Default::default()
    };
    data.library.chats.push(next.clone());
    let m = Message::new("wrong-room", None, "user", "should not commit");
    let update = RoomUpdate::new(&next, &Thread::default(), Delta::Replace(vec![m]));
    assert!(
        db.commit(Change::Import(Box::new(data.library), Box::new(update)))
            .is_err()
    );
    let a = db.load().unwrap();
    assert_eq!(a.library.chats.len(), 1);
    assert_eq!(a.library.characters[0].name, old);
}

#[test]
fn v1_inline_media_upgrades_and_theme_changes_do_not_rewrite_the_image() {
    let temp = tempfile::tempdir().unwrap();
    let (db, mut data) = fresh(temp.path());
    let path = temp.path().join(DATABASE);
    drop(db);
    let uri = "data:image/png;base64,".to_string() + &"YQ==".repeat(4096);
    let image = Media {
        id: "picture".into(),
        title: "Photo".into(),
        kind: "gallery".into(),
        data_uri: uri.clone().into(),
        ..Default::default()
    };
    data.library.settings.media_assets.push(image);
    let old = rusqlite::Connection::open(&path).unwrap();
    old.execute_batch("DROP TABLE media_data; DROP TABLE local_drafts; PRAGMA user_version=1")
        .unwrap();
    old.execute(
        "UPDATE preferences SET doc=?1",
        [serde_json::to_vec(&data.library.settings).unwrap()],
    )
    .unwrap();
    drop(old);
    assert_eq!(
        Database::read_backup(&path)
            .unwrap()
            .library
            .settings
            .media_assets[0]
            .data_uri
            .as_ref(),
        uri
    );
    let mut db = Database::open(temp.path()).unwrap();
    let mut settings = db.load().unwrap().library.settings;
    assert_eq!(settings.media_assets[0].data_uri.as_ref(), uri);
    let raw = rusqlite::Connection::open(&path).unwrap();
    let blob: Vec<u8> = raw
        .query_row("SELECT doc FROM preferences", [], |r| r.get(0))
        .unwrap();
    assert!(!String::from_utf8(blob).unwrap().contains("data:image"));
    raw.execute_batch("CREATE TRIGGER readonly_media BEFORE INSERT ON media_data BEGIN SELECT RAISE(ABORT,'unexpected media write'); END;").unwrap();
    settings.theme_mode = "dark".into();
    db.commit(Change::Preferences(Box::new(settings.clone())))
        .unwrap();
    settings.media_assets[0].data_uri = "new".into();
    assert!(
        db.commit(Change::Preferences(Box::new(settings.clone())))
            .is_err()
    );
    raw.execute_batch("DROP TRIGGER readonly_media;").unwrap();
    db.commit(Change::Preferences(Box::new(settings.clone())))
        .unwrap();
    assert_eq!(
        db.load().unwrap().library.settings.media_assets[0]
            .data_uri
            .as_ref(),
        "new"
    );
    settings.media_assets.clear();
    db.commit(Change::Preferences(Box::new(settings))).unwrap();
    assert_eq!(
        raw.query_row("SELECT COUNT(*) FROM media_data", [], |r| r
            .get::<_, i64>(0))
            .unwrap(),
        0
    );
}

#[test]
fn drafts_are_local_and_sending_is_atomic() {
    let temp = tempfile::tempdir().unwrap();
    let (mut db, data) = fresh(temp.path());
    let chat = &data.library.chats[0];
    let key = chat.id.clone();
    let draft = Draft {
        sender: "dm".into(),
        text: "unsent-林 🌊".into(),
        files: vec![Attachment {
            path: "ZGF0YQ==".into(),
            mime_type: "image/png".into(),
        }],
    };
    db.commit(Change::Draft(key.clone(), draft.clone()))
        .unwrap();
    let before = db.checkpoint().unwrap();
    drop(db);
    let mut db = Database::open(temp.path()).unwrap();
    let loaded = db.load().unwrap();
    let thread = &loaded.threads[&key];
    assert_eq!(thread.draft, draft);
    assert!(
        !String::from_utf8(loaded.export().unwrap())
            .unwrap()
            .contains("unsent-")
    );
    assert!(
        !String::from_utf8(loaded.library.session_export(chat, thread, true).unwrap())
            .unwrap()
            .contains("unsent-")
    );
    let mut bad = RoomUpdate::new(
        chat,
        thread,
        Delta::Upsert(vec![Message::new("wrong", None, "user", "invalid")]),
    );
    bad.consume_draft = true;
    assert!(db.commit(Change::Room(Box::new(bad))).is_err());
    assert_eq!(db.load().unwrap().threads[&key].draft, draft);
    let mut t = thread.clone();
    let message = loaded
        .library
        .user_turn(chat, &t, &draft.text, &draft.sender, draft.files.clone())
        .unwrap();
    t.push(message.clone(), true);
    let mut good = RoomUpdate::new(chat, &t, Delta::Upsert(vec![message]));
    good.consume_draft = true;
    db.commit(Change::Room(Box::new(good))).unwrap();
    let saved = db.load().unwrap();
    assert!(saved.threads[&key].draft.is_empty());
    assert_eq!(saved.threads[&key].last().unwrap().content, draft.text);
    let old = Database::read_backup(&before).unwrap();
    assert_eq!(old.threads[&key].draft, draft);
    db.replace(&old, false).unwrap();
    assert_eq!(db.load().unwrap().threads[&key].draft, draft);
    db.commit(Change::Library(Box::new(sample::library())))
        .unwrap();
    assert!(db.load().unwrap().threads.is_empty());
}

#[test]
fn message_edits_and_branch_changes_only_touch_affected_rows() {
    let temp = tempfile::tempdir().unwrap();
    let (mut db, mut data) = fresh(temp.path());
    let chat = &data.library.chats[0];
    let t = data.threads.get_mut(&chat.id).unwrap();
    let branch = t.last().unwrap().id.clone();
    let root = t.messages[0].id.clone();
    let alternative = t.messages[1].id.clone();
    let raw = rusqlite::Connection::open(temp.path().join(DATABASE)).unwrap();
    raw.execute_batch("CREATE TABLE changed(id TEXT);
        CREATE TRIGGER edits AFTER UPDATE ON messages BEGIN INSERT INTO changed VALUES(new.id); END;
        CREATE TRIGGER removals AFTER DELETE ON messages BEGIN INSERT INTO changed VALUES(old.id); END;").unwrap();
    let save = |db: &mut Database, thread: &Thread, rows| {
        db.commit(Change::Room(Box::new(RoomUpdate::new(chat, thread, rows))))
    };
    let edit = t.edit_content(&branch, "修订 🌊".into()).unwrap();
    save(&mut db, t, Delta::Upsert(vec![edit])).unwrap();
    let changed = t.toggle_canonical(&branch);
    assert_eq!(changed.len(), 2);
    save(&mut db, t, Delta::Upsert(changed)).unwrap();
    assert!(
        save(&mut db, t, Delta::Remove(vec![branch.clone()])).is_err(),
        "selected tip removed without a replacement"
    );
    assert!(
        save(
            &mut db,
            t,
            Delta::Remove(vec![alternative.clone(), "unknown".into()])
        )
        .is_err(),
        "partial removal committed"
    );
    save(&mut db, t, Delta::Remove(vec![alternative.clone()])).unwrap();
    let a = db.load().unwrap();
    let t = &a.threads[&chat.id];
    assert_eq!(t.messages.len(), 2);
    assert_eq!(t.last().unwrap().content, "修订 🌊");
    assert!(t.last().unwrap().is_canon);
    assert!(t.message(&alternative).is_none());
    assert_eq!(
        raw.query_row("SELECT COUNT(*) FROM changed WHERE id=?1", [root], |row| {
            row.get::<_, i64>(0)
        })
        .unwrap(),
        0
    );
    assert_eq!(
        raw.query_row("SELECT COUNT(*) FROM changed", [], |row| row
            .get::<_, i64>(0))
            .unwrap(),
        4
    );
}

#[test]
fn changing_personas_keeps_a_local_draft_but_clears_a_removed_speaker() {
    let mut archive = fixture();
    let chat = archive.library.chats[0].id.clone();
    let mut person = archive.library.settings.personas[0].clone();
    person.id = "writer".into();
    archive.library.settings.personas.push(person);
    let original = Draft {
        text: "本地草稿".into(),
        sender: "persona:writer".into(),
        files: vec![Attachment {
            path: "aGVsbG8=".into(),
            mime_type: "image/png".into(),
        }],
    };
    archive.threads.get_mut(&chat).unwrap().draft = original.clone();
    archive.prepare().unwrap();
    assert_eq!(archive.threads[&chat].draft, original);
    let temp = tempfile::tempdir().unwrap();
    let mut db = Database::open(temp.path()).unwrap();
    db.replace(&archive, false).unwrap();
    let settings = Snapshot::capture(&sample::library());
    settings.apply(&mut archive.library);
    archive.prepare().unwrap();
    let mut expected = original;
    expected.sender.clear();
    assert_eq!(archive.threads[&chat].draft, expected);
    db.commit(Change::Library(Box::new(archive.library)))
        .unwrap();
    assert_eq!(db.load().unwrap().threads[&chat].draft, expected);
}
