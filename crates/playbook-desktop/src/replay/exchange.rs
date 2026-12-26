//! File pickers are OS-owned. Exercise the exact jobs before/after a picker,
//! with newly created fixtures inside this run's temporary data directory.
use super::*;
use files::{Export, Import, Incoming};
use serde_json::json;
use std::{fs, path::Path};

struct Harness<'a> {
    window: AnyWindowHandle,
    view: &'a Entity<Studio>,
    output: &'a Path,
    dir: &'a Path,
}
impl Harness<'_> {
    fn update<T>(
        &self,
        cx: &mut AsyncApp,
        f: impl FnOnce(&mut Studio, &mut Window, &mut Context<Studio>) -> Result<T>,
    ) -> Result<T> {
        cx.update(|cx| {
            self.window
                .update(cx, |_, w, cx| self.view.update(cx, |s, cx| f(s, w, cx)))
        })?
    }
    fn click(&self, cx: &mut AsyncApp, target: &str) -> Result<()> {
        capture::settle(self.window, cx)?;
        capture::checked_click(self.window, target, 0, (18., 18.), cx)
    }
    fn frame(&self, cx: &mut AsyncApp, name: &str) -> Result<()> {
        capture::settle(self.window, cx)?;
        capture::save_frame(self.window, self.output.join(format!("{name}.png")), cx)
    }
    fn export(&self, cx: &mut AsyncApp, kind: Export, key: &str) -> Result<PathBuf> {
        let (name, encode) = self.update(cx, |s, _, _| s.export_job(kind, key))?;
        ensure!(Path::new(&name).components().count() == 1);
        let path = self.dir.join(name);
        fs::write(&path, encode()?)?;
        Ok(path)
    }
    fn insert(&self, cx: &mut AsyncApp, kind: Import, path: &Path) -> Result<()> {
        let parsed = kind.read(path)?;
        self.update(cx, |s, w, cx| {
            s.receive(parsed, w, cx);
            Ok(())
        })
    }
}

