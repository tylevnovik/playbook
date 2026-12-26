use super::*;
use anyhow::{Context as _, Result, bail, ensure};
use pb::{Archive, Change, Delta, RoomUpdate, Writer};
use std::{ffi::OsString, path::PathBuf};

pub struct Session {
    home: PathBuf,
    state: Archive,
    writer: Writer,
    errors: async_channel::Receiver<pb::StorageEvent>,
}
impl Session {
    pub fn open(home: PathBuf) -> Result<Self> {
        let mut db = pb::Database::open(&home)?;
        let state = db.load().context("无法读取资料库，原库未被重置")?;
        let (writer, errors) = Writer::start(db)?;
        Ok(Self {
            home,
            state,
            writer,
            errors,
        })
    }
    pub fn settings(&self) -> Settings {
        appearance_for(&self.state.library.settings)
    }
    pub fn attach(self, w: &mut Window, cx: &mut Context<Studio>) -> Studio {
        let mut app = Studio::new(self.state.library, w, cx);
        app.history = self.state.threads;
        app.home = self.home;
        app.store = Some(self.writer);
        let errors = self.errors;
        cx.spawn(async move |view, cx| {
            while let Ok(msg) = errors.recv().await {
                if view
                    .update(cx, |s, cx| {
                        match msg {
                            pb::StorageEvent::WriteFailed(e) => s.save_error = pb::excerpt(&e, 180),
                            pb::StorageEvent::BackupFailed(e) => {
                                s.backup_warning = pb::excerpt(&e, 150)
                            }
                            pb::StorageEvent::BackupRecovered => s.backup_warning.clear(),
                        }
                        cx.notify();
                    })
                    .is_err()
                {
                    break;
                }
            }
        })
        .detach();
        let handle = cx.weak_entity();
        w.on_window_should_close(cx, move |w, cx| {
            handle.update(cx, |s, cx| s.can_exit(w, cx)).unwrap_or(true)
        });
        cx.on_release(|s, _| {
            s.persist_draft();
            drop(s.store.take());
        })
        .detach();
        cx.on_app_quit(|s, _| {
            s.persist_draft();
            drop(s.store.take());
            async {}
        })
        .detach();
        app
    }
}

pub fn appearance_for(prefs: &pb::Preferences) -> Settings {
    Settings {
        mode: match prefs.theme_mode.as_str() {
            "dark" => Mode::Dark,
            "light" => Mode::Light,
            _ => Mode::System,
        },
        surface: match prefs.surface.as_str() {
            "solid" => Surface::Solid,
            "mica" => Surface::Mica,
            _ => Surface::Glass,
        },
        motion: match prefs.motion.as_str() {
            "full" => Motion::Full,
            "reduced" => Motion::Reduced,
            _ => Motion::System,
        },
    }
}

