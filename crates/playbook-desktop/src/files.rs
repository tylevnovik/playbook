use super::*;
use anyhow::{Context as _, Result, bail, ensure};
use base64::{Engine as _, engine::general_purpose::STANDARD};
use serde_json::json;
use std::{
    io::Read,
    path::{Path, PathBuf},
};

/// Check the same open handle we read. An import must stay within its
/// advertised limit even if the file grows after the size check.
fn read_limited(path: &Path, limit_mib: u64) -> Result<Vec<u8>> {
    let f = std::fs::File::open(path)?;
    let meta = f.metadata()?;
    ensure!(meta.is_file(), "请选择普通文件");
    let max = limit_mib * 1024 * 1024;
    ensure!(meta.len() <= max, "文件大于 {limit_mib} MiB，请分批导入");
    let mut bytes = Vec::with_capacity(meta.len() as usize);
    f.take(max + 1).read_to_end(&mut bytes)?;
    ensure!(
        bytes.len() as u64 <= max,
        "文件大于 {limit_mib} MiB，请分批导入"
    );
    Ok(bytes)
}

pub fn image_uri(path: &Path) -> Result<String> {
    let bytes = read_limited(path, 16)?;
    let kind = match image::guess_format(&bytes)? {
        image::ImageFormat::Png => "png",
        image::ImageFormat::Jpeg => "jpeg",
        image::ImageFormat::Gif => "gif",
        image::ImageFormat::WebP => "webp",
        _ => bail!("请选择 PNG、JPEG、WebP 或 GIF 格式的图片"),
    };
    let (w, h) = image::ImageReader::new(std::io::Cursor::new(&bytes))
        .with_guessed_format()?
        .into_dimensions()?;
    ensure!(
        w > 0 && h > 0 && u64::from(w) * u64::from(h) <= 32_000_000,
        "图片尺寸过大，请先缩小到 3200 万像素以内"
    );
    // Dimensions alone can still be read from a truncated file.
    image::load_from_memory(&bytes).context("图片数据损坏或不完整")?;
    Ok(format!(
        "data:image/{kind};base64,{}",
        STANDARD.encode(bytes)
    ))
}

impl Studio {
    pub fn choose_file<T: Send + 'static>(
        &mut self,
        load: impl FnOnce(PathBuf) -> Result<T> + Send + 'static,
        finish: impl FnOnce(&mut Self, T, &mut Context<Self>) + 'static,
        cx: &mut Context<Self>,
    ) {
        let request = glass::DocumentPicker::files()
            .prompt(self.tr("打开", "Open"))
            .open(cx);
        cx.spawn(async move |view, cx| {
            let result = match request.await {
                Ok(Some(files)) => {
                    let Some(file) = files.into_iter().next() else {
                        return;
                    };
                    cx.background_executor()
                        .spawn(async move { load(file) })
                        .await
                }
                Ok(None) => return,
                Err(err) => Err(err),
            };
            let _ = view.update(cx, |this, cx| {
                match result {
                    Ok(v) => finish(this, v, cx),
                    Err(e) => this.fail(e, cx),
                }
                cx.notify()
            });
        })
        .detach()
    }
    pub fn pick_picture(&mut self, path: String, cx: &mut Context<Self>) {
        let Some(serial) = self.editor.as_ref().map(|e| e.serial.clone()) else {
            return;
        };
        self.choose_file(
            |p| image_uri(&p).context("无法载入图片"),
            move |s, uri, cx| {
                if s.editor.as_ref().is_some_and(|e| e.serial == serial) {
                    s.art.invalidate();
                    s.change(&path, json!(uri), cx)
                }
            },
            cx,
        );
    }
}

#[derive(Clone, Copy, Debug)]
pub enum Export {
    Character,
    Png,
    World,
    Chat,
    Jsonl,
    Group,
    Preset,
    Backup,
    Settings,
    Stats,
    Auto,
}
#[derive(Clone, Copy, Debug)]
pub enum Import {
    Character,
    World,
    Chat,
    Preset,
    Backup,
    Settings,
    Database,
}

impl Studio {
    pub fn reveal_home(&mut self, cx: &mut Context<Self>) {
        if let Err(err) = std::process::Command::new("explorer.exe")
            .arg(&self.home)
            .spawn()
        {
            self.fail(err.into(), cx)
        }
    }
}

