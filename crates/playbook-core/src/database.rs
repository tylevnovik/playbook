//! A single writer owns the WAL. Message appends touch only the updated room
//! and its new rows. Neither sibling branches nor media are rewritten.
use super::*;
use anyhow::{Context as _, Result, ensure};
use rusqlite::{Connection, OpenFlags, OptionalExtension as _, Transaction, params};
use serde_json::{from_slice, to_vec};
use std::{
    collections::HashMap,
    fs::{self, File},
    path::{Path, PathBuf},
};

pub const DATABASE: &str = "playbook-native.sqlite3";
const APPLICATION: i32 = 0x50424b31;
const VERSION: i32 = 3;
const DRAFT_SCHEMA: &str = "CREATE TABLE local_drafts(
    room TEXT PRIMARY KEY NOT NULL REFERENCES rooms(id) ON DELETE CASCADE,
    doc BLOB NOT NULL
);";
const MEDIA_SCHEMA: &str =
    "CREATE TABLE media_data(id TEXT PRIMARY KEY NOT NULL,uri TEXT NOT NULL);";
type MediaCache = HashMap<String, std::sync::Weak<str>>;
const SCHEMA: &str = "
CREATE TABLE books (
    slot INTEGER PRIMARY KEY CHECK (slot=1),
    characters BLOB NOT NULL,
    worlds BLOB NOT NULL,
    entries BLOB NOT NULL
);
CREATE TABLE preferences (slot INTEGER PRIMARY KEY CHECK (slot=1), doc BLOB NOT NULL);
CREATE TABLE credentials (profile TEXT PRIMARY KEY, sealed BLOB NOT NULL);
CREATE TABLE rooms (
    id TEXT PRIMARY KEY,
    doc BLOB NOT NULL,
    states BLOB,
    selected TEXT
);
CREATE TABLE messages (
    ordinal INTEGER PRIMARY KEY,
    id TEXT UNIQUE NOT NULL,
    room TEXT NOT NULL REFERENCES rooms(id) ON DELETE CASCADE,
    doc BLOB NOT NULL
);
CREATE INDEX by_room ON messages(room,ordinal);";

pub struct Database {
    conn: Connection,
    home: PathBuf,
    _lease: File,
    media: MediaCache,
}

pub enum Delta {
    Upsert(Vec<Message>),
    Replace(Vec<Message>),
    Remove(Vec<String>),
}
pub struct RoomUpdate {
    pub chat: Chat,
    pub selected: Option<String>,
    pub states: Vec<StoryState>,
    pub messages: Delta,
    pub auto_backup: bool,
    pub consume_draft: bool,
}

impl RoomUpdate {
    pub fn new(chat: &Chat, t: &Thread, messages: Delta) -> Self {
        Self {
            chat: chat.clone(),
            selected: t.last().map(|m| m.id.clone()),
            states: t.states.clone(),
            messages,
            auto_backup: false,
            consume_draft: false,
        }
    }
}

pub enum Change {
    Draft(String, Draft),
    Preferences(Box<Preferences>),
    Library(Box<Library>),
    Room(Box<RoomUpdate>),
    /// New actors, room metadata, states and messages are committed as one unit.
    Import(Box<Library>, Box<RoomUpdate>),
}

pub(crate) fn open_read_only(path: &Path) -> Result<Connection> {
    let conn = Connection::open_with_flags(
        path,
        OpenFlags::SQLITE_OPEN_READ_ONLY | OpenFlags::SQLITE_OPEN_NO_MUTEX,
    )?;
    conn.execute_batch("PRAGMA trusted_schema = OFF; PRAGMA query_only = ON;")?;
    Ok(conn)
}
fn check(conn: &Connection) -> Result<i32> {
    let app = conn.pragma_query_value(None, "application_id", |r| r.get::<_, i32>(0))?;
    let version = conn.pragma_query_value(None, "user_version", |r| r.get::<_, i32>(0))?;
    ensure!(app == APPLICATION, "这不是 Playbook 原生资料库");
    ensure!(
        (1..=VERSION).contains(&version),
        "资料库版本为 {version}，当前应用支持 1 到 {VERSION}。请使用匹配的 Playbook 版本"
    );
    Ok(version)
}

