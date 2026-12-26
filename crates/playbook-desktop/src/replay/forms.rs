//! Exercise the same native fields and validators as the save button. Every
//! object created in this section belongs to the in-process test library.
use super::*;

fn edit(
    s: &mut Studio,
    kind: Edit,
    key: &str,
    values: &[(&str, &str)],
    w: &mut Window,
    cx: &mut Context<Studio>,
) -> Result<String> {
    s.edit(kind, key, w, cx);
    let form = s.editor.as_ref().context("no edit sheet")?;
    let id = form.doc["id"]
        .as_str()
        .context("missing item id")?
        .to_owned();
    for &(field, value) in values {
        form.type_in(field, value, w, cx)?
    }
    s.save_editor(w, cx);
    ensure!(
        s.editor.is_none(),
        "save for {kind:?} failed ({})",
        s.editor.as_ref().unwrap().error
    );
    Ok(id)
}
pub(super) fn exercise(s: &mut Studio, w: &mut Window, cx: &mut Context<Studio>) -> Result<()> {
    let old = s.snapshot();
    let world = s.world_key.clone();
    let mut created = vec![];
    for (kind, fields) in [
        (
            Edit::Persona,
            vec![("name", "潜水员"), ("description", "来自北方")],
        ),
        (
            Edit::Quick,
            vec![("title", "灯塔"), ("content", "{{user}} 看见灯塔。")],
        ),
        (
            Edit::Rule,
            vec![
                ("name", "替换"),
                ("pattern", r"(abc)\s+(\w+)"),
                ("replacement", "$2 $1"),
            ],
        ),
        (
            Edit::Preset,
            vec![
                ("name", "悬疑风格"),
                ("macros", "color=深蓝\nseason=冬季"),
                ("stop_strings", "END\n完结"),
            ],
        ),
        (
            Edit::Sampler,
            vec![("name", "临时采样"), ("top_p", "0.87"), ("seed", "-9")],
        ),
        (
            Edit::Character,
            vec![
                ("name", "鱼骨"),
                ("tags", "学者，学者、历史"),
                ("greeting", "你好"),
            ],
        ),
        (Edit::World, vec![("name", "潮池")]),
        (
            Edit::Entry,
            vec![
                ("name", "光"),
                ("keywords", "闪光、烟火"),
                ("content", "光来自海上"),
            ],
        ),
    ] {
        let key = edit(s, kind, "", &fields, w, cx)?;
        created.push((kind, key))
    }
    let entry = created.last().unwrap().1.clone();
    ensure!(s.lib.entry(&entry).unwrap().keywords == ["闪光", "烟火"]);
    s.lib
        .entries
        .iter_mut()
        .find(|e| e.id == entry)
        .unwrap()
        .metadata
        .insert("position".into(), 6.into());
    edit(s, Edit::Entry, &entry, &[("content", "天边的光")], w, cx)?;
    ensure!(
        s.lib.entry(&entry).unwrap().metadata["position"] == 6,
        "vendor position dropped on edit"
    );
    let prefs = &s.lib.settings;
    ensure!(prefs.sampler_presets[0].params.seed == Some(-9));
    ensure!(
        prefs.prompt_presets[0].macros["season"] == "冬季"
            && prefs.prompt_presets[0].stop_strings.len() == 2
    );
    ensure!(s.lib.characters[0].tags == ["学者", "历史"]);
    s.edit(Edit::Rule, "", w, cx);
    let editor = s.editor.as_ref().unwrap();
    editor.type_in("name", "bad regex", w, cx)?;
    editor.type_in("pattern", "(", w, cx)?;
    s.save_editor(w, cx);
    ensure!(s.editor.as_ref().is_some_and(|e| !e.error.is_empty()));
    ensure!(
        !s.can_exit(w, cx) && s.dialog.active(),
        "dirty form must guard against closing the window"
    );
    s.answer(false, w, cx);
    s.close_editor(w, cx);

    let secret = "not-a-real-credential";
    let profile = edit(
        s,
        Edit::Profile,
        "",
        &[
            ("name", "Example"),
            ("base_url", "https://example.invalid/v1"),
            ("api_key", secret),
            ("model", "offline-fixture"),
        ],
        w,
        cx,
    )?;
    s.edit(Edit::Profile, &profile, w, cx);
    s.editor
        .as_ref()
        .unwrap()
        .type_in("base_url", "https://other.invalid/v1", w, cx)?;
    s.save_editor(w, cx);
    ensure!(
        s.editor.as_ref().is_some_and(|e| !e.error.is_empty()),
        "credential unexpectedly followed a new endpoint"
    );
    s.close_editor(w, cx);
    s.edit(Edit::Profile, &profile, w, cx);
    let form = s.editor.as_mut().unwrap();
    form.duplicate(w, cx);
    let id = form.doc["id"].as_str().unwrap().to_owned();
    ensure!(id != profile);
    s.save_editor(w, cx);
    ensure!(
        s.editor.is_none() && s.lib.settings.profile(Some(&id)).api_key.is_empty(),
        "duplicate inherited key"
    );
    created.push((Edit::Profile, profile));
    created.push((Edit::Profile, id));
    for (kind, id) in created.into_iter().rev() {
        s.remove(kind, &id, "fixture", w, cx);
        s.answer(true, w, cx);
    }
    s.world_key = world;
    ensure!(
        s.lib.settings == old.library.settings
            && s.lib.entries == old.library.entries
            && s.lib.characters == old.library.characters
            && s.lib.worlds == old.library.worlds,
        "test edits leaked"
    );
    s.store.as_ref().unwrap().flush()?;
    s.notice.clear();
    Ok(())
}