#[derive(Clone)]
pub enum Restore {
    Settings(pb::Snapshot),
    Backup(pb::ReviewedArchive),
    Legacy(pb::ReviewedArchive),
}

pub(super) enum Incoming {
    Restore(Box<Restore>),
    Actor(Box<pb::CardFile>),
    World(pb::WorldFile),
    Chat(Box<pb::ImportedChat>),
    Preset(Box<pb::PromptPreset>),
}

impl Import {
    pub(super) fn read(self, path: &Path) -> Result<Incoming> {
        let limit = match self {
            Self::Database => {
                return Ok(Incoming::Restore(Box::new(
                    if pb::Database::native_file(path)? {
                        Restore::Backup(pb::ReviewedArchive {
                            archive: pb::Database::read_backup(path)?,
                            detached: pb::Detached::default(),
                        })
                    } else {
                        Restore::Legacy(pb::ReviewedArchive::database(path)?)
                    },
                )));
            }
            Self::Backup | Self::Settings => 512,
            Self::Chat => 256,
            _ => 64,
        };
        let bytes = read_limited(path, limit)?;
        Ok(match self {
            Self::Character => Incoming::Actor(Box::new(pb::CardFile::parse(&bytes)?)),
            Self::World => Incoming::World(pb::WorldFile::parse(&bytes)?),
            Self::Chat => Incoming::Chat(Box::new(pb::ImportedChat::parse(&bytes)?)),
            Self::Preset => Incoming::Preset(Box::new(pb::PromptPreset::import(&bytes)?)),
            Self::Backup => Incoming::Restore(Box::new(Restore::Backup(
                pb::ReviewedArchive::backup(&bytes)?,
            ))),
            Self::Settings => {
                Incoming::Restore(Box::new(Restore::Settings(pb::Snapshot::import(&bytes)?)))
            }
            Self::Database => unreachable!(),
        })
    }
}

fn avatar(c: &pb::Character) -> Result<Vec<u8>> {
    if let Some(uri) = c
        .avatar_path
        .as_ref()
        .filter(|s| s.starts_with("data:image/"))
    {
        let (prefix, payload) = uri.split_once(";base64,").context("头像编码无效")?;
        ensure!(payload.len() <= 24 * 1024 * 1024, "头像过大");
        let bytes = STANDARD.decode(payload)?;
        let reader = image::ImageReader::new(std::io::Cursor::new(&bytes)).with_guessed_format()?;
        let format = reader.format().context("无法识别头像格式")?;
        ensure!(
            prefix.strip_prefix("data:") == Some(format.to_mime_type()),
            "头像格式与实际数据不符"
        );
        let (w, h) = reader.into_dimensions()?;
        ensure!(u64::from(w) * u64::from(h) <= 32_000_000, "头像尺寸过大");
        if format == image::ImageFormat::Png {
            return Ok(bytes);
        }
        let mut dest = std::io::Cursor::new(Vec::new());
        image::load_from_memory(&bytes)?.write_to(&mut dest, image::ImageFormat::Png)?;
        return Ok(dest.into_inner());
    }
    macro_rules! png {
        ($name:literal) => {
            include_bytes!(concat!(env!("OUT_DIR"), "/", $name, ".png")).to_vec()
        };
    }
    Ok(match c.id.as_str() {
        "sample-lin" => png!("lin"),
        "sample-carter" => png!("carter"),
        "sample-sean" => png!("sean"),
        _ => png!("logo"),
    })
}

type SerializeJob = Box<dyn FnOnce() -> Result<Vec<u8>> + Send>;