pub(super) fn media(
    h: AnyWindowHandle,
    view: &Entity<Studio>,
    cx: &mut AsyncApp,
    out: &Path,
    root: &Path,
) -> Result<()> {
    let app = Harness {
        window: h,
        view,
        output: out,
        dir: root,
    };
    app.update(cx, |s, w, cx| {
        s.visit(Page::Media, w, cx);
        Ok(())
    })?;
    macro_rules! picture {
        ($name:literal) => {
            include_bytes!(concat!(env!("OUT_DIR"), "/", $name, ".png")).as_slice()
        };
    }
    for (tag, label, png) in [
        ("background", "暮色中的港湾", picture!("harbor")),
        ("sprite", "林夜 · 立绘", picture!("lin")),
        ("gallery", "雾港档案馆印记", picture!("logo")),
    ] {
        let path = root.join(format!("{tag}.png"));
        fs::write(&path, png)?;
        let uri = files::image_uri(&path)?;
        app.update(cx, |s, w, cx| {
            s.edit(Edit::Media, "", w, cx);
            s.editor.as_ref().unwrap().type_in("title", label, w, cx)?;
            s.change("type", json!(tag), cx);
            s.change("data_uri", json!(uri), cx);
            Ok(())
        })?;
        app.click(cx, "save")?;
        app.update(cx, |s, _, _| {
            ensure!(
                s.editor.is_none()
                    && s.lib
                        .settings
                        .media_assets
                        .iter()
                        .any(|a| a.title == label && a.kind == tag),
                "media form failed"
            );
            Ok(())
        })?;
    }
    app.frame(cx, "artwork")?;
    app.click(cx, "picture-0")?;
    capture::settle(h, cx)?;
    app.update(cx, |s, w, _| {
        ensure!(
            s.viewer.as_ref().is_some_and(|v| v.index == 0),
            "expected viewer to open on the first photo"
        );
        ensure!(s.focus.is_focused(w), "photo viewer lost focus");
        Ok(())
    })?;
    cx.update(|cx| h.update(cx, |_, w, cx| capture::key("right", w, cx)))??;
    app.update(cx, |s, _, _| {
        ensure!(s.viewer.as_ref().is_some_and(|v| v.index == 1));
        Ok(())
    })?;
    app.frame(cx, "large-photo")?;
    cx.update(|cx| h.update(cx, |_, w, cx| capture::key("escape", w, cx)))??;
    app.update(cx, |s, _, _| {
        ensure!(s.viewer.is_none());
        Ok(())
    })?;
    let first = app.update(cx, |s, w, cx| {
        let id = s.chat_key.clone();
        s.open_chat(id.clone(), w, cx);
        s.edit(Edit::Chat, &id, w, cx);
        let asset = |kind: &str| {
            s.lib
                .settings
                .media_assets
                .iter()
                .find(|a| a.kind == kind)
                .unwrap()
                .id
                .clone()
        };
        let (bg, actor) = (asset("background"), asset("sprite"));
        s.change("visual/background_asset_id", json!(bg), cx);
        s.change(
            "visual/sprite_asset_ids_by_character_id/sample-lin",
            json!(actor),
            cx,
        );
        Ok(id)
    })?;
    app.click(cx, "save")?;
    app.update(cx, |s, w, cx| {
        ensure!(
            s.editor.is_none()
                && s.lib
                    .chat(&first)
                    .unwrap()
                    .visual
                    .background_asset_id
                    .is_some(),
            "visual settings did not save"
        );
        let gallery = s
            .lib
            .settings
            .media_assets
            .iter()
            .find(|a| a.kind == "gallery")
            .unwrap()
            .id
            .clone();
        s.attach(&gallery, cx);
        ensure!(s.thread.draft.files.len() == 1, "missing attachment");
        s.writer
            .update(cx, |v, cx| v.set_value("这枚印记来自哪一年？", w, cx));
        Ok(())
    })?;
    app.frame(cx, "illustrated-chat")?;
    app.click(cx, "record")?;
    let tail = app.update(cx, |s, w, cx| {
        let msg = s.thread.last().context("missing message")?;
        ensure!(msg.attachments.len() == 1 && s.thread.draft.files.is_empty());
        let key = msg.id.clone();
        s.edit(Edit::Message, &key, w, cx);
        s.editor
            .as_ref()
            .unwrap()
            .type_in("content", "这枚印记为什么在发光？", w, cx)?;
        Ok(key)
    })?;
    app.click(cx, "save")?;
    app.update(cx, |s, _, _| {
        let msg = s.thread.last().unwrap();
        ensure!(
            msg.content.contains("发光") && msg.attachments.len() == 1,
            "editing discarded the image"
        );
        Ok(())
    })?;
    let path = app.export(cx, Export::Chat, &first)?;
    app.insert(cx, Import::Chat, &path)?;
    let duplicate = app.update(cx, |s, w, cx| {
        ensure!(s.chat_key != first && s.thread.last().unwrap().attachments.len() == 1);
        ensure!(s.thread.last().unwrap().id != tail && s.thread.states.len() == 1);
        let key = s.chat_key.clone();
        s.remove(Edit::Chat, &key, "临时导入会话", w, cx);
        Ok(key)
    })?;
    app.frame(cx, "delete-confirmation")?;
    app.update(cx, |s, w, cx| {
        s.answer(false, w, cx);
        ensure!(s.lib.chat(&duplicate).is_some());
        s.remove(Edit::Chat, &duplicate, "临时导入会话", w, cx);
        s.answer(true, w, cx);
        ensure!(s.lib.chat(&duplicate).is_none() && s.chat_key.is_empty());
        s.open_chat(first.clone(), w, cx);
        s.remove(Edit::Message, &tail, "附件", w, cx);
        s.answer(true, w, cx);
        ensure!(
            s.thread.message(&tail).is_none()
                && s.thread
                    .last()
                    .is_some_and(|m| m.content.starts_with("潮水")),
            "deletion didn't restore parent"
        );
        s.store.as_ref().unwrap().flush()?;
        Ok(())
    })?;
    Ok(())
}

