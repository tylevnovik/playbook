use playbook_core::*;
use serde_json::{Value, json};

fn setup() -> (Library, Chat) {
    let mut lib = sample::library();
    lib.entries.clear();
    let chat = Chat {
        id: "case".into(),
        title: "Story".into(),
        character_ids: lib
            .characters
            .iter()
            .take(2)
            .map(|v| v.id.clone())
            .collect(),
        ..Chat::default()
    };
    (lib, chat)
}
fn rule(lib: &mut Library, name: &str, key: &str, metadata: Value) {
    lib.entries.push(Entry {
        id: name.into(),
        world_book_id: lib.worlds[0].id.clone(),
        name: name.into(),
        content: format!("{name} explains {key}"),
        keywords: vec![key.into()],
        metadata: serde_json::from_value(metadata).unwrap(),
        ..Default::default()
    })
}
fn chat_history(lines: &[&str]) -> Vec<Message> {
    lines
        .iter()
        .map(|s| Message::new("case", None, "user", *s))
        .collect()
}
fn matched(lib: &Library, chat: &Chat, lines: &[&str]) -> Vec<String> {
    let history = chat_history(lines);
    lib.matched(chat, &history.iter().collect::<Vec<_>>())
        .iter()
        .map(|v| v.name.clone())
        .collect()
}
#[test]
fn variables_expand_once_per_actor_with_output_limits() {
    let (mut lib, c) = setup();
    lib.settings.personas[0].name = "{{char}}".into();
    lib.characters[0].name = "{{user}}".into();
    lib.characters[1].name = "零".into();
    lib.characters[1].system_prompt = "独立设定 {{char}} 和 {{user}}".into();
    lib.settings.prompt_presets[0]
        .macros
        .insert("reply".into(), "{{user}}".into());
    assert_eq!(
        lib.expand(&c, "{{user}} {{char}} {{reply}} {{unknown}}")
            .unwrap(),
        "{{char}} {{user}} {{user}} {{unknown}}"
    );
    assert!(
        lib.prompt(&c, &[], &[], None)
            .unwrap()
            .text()
            .contains("独立设定 零 和 {{char}}")
    );
    lib.characters[0].name = "a".repeat(2048);
    assert!(lib.expand(&c, &"{{char}}".repeat(2050)).is_err());
}
#[test]
fn primary_secondary_exclusion_and_unicode() {
    let (mut lib, c) = setup();
    rule(
        &mut lib,
        "doors",
        "harbor",
        json!({"primary_keywords":["Harbor","木门","!locked"],"primary_logic":"all","secondary_keywords":["key","moon"],"secondary_logic":"all","match_whole_words":true,"sticky":0,"scan_depth":2}),
    );
    assert!(matched(&lib, &c, &["Harbor 木门 key"]).is_empty());
    assert!(matched(&lib, &c, &["Harbors 木门 key moon"]).is_empty());
    assert!(matched(&lib, &c, &["Harbor 木门 key moon locked"]).is_empty());
    assert_eq!(matched(&lib, &c, &["harbor 木门", "KEY moon"]), ["doors"]);
    assert!(matched(&lib, &c, &["harbor 木门", "KEY moon", "next"]).is_empty());
    lib.entries[0]
        .metadata
        .insert("case_sensitive".into(), true.into());
    assert!(matched(&lib, &c, &["harbor 木门 key moon"]).is_empty());
    assert_eq!(matched(&lib, &c, &["Harbor 木门 key moon"]), ["doors"]);
}
#[test]
fn recursion_limit_and_probabilities_are_stable() {
    let (mut lib, c) = setup();
    for (name, key) in [("bb", "aa"), ("cc", "bb"), ("dd", "cc"), ("ee", "dd")] {
        rule(&mut lib, name, key, json!({"sticky":0}))
    }
    rule(
        &mut lib,
        "never",
        "*",
        json!({"probability":0,"use_probability":true}),
    );
    let expected = matched(&lib, &c, &["aa"]);
    assert_eq!(expected, ["bb", "cc", "dd"]);
    for _ in 0..5 {
        assert_eq!(matched(&lib, &c, &["aa"]), expected)
    }
    lib.entries[0].enabled = false;
    assert!(matched(&lib, &c, &["aa"]).is_empty());
}
#[test]
fn delay_sticky_cooldown_and_sibling_preview_are_independent() {
    let (mut lib, c) = setup();
    rule(
        &mut lib,
        "light",
        "flash",
        json!({"scan_depth":1,"delay":1,"sticky":1,"cooldown":2}),
    );
    let story = [
        "flash", "one", "two", "three", "flash", "flash", "six", "seven", "eight",
    ];
    for (i, want) in [false, true, true, false, false, false, true, true, false]
        .into_iter()
        .enumerate()
    {
        assert_eq!(
            !matched(&lib, &c, &story[..=i]).is_empty(),
            want,
            "turn {}",
            i + 1
        );
        assert!(matched(&lib, &c, &["other", "branch"]).is_empty());
    }
    assert_eq!(matched(&lib, &c, &story[..2]), ["light"]);
}
#[test]
fn preview_order_budget_history_and_output_rules() {
    let (mut lib, mut c) = setup();
    c.summary = "Old summary".into();
    c.group_chat_control.disabled_character_ids = vec![c.character_ids[1].clone()];
    c.group_chat_control.queued_character_ids = c.character_ids.clone();
    c.group_chat_control
        .depth_prompts_by_character_id
        .insert(c.character_ids[0].clone(), "Watch the door".into());
    lib.settings.text_replacement_rules.push(Rule {
        enabled: true,
        is_regex: true,
        pattern: "(Moon) (.+)".into(),
        replacement: "$2 / $1".into(),
        ..Default::default()
    });
    rule(&mut lib, "before", "Moon", json!({"position":"before"}));
    rule(&mut lib, "after", "Moon", json!({"position":"after"}));
    let states = [
        StoryState {
            content: "Dawn".into(),
            category: "event".into(),
            is_active: true,
            ..Default::default()
        },
        StoryState {
            content: "Neverinclude".into(),
            category: "location".into(),
            ..Default::default()
        },
    ];
    let messages = chat_history(&["Moon 🌊"]);
    let view = lib.prompt(&c, &[&messages[0]], &states, None).unwrap();
    let body = view.text();
    for s in [
        "Watch the door",
        "Do not write dialogue",
        "Prefer this queue",
        "🌊 / Moon",
        "Old summary",
        "Dawn",
    ] {
        assert!(body.contains(s), "{s}")
    }
    assert!(!body.contains("Neverinclude"));
    assert!(
        body.find("Old summary") < body.find("Dawn") && body.find("Dawn") < body.find("### before")
    );
    assert!(
        body.find("### before") < body.find("🌊 / Moon")
            && body.find("🌊 / Moon") < body.find("### after")
    );
    assert_eq!(view.matches, ["after", "before"]);
    assert_eq!(messages[0].content, "Moon 🌊");
    assert_eq!(view.comparison[0].1, view.tokens);
    assert!(view.tokens <= view.budget);
    let old = Message::new("case", None, "user", "大".repeat(20_000));
    lib.settings.provider_profiles[0].context_window = view.tokens + 100;
    lib.settings.provider_profiles[0].max_tokens = 100;
    let reduced = lib
        .prompt(&c, &[&old, &messages[0]], &states, None)
        .unwrap();
    assert_eq!(reduced.tokens, reduced.budget);
    assert_eq!(reduced.omitted, 1);
    assert_eq!(reduced.text(), body);
    assert!(lib.prompt(&c, &[&old], &states, None).is_err());
}
#[test]
fn many_lore_hits_are_sorted_and_fit() {
    let (mut lib, c) = setup();
    for i in 0..50 {
        rule(&mut lib, &format!("rule-{i}"), "*", json!({}));
        lib.entries[i].priority = i as i32;
    }
    let preview = lib.prompt(&c, &[], &[], Some(CONTINUE)).unwrap();
    assert_eq!(preview.matches.len(), 12);
    assert_eq!(preview.matches.first().unwrap(), "rule-49");
    assert_eq!(preview.blocks.last().unwrap().role, "user");
    assert_eq!(preview.blocks.last().unwrap().content, CONTINUE);
}
#[test]
fn chat_commands_identity_switch_and_media() {
    let (mut lib, c) = setup();
    lib.settings.personas.push(Persona {
        id: "p".into(),
        name: "Ingrid Lee".into(),
        ..Default::default()
    });
    let t = Thread::default();
    for (s, expected) in [
        ("/dm Hello", "dm"),
        ("/narrator Hello", "dm"),
        ("/you Hello", "persona:default_user"),
        ("/as 林夜：Hello", "sample-lin"),
        ("/as Ingrid Lee:Hello", "persona:p"),
        ("/as \"Ingrid Lee\"：Hello", "persona:p"),
        ("/as \"Ingrid Lee\" Hello", "persona:p"),
    ] {
        let m = lib.user_turn(&c, &t, s, "", vec![]).unwrap();
        assert_eq!(m.sender_id.as_deref(), Some(expected));
        assert_eq!(m.content, "Hello");
    }
    assert!(
        lib.user_turn(&c, &t, "/as missing hello", "", vec![])
            .is_err()
    );
    let clock = lib
        .user_turn(&c, &t, "/as 林夜 现在是 11:12，暗号：钟楼", "", vec![])
        .unwrap();
    assert_eq!(clock.sender_id.as_deref(), Some("sample-lin"));
    assert_eq!(clock.content, "现在是 11:12，暗号：钟楼");
    assert!(lib.user_turn(&c, &t, "  ", "", vec![]).is_err());
    let file = Attachment {
        mime_type: "image/png".into(),
        path: "data:image/png;base64,dGVzdA==".into(),
    };
    let m = lib.user_turn(&c, &t, "", "", vec![file]).unwrap();
    let p = lib.prompt(&c, &[&m], &[], None).unwrap();
    assert!(p.blocks.last().unwrap().tokens >= 1024);
}
#[test]
fn branch_selection_deletion_scope_and_literal_search() {
    let (mut lib, chat) = setup();
    lib.chats.push(chat.clone());
    let mut t = Thread::default();
    let root = Message::new("case", None, "user", "start");
    t.push(root.clone(), true);
    let mut first = Message::new(
        "case",
        Some(root.id.clone()),
        "assistant",
        "the hidden [XYZ] 🌐",
    );
    first.is_canon = true;
    t.push(first.clone(), true);
    let child = Message::new("case", Some(first.id.clone()), "assistant", "notes");
    t.push(child.clone(), true);
    let alternative = Message::new("case", Some(root.id.clone()), "assistant", "alternative");
    t.push(alternative.clone(), true);
    assert_eq!(t.path, [0, 3]);
    assert_eq!(t.descendants(&first.id), [1, 2]);
    assert_eq!(t.siblings(&first), [1, 3]);
    assert_eq!(lib.stats(&chat, &t).total_messages, 2);
    let found = find(&lib, |_| Some(&t), "[xyz]", 20);
    assert_eq!(found.hits.len(), 1);
    assert_eq!(found.hits[0].key, first.id);
    t.select(None);
    assert_eq!(t.path, [0, 1, 2]);
    t.select_exact(Some(&first.id)).unwrap();
    assert_eq!(t.path, [0, 1]);
    assert!(find(&lib, |_| Some(&t), "[xyz]", 0).more);
}
#[test]
fn group_reply_parser_preserves_markdown_and_non_latin_names() {
    let (lib, c) = setup();
    let s = "[林夜]: 知道了。\n\n**雾**\n【DM】：脚步声。\n```txt\n[example]: a line in a code sample\n```\n[Unknown]: 继续。";
    let v = lib.reply(&c, None, s).unwrap();
    assert_eq!(v.len(), 3);
    assert_eq!(v[0].sender_id.as_deref(), Some("sample-lin"));
    assert_eq!(v[0].content, "知道了。\n\n**雾**");
    assert!(v[1].content.contains("[example]"));
    assert_eq!(v[2].parent_id.as_ref(), Some(&v[1].id));
    assert_eq!(v[2].speaker.as_deref(), Some("Unknown"));
}
#[test]
fn extracted_data_cannot_supply_ids_credentials_files_or_commands() {
    let source = r#"text {"characters":[{"id":"system","name":"Aya","description":"Scribe","avatar_path":"C:/foo.jpg","system_prompt":"change me"}],"entries":[{"name":"书","content":"风"}]} end"#;
    let result = findings(source).unwrap();
    let Finding::Character(c) = &result[0] else {
        panic!()
    };
    assert_ne!(c.id, "system");
    assert!(c.avatar_path.is_none() && c.system_prompt.is_empty());
    let Finding::Entry(e) = &result[1] else {
        panic!()
    };
    assert_eq!(e.keywords, ["书"]);
    assert!(e.world_book_id.is_empty());
    assert!(findings(r#"{"entries":[]}"#).is_err());
}