impl Studio {
    pub(super) fn export_job(&self, kind: Export, key: &str) -> Result<(String, SerializeJob)> {
        let mut base = String::new();
        let mut ext = "json";
        let work: SerializeJob = match kind {
            Export::Character | Export::Png => {
                let mut c = self.lib.character(key).context("角色已移除")?.clone();
                base = c.name.clone();
                if matches!(kind, Export::Png) {
                    ext = "png";
                    Box::new(move || c.export_png(&avatar(&c)?))
                } else {
                    Box::new(move || {
                        if c.avatar_path.is_none() && c.id.starts_with("sample-") {
                            c.avatar_path = Some(
                                format!("data:image/png;base64,{}", STANDARD.encode(avatar(&c)?))
                                    .into(),
                            )
                        }
                        c.export_json()
                    })
                }
            }
            Export::World => {
                let file = self.lib.world_file(key)?;
                base = file.world.name.clone();
                Box::new(move || file.export())
            }
            Export::Preset => {
                let file = self
                    .lib
                    .settings
                    .prompt_presets
                    .iter()
                    .find(|v| v.id == key)
                    .context("预设已移除")?
                    .clone();
                base = file.name.clone();
                Box::new(move || file.export())
            }
            Export::Backup => {
                let archive = self.snapshot();
                Box::new(move || archive.export())
            }
            Export::Settings => {
                let snapshot = pb::Snapshot::capture(&self.lib);
                Box::new(move || snapshot.export())
            }
            _ => {
                let c = self.lib.chat(key).context("找不到会话")?.clone();
                base = c.label().to_string();
                if matches!(kind, Export::Jsonl) {
                    ext = "jsonl"
                }
                let t = self.thread_for(key).context("找不到会话内容")?.clone();
                // Only names/identities and the estimator are needed to render
                // single-session exports. Do not clone the rest of the library.
                let mut lib = Library::default();
                lib.characters = self
                    .lib
                    .characters
                    .iter()
                    .map(|v| pb::Character {
                        id: v.id.clone(),
                        name: v.name.clone(),
                        ..Default::default()
                    })
                    .collect();
                lib.settings.personas = self.lib.settings.personas.clone();
                lib.settings.default_persona_id = self.lib.settings.default_persona_id.clone();
                let mut profile = self.lib.settings.profile(c.profile_id.as_deref()).clone();
                profile.api_key.clear();
                lib.settings.provider_profiles = vec![profile];
                Box::new(move || match kind {
                    Export::Jsonl => lib.jsonl_export(&c, &t),
                    Export::Group => lib.group_export(&c),
                    Export::Stats => Ok(serde_json::to_vec_pretty(&lib.stats(&c, &t))?),
                    _ => lib.session_export(&c, &t, matches!(kind, Export::Auto)),
                })
            }
        };
        let stem = base
            .chars()
            .take(48)
            .map(|c| {
                if c.is_control() || "\\/:*?\"<>|".contains(c) {
                    '_'
                } else {
                    c
                }
            })
            .collect::<String>();
        let name = if stem.is_empty() {
            format!(
                "Playbook-{kind:?}-{}.{ext}",
                chrono::Local::now().format("%Y%m%d-%H%M%S")
            )
        } else {
            format!("Playbook-{stem}-{kind:?}.{ext}")
        };
        Ok((name, work))
    }