impl Database {
    pub fn open(home: &Path) -> Result<Self> {
        fs::create_dir_all(home)?;
        let lease = File::options()
            .create(true)
            .truncate(false)
            .read(true)
            .write(true)
            .open(home.join("playbook.lock"))?;
        lease
            .try_lock()
            .context("该资料库正由另一个 Playbook 窗口使用，请先关闭它或选择其他数据目录")?;
        let path = home.join(DATABASE);
        let new = !path.exists();
        let mut conn = Connection::open(&path)?;
        conn.execute_batch("PRAGMA trusted_schema=OFF; PRAGMA foreign_keys=ON;")?;
        if new {
            let tx = conn.transaction()?;
            tx.execute_batch(SCHEMA)?;
            tx.execute_batch(MEDIA_SCHEMA)?;
            tx.execute_batch(DRAFT_SCHEMA)?;
            tx.pragma_update(None, "application_id", APPLICATION)?;
            tx.pragma_update(None, "user_version", VERSION)?;
            tx.commit()?;
        }
        let version = check(&conn)?;
        if version == 1 {
            // v1 embeds every image in the preferences row. Move payloads in
            // one transaction, leaving encrypted credentials unchanged.
            let tx = conn.transaction()?;
            tx.execute_batch(MEDIA_SCHEMA)?;
            if let Some(bytes) = tx
                .query_row("SELECT doc FROM preferences WHERE slot=1", [], |r| {
                    r.get::<_, Vec<u8>>(0)
                })
                .optional()?
            {
                let settings: Preferences = from_slice(&bytes)?;
                sync_media(&tx, &settings, &MediaCache::new())?;
                save_options(&tx, &settings)?;
            }
            tx.pragma_update(None, "user_version", 2)?;
            tx.commit()?;
        }
        if version < 3 {
            let tx = conn.transaction()?;
            tx.execute_batch(DRAFT_SCHEMA)?;
            tx.pragma_update(None, "user_version", VERSION)?;
            tx.commit()?;
        }
        conn.execute_batch(
            "PRAGMA journal_mode=WAL; PRAGMA synchronous=FULL; PRAGMA busy_timeout=3000;",
        )?;
        Ok(Self {
            conn,
            home: home.to_owned(),
            _lease: lease,
            media: MediaCache::new(),
        })
    }