impl Studio {
    pub fn snapshot(&self) -> Archive {
        let mut threads = self.history.clone();
        if !self.chat_key.is_empty() {
            threads.insert(self.chat_key.clone(), self.thread.clone());
        }
        Archive {
            library: self.lib.clone(),
            threads,
        }
    }
    pub fn thread_for(&self, key: &str) -> Option<&Thread> {
        if key == self.chat_key {
            Some(&self.thread)
        } else {
            self.history.get(key)
        }
    }
    fn save(&mut self, change: Change) {
        if let Some(writer) = &self.store
            && let Err(e) = writer.save(change)
        {
            self.save_error = e.to_string()
        }
    }
    pub fn persist_draft(&mut self) {
        if self.room.draft_changed && !self.chat_key.is_empty() {
            self.save(Change::Draft(
                self.chat_key.clone(),
                self.thread.draft.clone(),
            ));
            self.room.draft_changed = false;
        }
    }
    pub(super) fn can_exit(&mut self, w: &mut Window, cx: &mut Context<Self>) -> bool {
        self.persist_draft();
        if let Some(store) = &self.store
            && let Err(e) = store.flush()
        {
            self.save_error = pb::excerpt(&e.to_string(), 180);
        }
        let warning = if !self.save_error.is_empty() {
            Some(self.tr(
                "仍有更改未写入数据库。退出会丢失这些更改。",
                "Some changes could not be saved and will be lost.",
            ))
        } else if self.editor.as_ref().is_some_and(|draft| draft.dirty(cx)) {
            Some(self.tr(
                "编辑器中有尚未保存的内容，退出会丢失这次编辑。",
                "Uncommitted edits in the form will be lost.",
            ))
        } else if !self.room.runs.is_empty() || self.extract.job.is_some() {
            Some(self.tr(
                "当前仍在生成，退出会停止请求并丢弃未完成的回复。",
                "Generation is running. Closing will stop it and discard partial replies.",
            ))
        } else {
            None
        };
        if let Some(warning) = warning {
            self.dialog.open(
                glass::Question::new(
                    self.tr("退出 Playbook？", "Close Playbook?"),
                    warning,
                    self.tr("退出", "Close"),
                )
                .destructive(),
                Decision::Exit,
                w,
                cx,
            );
            cx.notify();
            false
        } else {
            true
        }
    }
    pub fn save_sent(&mut self, message: Message) {
        if self.store.is_none() {
            return;
        }
        if let Some(chat) = self.lib.chat(&self.chat_key) {
            let mut update = RoomUpdate::new(chat, &self.thread, Delta::Upsert(vec![message]));
            update.consume_draft = true;
            self.save(Change::Room(Box::new(update)))
        }
    }
    pub fn save_preferences(&mut self) {
        if self.store.is_some() {
            self.save(Change::Preferences(Box::new(self.lib.settings.clone())))
        }
    }
    pub fn save_catalog(&mut self) {
        if self.store.is_some() {
            self.save(Change::Library(Box::new(self.lib.clone())))
        }
    }
    pub fn save_imported_room(&mut self) {
        if self.store.is_none() {
            return;
        }
        if let Some(c) = self.lib.chat(&self.chat_key) {
            let d = RoomUpdate::new(
                c,
                &self.thread,
                Delta::Replace(self.thread.messages.clone()),
            );
            self.save(Change::Import(Box::new(self.lib.clone()), Box::new(d)))
        }
    }
    pub fn save_room(&mut self, key: &str, messages: Delta, auto: bool) {
        if self.store.is_none() {
            return;
        }
        let (Some(chat), Some(thread)) = (self.lib.chat(key), self.thread_for(key)) else {
            return;
        };
        let mut update = RoomUpdate::new(chat, thread, messages);
        update.auto_backup = auto && self.lib.settings.auto_backup;
        self.save(Change::Room(Box::new(update)));
    }
    pub fn current_room(&mut self, replace: bool) {
        let delta = if replace {
            Delta::Replace(self.thread.messages.clone())
        } else {
            Delta::Upsert(Vec::new())
        };
        self.save_room(&self.chat_key.clone(), delta, false);
    }
    pub fn retry_save(&mut self, cx: &mut Context<Self>) {
        if let Some(writer) = &self.store {
            match writer.replace(self.snapshot(), true) {
                Ok(()) => {
                    self.save_error.clear();
                    self.notice
                        .done(self.tr("未保存的更改已写入", "Changes saved"))
                }
                Err(e) => self.save_error = pb::excerpt(&format!("{e:#}"), 180),
            }
        }
        cx.notify()
    }
    pub fn stop_jobs(&mut self) {
        for (_, run) in self.room.runs.drain() {
            run.cancel.cancel()
        }
        if let Some(c) = self.probe_cancel.take() {
            c.cancel()
        }
        if let Some(c) = self.extract.job.take() {
            c.cancel()
        }
        self.pending_profile = None;
    }
    pub fn install_archive(
        &mut self,
        mut a: Archive,
        w: &mut Window,
        cx: &mut Context<Self>,
    ) -> Result<()> {
        a.prepare()?;
        self.persist_draft();
        ensure!(self.save_error.is_empty(), "请先处理保存失败的更改");
        if let Some(writer) = &self.store {
            writer.flush()?;
            writer.replace(a.clone(), true)?;
        }
        self.stop_jobs();
        self.viewer = None;
        self.backup_warning.clear();
        self.history = a.threads;
        self.lib = a.library;
        self.chat_key.clear();
        self.thread = Thread::default();
        self.room = ChatUi::default();
        self.world_key = self
            .lib
            .worlds
            .first()
            .map(|v| v.id.clone())
            .unwrap_or_default();
        self.extract = extract::Extractor::new(w, cx);
        self.writer.update(cx, |v, cx| v.set_value("", w, cx));
        self.art.invalidate();
        self.apply_preferences(w, cx);
        self.visit(Page::Desk, w, cx);
        Ok(())
    }
    pub fn apply_preferences(&mut self, w: &mut Window, cx: &mut Context<Self>) {
        let settings = appearance_for(&self.lib.settings);
        appearance::set_mode(settings.mode, w, cx);
        appearance::set_material(settings.surface, w, cx);
        appearance::set_motion(settings.motion, w, cx);
        sync_accent(&self.lib.settings.accent, cx);
        let en = self.english();
        cx.set_global(if en {
            glass::components::Labels::default()
        } else {
            glass::components::Labels::chinese()
        });
        self.search.update(cx, |s, cx| {
            s.set_placeholder(
                if en {
                    "Search your library"
                } else {
                    "搜索会话、角色和世界书"
                },
                w,
                cx,
            )
        });
        self.writer.update(cx, |s, cx| {
            s.set_placeholder(
                if en {
                    "Write a message…"
                } else {
                    "写下你的行动或对话…"
                },
                w,
                cx,
            );
            s.set_submit_on_enter(self.lib.settings.enter_to_send, cx);
        });
    }
}