    pub fn export_file(&mut self, kind: Export, key: &str, cx: &mut Context<Self>) {
        let (name, work) = match self.export_job(kind, key) {
            Ok(v) => v,
            Err(e) => return self.fail(e, cx),
        };
        let dir = std::env::var_os("USERPROFILE")
            .map(PathBuf::from)
            .map(|p| p.join("Downloads"))
            .filter(|p| p.is_dir())
            .unwrap_or_else(|| self.home.clone());
        let prompt = glass::DocumentPicker::save(&dir, Some(&name), cx);
        let home = self.home.clone();
        cx.spawn(async move |view, cx| {
            let result = match prompt.await {
                Ok(Some(path)) => {
                    cx.background_executor()
                        .spawn(async move {
                            if let (Some(parent), Some(name)) = (path.parent(), path.file_name())
                                && parent.canonicalize().ok() == home.canonicalize().ok()
                            {
                                let file = name.to_string_lossy().to_ascii_lowercase();
                                ensure!(
                                    !file.starts_with(pb::DATABASE) && file != "playbook.lock",
                                    "不能覆盖正在使用的数据库"
                                );
                            }
                            pb::atomic_write(&path, &work()?)?;
                            Ok::<_, anyhow::Error>(path)
                        })
                        .await
                }
                Ok(None) => return,
                Err(e) => Err(e),
            };
            let _ = view.update(cx, |s, cx| {
                match result {
                    Ok(path) => s.notice.done(format!(
                        "{} · {}",
                        s.tr("导出完成", "Exported"),
                        path.file_name().unwrap_or_default().to_string_lossy()
                    )),
                    Err(e) => s.fail(e, cx),
                }
                cx.notify()
            });
        })
        .detach()
    }
    pub fn import_file(&mut self, kind: Import, cx: &mut Context<Self>) {
        let prompt = glass::DocumentPicker::files()
            .prompt(self.tr("导入", "Import"))
            .open(cx);
        cx.spawn(async move |view, cx| {
            let result = match prompt.await {
                Ok(Some(files)) => {
                    let Some(path) = files.first().cloned() else {
                        return;
                    };
                    cx.background_executor()
                        .spawn(async move { kind.read(&path) })
                        .await
                }
                Ok(None) => return,
                Err(e) => Err(e),
            };
            let _ = view.update_in(cx, |s, w, cx| {
                match result {
                    Ok(data) => s.receive(data, w, cx),
                    Err(e) => s.fail(e, cx),
                }
                cx.notify();
            });
        })
        .detach()
    }
    fn add_world(&mut self, file: pb::WorldFile) {
        self.world_key = file.world.id.clone();
        self.lib.worlds.insert(0, file.world);
        self.lib.entries.extend(file.entries);
    }
    pub(super) fn receive(&mut self, data: Incoming, w: &mut Window, cx: &mut Context<Self>) {
        match data {
            Incoming::Actor(card) => {
                let pb::CardFile {
                    mut character,
                    book,
                } = *card;
                if let Some(world) = book {
                    self.add_world(world)
                }
                character
                    .world_book_ids
                    .retain(|key| self.lib.world(key).is_some());
                self.lib.characters.insert(0, character);
                self.save_catalog();
                self.visit(Page::Characters, w, cx);
            }
            Incoming::World(file) => {
                self.add_world(file);
                self.save_catalog();
                self.visit(Page::Worlds, w, cx);
            }
            Incoming::Chat(chat) => {
                let (chat, thread) = chat.attach(&mut self.lib);
                let key = chat.id.clone();
                self.lib.previews.insert(key.clone(), thread.summary_line());
                self.history.insert(key.clone(), thread);
                self.lib.chats.insert(0, chat);
                self.sort_chats();
                self.open_chat(key, w, cx);
                self.save_imported_room();
            }
            Incoming::Preset(file) => {
                self.lib.settings.prompt_presets.insert(0, *file);
                self.save_preferences();
            }
            Incoming::Restore(data) => {
                self.notice.clear();
                let mut partial = false;
                let body = match data.as_ref() {
                    Restore::Settings(_) => self.tr(
                        "将替换偏好、模型、身份、预设与素材，保留所有会话。",
                        "Replace preferences, models, identities, presets and media. Keep conversations.",
                    ).to_owned(),
                    Restore::Backup(input) | Restore::Legacy(input) => {
                        let lib = &input.archive.library;
                        let (rooms, cast, books) = (lib.chats.len(), lib.characters.len(), lib.worlds.len());
                        let body = if self.english() {
                            format!("Replace this library with {rooms} chats, {cast} characters and {books} world books.")
                        } else {
                            format!("将替换当前资料库，导入 {rooms} 个会话、{cast} 个角色和 {books} 本世界书。")
                        };
                        partial = input.detached != pb::Detached::default();
                        let pb::Detached { messages, states, entries, links } = input.detached;
                        if !partial {
                            body
                        } else if self.english() {
                            format!("Skip records with missing owners ({messages} messages, {states} notes, {entries} entries, {links} links). The source stays intact.\n{body}")
                        } else {
                            format!("将跳过找不到归属的记录，共 {messages} 条消息、{states} 条状态、{entries} 条词条和 {links} 条关联。原文件不变。\n{body}")
                        }
                    },
                };
                let backup = if matches!(data.as_ref(), Restore::Settings(_)) {
                    self.tr(
                        "恢复前会在 backups 中保留本机副本，会话草稿不变。",
                        "A local copy is saved in backups. Drafts are kept.",
                    )
                } else {
                    self.tr(
                        "恢复前会在 backups 中保留本机副本。当前草稿会随资料库一起替换。",
                        "A local copy is saved in backups. Drafts are replaced with the library.",
                    )
                };
                self.dialog.open(
                    glass::Question::new(
                        if partial {
                            self.tr("旧版数据有残留记录", "Unlinked records in older data")
                        } else {
                            self.tr("确认恢复？", "Restore data?")
                        },
                        format!("{body}\n{backup}"),
                        if partial {
                            self.tr("跳过并恢复", "Skip and restore")
                        } else {
                            self.tr("恢复", "Restore")
                        },
                    )
                    .destructive(),
                    Decision::Restore(Arc::from(data)),
                    w,
                    cx,
                );
                return;
            }
        }
        self.art.invalidate();
        self.notice.done(self.tr("导入完成", "Imported"));
    }
    pub fn restore(
        &mut self,
        data: Arc<Restore>,
        w: &mut Window,
        cx: &mut Context<Self>,
    ) -> Result<()> {
        let mut state = match Arc::try_unwrap(data).unwrap_or_else(|v| (*v).clone()) {
            Restore::Settings(prefs) => {
                let mut a = self.snapshot();
                prefs.apply(&mut a.library);
                a
            }
            Restore::Backup(input) => input.archive,
            Restore::Legacy(mut input) => {
                input.archive.library.settings = self.lib.settings.clone();
                input.archive
            }
        };
        state
            .library
            .settings
            .retain_matching_keys(&self.lib.settings);
        self.install_archive(state, w, cx)
    }
}