    pub fn load(&mut self) -> Result<Archive> {
        let initialized: bool =
            self.conn
                .query_row("SELECT EXISTS(SELECT 1 FROM books)", [], |r| r.get(0))?;
        if !initialized {
            ensure!(
                self.conn.query_row(
                    "SELECT (SELECT COUNT(*) FROM rooms)+(SELECT COUNT(*) FROM preferences)",
                    [],
                    |r| r.get::<_, i64>(0)
                )? == 0,
                "资料库初始化不完整"
            );
            self.replace(
                &Archive {
                    library: sample::library(),
                    ..Archive::default()
                },
                false,
            )?;
        }
        let data = read(&self.conn)?;
        self.media = media_cache(&data.library.settings);
        Ok(data)
    }
    pub fn native_file(path: &Path) -> Result<bool> {
        let db = open_read_only(path)?;
        Ok(db.pragma_query_value(None, "application_id", |r| r.get::<_, i32>(0))? == APPLICATION)
    }
    pub fn read_backup(path: &Path) -> Result<Archive> {
        let db = open_read_only(path)?;
        check(&db)?;
        read(&db)
    }
    pub fn checkpoint(&self) -> Result<PathBuf> {
        let backups = self.home.join("backups");
        fs::create_dir_all(&backups)?;
        let path = backups.join(format!(
            "before-restore-{}-{}.sqlite3",
            chrono::Local::now().format("%Y%m%d-%H%M%S"),
            id()
        ));
        self.conn
            .backup("main", &path, None::<fn(rusqlite::backup::Progress)>)?;
        // Make the checkpoint self-contained even on a read-only volume.
        let conn = Connection::open(&path)?;
        let _: String = conn.query_row("PRAGMA journal_mode=DELETE", [], |r| r.get(0))?;
        check(&conn)?;
        ensure!(
            conn.query_row("PRAGMA quick_check", [], |r| r.get::<_, String>(0))? == "ok",
            "恢复前备份校验失败"
        );
        Ok(path)
    }
    pub fn replace(&mut self, archive: &Archive, checkpoint: bool) -> Result<()> {
        archive.validate()?;
        if checkpoint {
            self.checkpoint()?;
        }
        let tx = self.conn.transaction()?;
        tx.execute("DELETE FROM rooms", [])?;
        let media = sync_media(&tx, &archive.library.settings, &self.media)?;
        save_library(&tx, &archive.library)?;
        for chat in &archive.library.chats {
            if let Some(t) = archive.threads.get(&chat.id) {
                let selected = t.last().map(|m| m.id.as_str());
                tx.execute(
                    "UPDATE rooms SET states=?1, selected=?2 WHERE id=?3",
                    params![to_vec(&t.states)?, selected, chat.id],
                )?;
                save_rows(&tx, &chat.id, &t.messages)?;
                if !t.draft.is_empty() {
                    save_draft(&tx, &chat.id, &t.draft)?
                }
            }
        }
        tx.commit()?;
        self.media = media;
        Ok(())
    }
    pub fn commit(&mut self, change: Change) -> Result<()> {
        if let Some(chat) = self.write(change)? {
            self.backup_room(&chat)
                .context("消息已保存，会话自动备份失败")?;
        }
        Ok(())
    }
    pub(crate) fn write(&mut self, change: Change) -> Result<Option<Chat>> {
        let tx = self.conn.transaction()?;
        let mut backup = None;
        let media = match &change {
            Change::Preferences(p) => Some(sync_media(&tx, p, &self.media)?),
            Change::Library(lib) | Change::Import(lib, _) => {
                Some(sync_media(&tx, &lib.settings, &self.media)?)
            }
            Change::Room(_) | Change::Draft(..) => None,
        };
        if let Change::Import(lib, d) = &change {
            ensure!(lib.chat(&d.chat.id).is_some(), "待导入会话不在资料库中");
            save_library(&tx, lib)?;
        }
        match change {
            Change::Draft(room, draft) => save_draft(&tx, &room, &draft)?,
            Change::Preferences(settings) => save_prefs(&tx, &settings)?,
            Change::Library(lib) => save_library(&tx, &lib)?,
            Change::Room(d) | Change::Import(_, d) => {
                let key = &d.chat.id;
                tx.execute("INSERT INTO rooms(id,doc,states,selected) VALUES(?1,?2,?3,?4)
                    ON CONFLICT(id) DO UPDATE SET doc=excluded.doc, states=excluded.states, selected=excluded.selected",
                    params![key,to_vec(&d.chat)?,to_vec(&d.states)?,d.selected])?;
                let rows = match d.messages {
                    Delta::Upsert(rows) => rows,
                    Delta::Replace(rows) => {
                        tx.execute("DELETE FROM messages WHERE room=?1", [key])?;
                        rows
                    }
                    Delta::Remove(ids) => {
                        let mut remove =
                            tx.prepare_cached("DELETE FROM messages WHERE room=?1 AND id=?2")?;
                        for id in ids {
                            ensure!(
                                remove.execute(params![key, id])? == 1,
                                "消息已移除或不在此会话"
                            );
                        }
                        Vec::new()
                    }
                };
                save_rows(&tx, key, &rows)?;
                if let Some(selected) = &d.selected {
                    let exists: bool = tx.query_row(
                        "SELECT EXISTS(SELECT 1 FROM messages WHERE id=?1 AND room=?2)",
                        params![selected, key],
                        |row| row.get(0),
                    )?;
                    ensure!(exists, "已选择的分支不在此会话中");
                }
                if d.consume_draft {
                    tx.execute("DELETE FROM local_drafts WHERE room=?1", [key])?;
                }
                if d.auto_backup {
                    backup = Some(d.chat)
                }
            }
        }
        tx.commit()?;
        if let Some(media) = media {
            self.media = media
        }
        Ok(backup)
    }
    pub(crate) fn backup_room(&self, c: &Chat) -> Result<()> {
        use std::io::Write as _;
        let path = self.home.join("backups").join("sessions");
        fs::create_dir_all(&path)?;
        let mut tmp = tempfile::NamedTempFile::new_in(&path)?;
        let (states, leaf): (Vec<u8>, Option<String>) = self.conn.query_row(
            "SELECT states,selected FROM rooms WHERE id=?1",
            [&c.id],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )?;
        // Stream the message rows already serialized by the writer. Never build
        // a second copy of an attachment-heavy conversation just for backup.
        {
            let mut writer = std::io::BufWriter::new(tmp.as_file_mut());
            write!(
                writer,
                "{{\"type\":\"playbook_chat_auto_backup\",\"version\":1,\"exported_at\":{},\"chat\":{},\"selected\":{},\"story_states\":",
                serde_json::to_string(&now())?,
                serde_json::to_string(c)?,
                serde_json::to_string(&leaf)?
            )?;
            writer.write_all(&states)?;
            writer.write_all(b",\"messages\":[")?;
            let mut stmt = self
                .conn
                .prepare("SELECT doc FROM messages WHERE room=?1 ORDER BY ordinal")?;
            let mut rows = stmt.query([&c.id])?;
            let mut first = true;
            while let Some(row) = rows.next()? {
                if !first {
                    writer.write_all(b",")?
                }
                first = false;
                writer.write_all(row.get_ref(0)?.as_blob()?)?;
            }
            writer.write_all(b"]}")?;
            writer.flush()?;
        }
        tmp.as_file().sync_all()?;
        // Imported IDs are data and never become paths.
        let slug = if let Ok(uuid) = uuid::Uuid::parse_str(&c.id) {
            uuid.to_string()
        } else {
            format!(
                "import-{:08x}-{}",
                crc32fast::hash(c.id.as_bytes()),
                c.id.len()
            )
        };
        tmp.persist(path.join(format!("chat-{slug}.json")))
            .map_err(|e| e.error)?;
        Ok(())
    }
}