pub(super) fn restore(
    h: AnyWindowHandle,
    view: &Entity<Studio>,
    cx: &mut AsyncApp,
    out: &Path,
    root: &Path,
) -> Result<()> {
    let app = Harness {
        window: h,
        view,
        output: out,
        dir: root,
    };
    let (chat, world, preset, original) = app.update(cx, |s, _, _| {
        let archive = s.snapshot();
        archive.validate()?;
        Ok((
            s.chat_key.clone(),
            s.lib.worlds[0].id.clone(),
            s.lib.settings.preset(None).id.clone(),
            archive,
        ))
    })?;
    let backup = app.export(cx, Export::Backup, "")?;
    let settings = app.export(cx, Export::Settings, "")?;
    let stats = app.export(cx, Export::Stats, &chat)?;
    let doc: serde_json::Value = serde_json::from_slice(&fs::read(&stats)?)?;
    ensure!(doc["total_messages"] == original.threads[&chat].path.len());
    for (kind, key, read) in [
        (Export::Character, "sample-lin", Import::Character),
        (Export::Png, "sample-lin", Import::Character),
        (Export::World, &world, Import::World),
        (Export::Preset, &preset, Import::Preset),
        (Export::Jsonl, &chat, Import::Chat),
        (Export::Auto, &chat, Import::Chat),
        (Export::Group, &chat, Import::Chat),
    ] {
        let path = app.export(cx, kind, key)?;
        let parsed = read
            .read(&path)
            .with_context(|| format!("failed to import {kind:?}"))?;
        match parsed {
            Incoming::Actor(a) => {
                ensure!(a.character.name == "林夜" && a.character.avatar_path.is_some())
            }
            Incoming::World(a) => ensure!(!a.entries.is_empty()),
            Incoming::Preset(a) => ensure!(!a.context_template.is_empty()),
            Incoming::Chat(a) => match kind {
                Export::Group => ensure!(!a.chat.character_ids.is_empty()),
                Export::Auto => {
                    ensure!(a.thread.messages.len() == original.threads[&chat].messages.len())
                }
                _ => ensure!(a.thread.path.len() == original.threads[&chat].path.len()),
            },
            Incoming::Restore(_) => anyhow::bail!("wrong import type"),
        }
    }
    app.insert(cx, Import::Settings, &settings)?;
    app.update(cx, |s, w, cx| {
        ensure!(s.dialog.active());
        s.answer(false, w, cx);
        ensure!(s.lib.chats.len() == 2 && s.lib.settings.media_assets.len() == 3);
        s.dialog.open(
            glass::Question::new("Clear library?", "Test archive", "Clear").destructive(),
            Decision::Clear,
            w,
            cx,
        );
        s.answer(true, w, cx);
        ensure!(
            s.lib.chats.is_empty() && s.lib.characters.is_empty(),
            "reset did not clear test data"
        );
        Ok(())
    })?;
    let checkpoint = fs::read_dir(root.join("backups"))?
        .flatten()
        .map(|e| e.path())
        .find(|p| p.extension().is_some_and(|ext| ext == "sqlite3"))
        .context("no checkpoint before resetting")?;
    ensure!(
        pb::Database::read_backup(&checkpoint)?.threads[&chat]
            .messages
            .len()
            == original.threads[&chat].messages.len()
    );
    // Force a pre-cascade Flutter export. Cancelling the partial restore
    // must leave the current library empty and the source file untouched.
    let legacy = root.join("legacy-with-residue.json");
    let mut data: serde_json::Value = serde_json::from_slice(&fs::read(&backup)?)?;
    data.as_object_mut().unwrap().remove("native");
    data["messages"].as_array_mut().unwrap().push(json!({
        "id":"lost-message","chat_id":"missing","role":"user","content":"unlinked note"
    }));
    data["chat_characters"].as_array_mut().unwrap().push(json!({
        "chat_id":"missing","character_id":"sample-lin"
    }));
    let bytes = serde_json::to_vec(&data)?;
    fs::write(&legacy, &bytes)?;
    app.insert(cx, Import::Backup, &legacy)?;
    app.frame(cx, "restore-review")?;
    app.update(cx, |s, w, cx| {
        ensure!(s.dialog.active() && s.lib.chats.is_empty());
        s.answer(false, w, cx);
        ensure!(!s.dialog.active() && s.lib.chats.is_empty());
        Ok(())
    })?;
    ensure!(fs::read(&legacy)? == bytes);
    app.insert(cx, Import::Backup, &backup)?;
    app.frame(cx, "restore-confirmation")?;
    app.update(cx, |s, w, cx| {
        ensure!(
            s.dialog.active() && s.lib.chats.is_empty(),
            "restored before confirming"
        );
        s.answer(true, w, cx);
        let copy = s.snapshot();
        ensure!(
            copy.library.settings == original.library.settings.without_keys(),
            "roundtrip changed preferences"
        );
        ensure!(
            copy.threads[&chat].messages.len() == original.threads[&chat].messages.len(),
            "lost branch on restore"
        );
        ensure!(
            copy.threads[&chat].last().unwrap().id == original.threads[&chat].last().unwrap().id
        );
        ensure!(
            copy.library.chat(&chat).unwrap().visual
                == original.library.chat(&chat).unwrap().visual,
            "visuals lost"
        );
        ensure!(s.save_error.is_empty() && s.backup_warning.is_empty());
        Ok(())
    })?;
    Ok(())
}