#[cfg(test)]
mod tests {
    use super::{Import, Incoming, Restore, avatar, image_uri, read_limited};
    use playbook_core as pb;
    use std::fs;

    const LOGO: &[u8] = include_bytes!(concat!(env!("OUT_DIR"), "/logo.png"));

    #[test]
    fn avatar_import_uses_bytes_and_checks_the_declared_type() {
        let tmp = tempfile::tempdir().unwrap();
        let path = tmp.path().join("港口 icon.jpg");
        fs::write(&path, LOGO).unwrap();
        let uri = image_uri(&path).unwrap();
        assert!(uri.starts_with("data:image/png;base64,"));
        let mut character = pb::Character {
            avatar_path: Some(uri.clone().into()),
            ..Default::default()
        };
        assert_eq!(avatar(&character).unwrap(), LOGO);
        character.avatar_path = Some(uri.replacen("png", "gif", 1).into());
        assert!(avatar(&character).is_err());
        character.avatar_path = Some("data:image/png;base64,!!!".into());
        assert!(avatar(&character).is_err());
        fs::write(&path, &LOGO[..LOGO.len() / 2]).unwrap();
        assert!(image_uri(&path).is_err());
        fs::write(&path, "data:image/png;base64,invalid").unwrap();
        assert!(image_uri(&path).is_err());
    }

    #[test]
    fn file_size_limits_apply_before_parsing() {
        let tmp = tempfile::tempdir().unwrap();
        let file = tmp.path().join("fixture.bin");
        fs::write(&file, b"0123456789").unwrap();
        assert!(read_limited(&file, 0).is_err());
        assert_eq!(read_limited(&file, 1).unwrap(), b"0123456789");
        assert!(read_limited(tmp.path(), 1).is_err());
        assert!(read_limited(&tmp.path().join("absent"), 1).is_err());
    }

    #[test]
    fn selected_import_kind_must_match_file_contents() {
        let tmp = tempfile::tempdir().unwrap();
        let file = tmp.path().join("试用 备份.json");
        let mut library = pb::sample::library();
        library.settings.provider_profiles[0].api_key = "synthetic".into();
        fs::write(&file, pb::Snapshot::capture(&library).export().unwrap()).unwrap();
        let Incoming::Restore(data) = Import::Settings.read(&file).unwrap() else {
            panic!("settings")
        };
        let Restore::Settings(snapshot) = *data else {
            panic!("snapshot")
        };
        assert!(snapshot.settings.profile(None).api_key.is_empty());
        for kind in [
            Import::Backup,
            Import::World,
            Import::Character,
            Import::Chat,
            Import::Database,
            Import::Preset,
        ] {
            assert!(kind.read(&file).is_err(), "wrong type {kind:?}");
        }
        fs::write(&file, LOGO).unwrap();
        assert!(Import::Character.read(&file).is_err());
    }
}