fn save_draft(tx: &Transaction<'_>, room: &str, draft: &Draft) -> Result<()> {
    if draft.is_empty() {
        tx.execute("DELETE FROM local_drafts WHERE room=?1", [room])?;
    } else {
        tx.execute(
            "INSERT OR REPLACE INTO local_drafts(room,doc) VALUES (?1,?2)",
            params![room, to_vec(draft)?],
        )?;
    }
    Ok(())
}

fn save_rows(tx: &Transaction<'_>, key: &str, messages: &[Message]) -> Result<()> {
    let mut write = tx.prepare_cached(
        "INSERT INTO messages(id,room,doc) VALUES (?1,?2,?3)
        ON CONFLICT(id) DO UPDATE SET doc=excluded.doc WHERE messages.room=excluded.room",
    )?;
    for m in messages {
        ensure!(m.chat_id == key, "会话与消息不一致");
        ensure!(
            write.execute(params![m.id, key, to_vec(m)?])? == 1,
            "消息 ID 与其他会话重复"
        );
    }
    Ok(())
}
fn media_cache(prefs: &Preferences) -> MediaCache {
    prefs
        .media_assets
        .iter()
        .map(|asset| (asset.id.clone(), std::sync::Arc::downgrade(&asset.data_uri)))
        .collect()
}
// Only the immutable image allocations that survived a successful commit
// are trusted. A rolled-back update cannot mark an asset clean.
fn sync_media(tx: &Transaction<'_>, prefs: &Preferences, prev: &MediaCache) -> Result<MediaCache> {
    let next = media_cache(prefs);
    let keys = tx
        .prepare("SELECT id FROM media_data")?
        .query_map([], |r| r.get::<_, String>(0))?
        .collect::<rusqlite::Result<std::collections::HashSet<_>>>()?;
    for key in &keys {
        if !next.contains_key(key) {
            tx.execute("DELETE FROM media_data WHERE id=?1", [key])?;
        }
    }
    let mut write = tx.prepare_cached("INSERT OR REPLACE INTO media_data(id,uri) VALUES(?1,?2)")?;
    for a in &prefs.media_assets {
        if keys.contains(&a.id) && prev.get(&a.id).is_some_and(|old| old.ptr_eq(&next[&a.id])) {
            continue;
        }
        write.execute(params![a.id, a.data_uri.as_ref()])?;
    }
    Ok(next)
}
fn save_options(tx: &Transaction<'_>, prefs: &Preferences) -> Result<()> {
    prefs.check_ids()?;
    let mut clean = prefs.without_keys();
    for asset in &mut clean.media_assets {
        asset.data_uri = Default::default()
    }
    tx.execute(
        "INSERT OR REPLACE INTO preferences(slot,doc) VALUES(1,?1)",
        [to_vec(&clean)?],
    )?;
    Ok(())
}
fn save_prefs(tx: &Transaction<'_>, prefs: &Preferences) -> Result<()> {
    save_options(tx, prefs)?;
    tx.execute("DELETE FROM credentials", [])?;
    for p in &prefs.provider_profiles {
        if !p.api_key.is_empty() {
            let payload = to_vec(&(&p.id, &p.base_url, &p.provider_type, &p.api_key))?;
            let sealed =
                secrets::convert(&payload, true).context("无法用当前 Windows 用户凭据保护密钥")?;
            tx.execute(
                "INSERT INTO credentials(profile,sealed) VALUES(?1,?2)",
                params![p.id, sealed],
            )?;
        }
    }
    Ok(())
}
fn save_library(tx: &Transaction<'_>, lib: &Library) -> Result<()> {
    tx.execute(
        "INSERT OR REPLACE INTO books(slot,characters,worlds,entries) VALUES (1,?1,?2,?3)",
        params![
            to_vec(&lib.characters)?,
            to_vec(&lib.worlds)?,
            to_vec(&lib.entries)?
        ],
    )?;
    save_prefs(tx, &lib.settings)?;
    let mut prev = tx
        .prepare("SELECT id FROM rooms")?
        .query_map([], |r| r.get::<_, String>(0))?
        .collect::<rusqlite::Result<std::collections::HashSet<_>>>()?;
    for c in &lib.chats {
        prev.remove(&c.id);
        tx.execute("INSERT INTO rooms(id,doc) VALUES (?1,?2) ON CONFLICT(id) DO UPDATE SET doc=excluded.doc",params![c.id,to_vec(c)?])?;
    }
    for id in prev {
        tx.execute("DELETE FROM rooms WHERE id=?1", [id])?;
    }
    Ok(())
}
fn read(conn: &Connection) -> Result<Archive> {
    let mut lib = Library::default();
    {
        let mut stmt = conn.prepare("SELECT characters,worlds,entries FROM books WHERE slot=1")?;
        let mut rows = stmt.query([])?;
        let row = rows.next()?.context("资料库缺少角色和世界书")?;
        lib.characters = from_slice(row.get_ref(0)?.as_blob()?)?;
        lib.worlds = from_slice(row.get_ref(1)?.as_blob()?)?;
        lib.entries = from_slice(row.get_ref(2)?.as_blob()?)?;
    }
    let prefs: Vec<u8> =
        conn.query_row("SELECT doc FROM preferences WHERE slot=1", [], |r| r.get(0))?;
    lib.settings = from_slice(&prefs)?;
    if !lib.settings.media_assets.is_empty() && check(conn)? >= 2 {
        let mut data = conn.prepare("SELECT uri FROM media_data WHERE id=?1")?;
        for a in &mut lib.settings.media_assets {
            a.data_uri = data
                .query_row([&a.id], |r| {
                    Ok(std::sync::Arc::from(r.get_ref(0)?.as_str()?))
                })
                .context("素材数据缺失")?;
        }
    }
    for p in &mut lib.settings.provider_profiles {
        p.api_key.clear();
        if let Some(blob) = conn
            .query_row(
                "SELECT sealed FROM credentials WHERE profile=?1",
                [&p.id],
                |r| r.get::<_, Vec<u8>>(0),
            )
            .optional()?
        {
            let plain = secrets::convert(&blob, false)
                .context("无法打开密钥。请使用保存此库的 Windows 账户")?;
            let (id, base, kind, key): (String, String, String, String) = from_slice(&plain)?;
            ensure!(
                id == p.id && base == p.base_url && kind == p.provider_type,
                "模型服务地址与已保存的密钥不匹配"
            );
            p.api_key = key;
        }
    }
    let mut groups: HashMap<String, Vec<Message>> = HashMap::new();
    let mut stmt = conn.prepare("SELECT room,doc FROM messages ORDER BY ordinal")?;
    let mut rows = stmt.query([])?;
    while let Some(r) = rows.next()? {
        let m: Message = from_slice(r.get_ref(1)?.as_blob()?)?;
        let room = r.get_ref(0)?.as_str()?;
        if let Some(rows) = groups.get_mut(room) {
            rows.push(m)
        } else {
            groups.insert(room.into(), vec![m]);
        }
    }
    let mut threads = HashMap::new();
    let mut stmt = conn.prepare("SELECT id,doc,states,selected FROM rooms ORDER BY rowid DESC")?;
    let mut rows = stmt.query([])?;
    while let Some(row) = rows.next()? {
        let chat: Chat = from_slice(row.get_ref(1)?.as_blob()?)?;
        ensure!(row.get_ref(0)?.as_str()? == chat.id, "会话 ID 异常");
        let states = row
            .get::<_, Option<Vec<u8>>>(2)?
            .map(|v| from_slice(&v))
            .transpose()?
            .unwrap_or_default();
        let leaf = row.get::<_, Option<String>>(3)?;
        let mut t = Thread::new(
            groups.remove(&chat.id).unwrap_or_default(),
            states,
            leaf.as_deref(),
        );
        t.select_exact(leaf.as_deref())?;
        threads.insert(chat.id.clone(), t);
        lib.chats.push(chat)
    }
    ensure!(groups.is_empty(), "存在未关联的消息");
    if check(conn)? >= 3 {
        let mut q = conn.prepare("SELECT room,doc FROM local_drafts")?;
        let mut rows = q.query([])?;
        while let Some(row) = rows.next()? {
            let key = row.get_ref(0)?.as_str()?;
            let t = threads.get_mut(key).context("草稿所属会话不存在")?;
            t.draft = from_slice(row.get_ref(1)?.as_blob()?)?;
        }
    }
    let mut archive = Archive {
        library: lib,
        threads,
    };
    archive.prepare()?;
    Ok(archive)
}