fn self_test() -> Result<()> {
    let temp = tempfile::tempdir()?;
    let mut db = pb::Database::open(temp.path())?;
    let lib = db.load()?.library;
    let actor = lib.characters.first().context("示例角色缺失")?;
    let chat = Chat {
        id: pb::id(),
        title: "Self-test".into(),
        character_ids: vec![actor.id.clone()],
        ..Default::default()
    };
    let mut thread = Thread::default();
    let line = lib.user_turn(&chat, &thread, "试写 / local test", "", vec![])?;
    let prompt = lib.prompt(&chat, &[&line], &[], None)?;
    ensure!(
        prompt.tokens > 0 && prompt.tokens <= prompt.budget,
        "提示词检查失败"
    );
    thread.push(line.clone(), true);
    let mut delta = RoomUpdate::new(&chat, &thread, Delta::Upsert(vec![line]));
    delta.auto_backup = true;
    db.commit(Change::Room(Box::new(delta)))?;
    let backup = db.checkpoint()?;
    drop(db);
    ensure!(
        pb::Database::read_backup(&backup)?.threads[&chat.id]
            .path
            .len()
            == 1,
        "恢复检查失败"
    );
    let mut db = pb::Database::open(temp.path())?;
    ensure!(
        db.load()?.threads[&chat.id].messages.len() == 1,
        "读写检查失败"
    );
    println!(
        "Playbook {} · OK (SQLite, prompt, backup, reopen)",
        env!("CARGO_PKG_VERSION")
    );
    Ok(())
}

fn default_home() -> Result<PathBuf> {
    if let Some(path) = std::env::var_os("PLAYBOOK_HOME").filter(|s| !s.is_empty()) {
        return Ok(path.into());
    }
    let base = std::env::var_os("LOCALAPPDATA")
        .context("找不到 LOCALAPPDATA，请用 --data-dir 指定资料库")?;
    Ok(PathBuf::from(base).join("Playbook").join("Native"))
}
fn launch(mut args: impl Iterator<Item = OsString>) -> Result<()> {
    let mut home = None;
    while let Some(arg) = args.next() {
        match arg.to_str() {
            Some("--version") => {
                println!("Playbook {}", env!("CARGO_PKG_VERSION"));
                return Ok(());
            }
            Some("--self-test") => return self_test(),
            Some("--help" | "-h") => {
                println!(
                    "Playbook [--data-dir <directory>] [--self-test | --version]\nDefault: %LOCALAPPDATA%\\Playbook\\Native. Override with PLAYBOOK_HOME."
                );
                return Ok(());
            }
            Some("--data-dir") => {
                home = Some(PathBuf::from(
                    args.next()
                        .filter(|s| !s.is_empty())
                        .context("缺少资料库路径")?,
                ))
            }
            #[cfg(feature = "capture")]
            Some("--verify") => {
                replay::run(args.next().context("缺少独立验收输出路径")?.into());
                return Ok(());
            }
            _ => bail!("未知参数 {:?}", arg),
        }
    }
    let path = match home {
        Some(p) => p,
        None => default_home()?,
    };
    let session =
        Session::open(path.clone()).with_context(|| format!("无法打开 {}", path.display()))?;
    glass::run_with_config("Playbook", session.settings(), WINDOW, move |w, cx| {
        session.attach(w, cx)
    });
    Ok(())
}

pub fn main() {
    let args = std::env::args_os().skip(1).collect::<Vec<_>>();
    let headless = args.iter().any(|v| {
        matches!(
            v.to_str(),
            Some("--help" | "-h" | "--verify" | "--version" | "--self-test")
        )
    });
    #[cfg(all(windows, not(debug_assertions), not(feature = "capture")))]
    if headless {
        use windows::Win32::System::Console::{ATTACH_PARENT_PROCESS, AttachConsole};
        // SAFETY: Attach to the caller's console only for command-line actions.
        unsafe {
            let _ = AttachConsole(ATTACH_PARENT_PROCESS);
        }
    }
    if let Err(e) = launch(args.into_iter()) {
        let message = format!("Playbook\n\n{e:#}");
        eprintln!("{message}");
        #[cfg(windows)]
        if !headless {
            use windows::{
                Win32::UI::WindowsAndMessaging::{MB_ICONERROR, MB_OK, MessageBoxW},
                core::{HSTRING, w},
            };
            // SAFETY: Strings outlive the modal call. No owner window exists yet.
            unsafe {
                let _ = MessageBoxW(
                    None,
                    &HSTRING::from(message),
                    w!("Playbook"),
                    MB_OK | MB_ICONERROR,
                );
            }
        }
        std::process::exit(1)
    }
}

#[cfg(windows)]
fn disconnected() -> bool {
    use windows::Win32::Networking::WinInet::{INTERNET_CONNECTION, InternetGetConnectedState};
    let mut flags = INTERNET_CONNECTION::default();
    // SAFETY: WinINet writes one value to flags. No URL is requested.
    unsafe { InternetGetConnectedState(&mut flags, None).is_err() }
}
#[cfg(not(windows))]
fn disconnected() -> bool {
    false
}

pub fn observe_network(cx: &mut Context<Studio>) {
    cx.spawn(async move |view, cx| {
        loop {
            let offline = cx
                .background_executor()
                .spawn(async { disconnected() })
                .await;
            if view
                .update(cx, |s, cx| {
                    if s.offline != offline {
                        s.offline = offline;
                        cx.notify()
                    }
                })
                .is_err()
            {
                break;
            }
            cx.background_executor()
                .timer(std::time::Duration::from_secs(12))
                .await;
        }
    })
    .detach();
}
