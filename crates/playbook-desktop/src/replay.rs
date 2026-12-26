//! Real hit targets and keyboard events in an isolated D3D11 test window.
use super::*;
mod exchange;
mod forms;
mod mock;
use anyhow::{Context as _, Result, ensure};
use glass::capture;
use std::path::PathBuf;

pub fn run(out: PathBuf) {
    let temp = tempfile::tempdir().expect("test data directory");
    let session =
        persistence::Session::open(temp.path().to_owned()).expect("isolated test session");
    let endpoint = mock::Endpoint::start().expect("loopback test endpoint");
    let settings = Settings {
        mode: Mode::Light,
        motion: Motion::Reduced,
        ..Default::default()
    };
    capture::run_with_config(
        settings,
        WINDOW,
        move |w, cx| session.attach(w, cx),
        async move |h, view, cx| {
            capture::fresh_output(&out)?;
            let click = |name: &str, index, cx: &mut AsyncApp| {
                capture::checked_click(h, name, index, (18., 18.), cx)
            };
            let key = |name, cx: &mut AsyncApp| {
                cx.update(|cx| h.update(cx, |_, w, cx| capture::key(name, w, cx)))?
            };
            let frame = |name: &str, cx: &mut AsyncApp| {
                capture::settle(h, cx)?;
                capture::save_frame(h, out.join(format!("{name}.png")), cx)
            };
            let fill = |path: &str, val: &str, cx: &mut AsyncApp| {
                cx.update(|cx| {
                    h.update(cx, |_, w, cx| -> Result<()> {
                        let view = view.clone();
                        view.update(cx, |s, cx| {
                            s.editor
                                .as_ref()
                                .context("editor missing")?
                                .type_in(path, val, w, cx)
                        })
                    })
                })?
            };
            let open = |kind: Edit, id: &str, cx: &mut AsyncApp| {
                cx.update(|cx| {
                    h.update(cx, |_, w, cx| {
                        view.update(cx, |s, cx| s.edit(kind, id, w, cx))
                    })
                })
            };
            cx.background_executor()
                .timer(std::time::Duration::from_millis(400))
                .await;
            frame("desk-light", cx)?;
            click("guide", 0, cx)?;
            frame("guide", cx)?;
            ensure!(cx.update(|cx| view.read(cx).page == Page::Guide));
            click("guide-back", 0, cx)?;
            ensure!(cx.update(|cx| view.read(cx).page == Page::Desk));
            click("theme", 0, cx)?;
            frame("desk-dark", cx)?;
            click("theme", 0, cx)?;
            cx.update(|cx| {
                h.update(cx, |_, w, cx| {
                    view.update(cx, |s, cx| forms::exercise(s, w, cx))
                })
            })??;
            capture::settle(h, cx)?;
            click("new", 0, cx)?;
            frame("new-chat", cx)?;
            fill("title", "线索 · 午夜钟声", cx)?;
            click("option-character_ids-0", 0, cx)?;
            click("option-character_ids-1", 0, cx)?;
            click("option-world_book_ids-0", 0, cx)?;
            frame("group", cx)?;
            click("draft-tabs", 2, cx)?;
            fill(
                "group_chat_control/depth_prompts_by_character_id/sample-lin",
                "先说暗号",
                cx,
            )?;
            click("draft-tabs", 3, cx)?;
            click("draft-tabs", 2, cx)?;
            click("save", 0, cx)?;
            ensure!(
                cx.update(|cx| view.read(cx).lib.chats.first().is_some_and(|c| c
                    .group_chat_control
                    .depth_prompts_by_character_id
                    .get("sample-lin")
                    .is_some_and(|d| d == "先说暗号")
                    && !c
                        .group_chat_control
                        .depth_prompts_by_character_id
                        .contains_key("sample-carter"))),
                "changing tabs lost a depth prompt"
            );
            ensure!(
                cx.update(|cx| view
                    .read(cx)
                    .lib
                    .chats
                    .first()
                    .is_some_and(|v| v.title == "线索 · 午夜钟声"
                        && v.character_ids.len() == 2
                        && v.world_book_ids.len() == 1)),
                "failed to commit new group"
            );
            let first = cx.update(|cx| view.read(cx).chat_key.clone());
            let update = |f: fn(&mut Studio, &mut Window, &mut Context<Studio>),
                          cx: &mut AsyncApp| {
                cx.update(|cx| h.update(cx, |_, w, cx| view.update(cx, |s, cx| f(s, w, cx))))
            };
            let type_line = |val: &str, cx: &mut AsyncApp| {
                cx.update(|cx| {
                    h.update(cx, |_, w, cx| {
                        let writer = view.read(cx).writer.clone();
                        writer.update(cx, |input, cx| {
                            // set_value is for loading a draft and suppresses Change. Exercise the edit path.
                            input.set_selected_range(0..input.value().len(), cx);
                            input.replace(val, w, cx);
                        });
                        w.focus(&writer.focus_handle(cx), cx)
                    })
                })
            };
            macro_rules! state {
                ($check:expr) => {
                    cx.update(|cx| {
                        let s = view.read(cx);
                        ($check)(s)
                    })
                };
            }
            macro_rules! wait_for {
                ($name:literal,$check:expr) => {{
                    let start = std::time::Instant::now();
                    while !state!($check) {
                        ensure!(
                            start.elapsed().as_secs() < 12,
                            "Timeout during {} · {:?}",
                            $name,
                            state!(|s: &Studio| s.room.error.clone())
                        );
                        cx.background_executor()
                            .timer(std::time::Duration::from_millis(22))
                            .await;
                    }
                    capture::settle(h, cx)?;
                }};
            }
            capture::settle(h, cx)?;
            frame("conversation", cx)?;
            type_line("/dm 档案馆的灯光突然熄灭了。", cx)?;
            capture::settle(h, cx)?;
            click("record", 0, cx)?;
            ensure!(
                state!(|s: &Studio| s
                    .thread
                    .last()
                    .is_some_and(|m| m.sender_id.as_deref() == Some("dm"))),
                "Add only failed"
            );
            click("story", 0, cx)?;
            click("add-state", 0, cx)?;
            fill("content", "所有钟表停在十一点。", cx)?;
            click("save", 0, cx)?;
            ensure!(
                state!(|s: &Studio| s.thread.states.len() == 1 && s.thread.states[0].is_active),
                "state editor"
            );
            frame("story", cx)?;
            click("toggle-state", 0, cx)?;
            ensure!(state!(|s: &Studio| !s.thread.states[0].is_active));
            capture::settle(h, cx)?;
            click("toggle-state", 0, cx)?;
            ensure!(state!(|s: &Studio| s.thread.states[0].is_active));
            click("close-panel", 0, cx)?;
            type_line("林夜，能告诉我档案馆的暗号吗？", cx)?;
            capture::settle(h, cx)?;
            key("f1", cx)?;
            capture::settle(h, cx)?;
            ensure!(state!(|s: &Studio| s.page == Page::Guide));
            key("f1", cx)?;
            capture::settle(h, cx)?;
            cx.update(|cx| {
                h.update(cx, |_, w, cx| {
                    let s = view.read(cx);
                    ensure!(
                        s.page == Page::Conversation
                            && s.writer.focus_handle(cx).is_focused(w)
                            && s.writer.read(cx).value().contains("暗号")
                    );
                    Ok::<_, anyhow::Error>(())
                })
            })??;
            capture::settle(h, cx)?;
            click("send", 0, cx)?;
            ensure!(
                cx.update(|cx| !view.read(cx).writer.read(cx).value().is_empty()
                    && view.read(cx).room.runs.is_empty()),
                "draft lost without credentials"
            );
            click("preview", 0, cx)?;
            ensure!(
                state!(|s: &Studio| s
                    .room
                    .preview
                    .as_ref()
                    .is_some_and(|p| p.text().contains("所有钟表") && p.text().contains("暗号"))),
                "prompt did not include state and draft"
            );
            frame("preview", cx)?;
            type_line("林夜，档案馆的暗号是否变了？", cx)?;
            wait_for!("refreshing the prompt after typing", |s: &Studio| s
                .room
                .preview
                .as_ref()
                .is_some_and(|p| p.text().contains("是否变了")));
            click("close-panel", 0, cx)?;
            click("settings", 0, cx)?;
            frame("model-profiles", cx)?;
            click("pref-official_openai", 0, cx)?;
            frame("model-form", cx)?;
            fill("base_url", &endpoint.url, cx)?;
            fill("model", "harbor-local", cx)?;
            click("draft-tabs", 1, cx)?;
            fill("temperature", "0.68", cx)?;
            click("draft-tabs", 2, cx)?;
            fill("logit_bias", "75=1.25", cx)?;
            click("draft-tabs", 3, cx)?;
            fill("tools_json", "bad", cx)?;
            click("save", 0, cx)?;
            ensure!(state!(|s: &Studio| s
                .editor
                .as_ref()
                .is_some_and(|e| !e.error.is_empty())));
            fill("tools_json", "", cx)?;
            click("save", 0, cx)?;
            ensure!(
                state!(|s: &Studio| s.editor.is_none()
                    && s.lib.settings.profile(None).local()
                    && s.lib.settings.profile(None).params.temperature == Some(0.68)),
                "model not saved"
            );
            update(|s, _, cx| s.probe("official_openai", true, cx), cx)?;
            wait_for!("model catalog", |s: &Studio| s.pending_profile.is_none());
            ensure!(state!(|s: &Studio| s
                .lib
                .settings
                .model_catalog_snapshots
                .first()
                .is_some_and(|v| v.entries.len() == 2)));
            update(|s, _, cx| s.probe("official_openai", false, cx), cx)?;
            wait_for!("connection", |s: &Studio| s.pending_profile.is_none());
            for (sec, label) in [
                (Section::Personas, "identities"),
                (Section::Presets, "presets"),
                (Section::Samplers, "samplers"),
                (Section::Quick, "quick"),
                (Section::Rules, "rules"),
                (Section::Appearance, "appearance"),
                (Section::Data, "backup"),
            ] {
                click(&format!("settings-{sec:?}"), 0, cx)?;
                ensure!(state!(|s: &Studio| s.section == sec));
                frame(label, cx)?;
            }
            for (ix, page, label) in [
                (1, Page::Chats, "chats"),
                (2, Page::Characters, "characters"),
                (3, Page::Worlds, "worlds"),
                (5, Page::Media, "media"),
                (4, Page::Extract, "extract"),
            ] {
                click("sections", ix, cx)?;
                ensure!(
                    state!(|s: &Studio| s.page == page),
                    "navigation failed: {page:?}"
                );
                frame(label, cx)?;
            }
            update(
                |s, w, cx| {
                    s.extract.input.update(cx, |input, cx| {
                        input.set_value("日落后的灯塔上，报务员艾琳看见了逆流的灰潮。", w, cx)
                    });
                    s.extract
                        .book
                        .update(cx, |input, cx| input.set_value("灯塔札记", w, cx));
                },
                cx,
            )?;
            capture::settle(h, cx)?;
            click("extract", 0, cx)?;
            wait_for!("extracting", |s: &Studio| s.extract.job.is_none());
            ensure!(
                state!(|s: &Studio| s.extract.result.len() == 2 && s.lib.characters.len() == 3),
                "review before saving"
            );
            frame("extraction", cx)?;
            // Start a second extraction and immediately try to replace its
            // input from the open chat. The response must keep its own source.
            update(
                |s, w, cx| {
                    s.start_extraction(cx);
                    assert!(s.extract.job.is_some());
                    s.extract_current(w, cx);
                    assert_eq!(
                        s.extract.input.read(cx).value().as_ref(),
                        s.extract.result_source.as_str()
                    );
                },
                cx,
            )?;
            wait_for!("repeat extraction", |s: &Studio| s.extract.job.is_none());
            update(
                |s, w, cx| {
                    s.notice.clear();
                    s.extract
                        .input
                        .update(cx, |input, cx| input.set_value("码头平静下来。", w, cx));
                    // Keep only the actor selected, then remove the destination.
                    s.extract.result[1].0 = false;
                    let id = pb::id();
                    s.lib.worlds.push(pb::World {
                        id: id.clone(),
                        name: "Temporary".into(),
                        ..Default::default()
                    });
                    s.extract.target = id.clone();
                    s.remove(Edit::World, &id, "Temporary", w, cx);
                    s.answer(true, w, cx);
                    s.notice.clear();
                },
                cx,
            )?;
            ensure!(state!(
                |s: &Studio| s.extract.target.is_empty() && !s.extract.error.is_empty()
            ));
            frame("extract-review", cx)?;
            update(|s, _, _| s.extract.target = "removed".into(), cx)?;
            capture::settle(h, cx)?;
            click("import-selected", 0, cx)?;
            ensure!(state!(|s: &Studio| s.extract.target.is_empty()
                && s.lib.characters.len() == 3
                && s.extract.result.len() == 2));
            update(
                |s, w, cx| {
                    s.extract.result[1].0 = true;
                    let source = s.extract.result_source.clone();
                    s.extract
                        .input
                        .update(cx, |input, cx| input.set_value(source, w, cx));
                },
                cx,
            )?;
            capture::settle(h, cx)?;
            click("import-selected", 0, cx)?;
            ensure!(
                state!(|s: &Studio| s.lib.characters.len() == 4
                    && s.lib.entries.len() == 7
                    && s.lib.worlds.len() == 3),
                "commit extraction"
            );
            update(|s, w, cx| s.open_chat(s.chat_key.clone(), w, cx), cx)?;
            ensure!(
                cx.update(|cx| view.read(cx).writer.read(cx).value().contains("暗号")),
                "switch lost draft"
            );
            capture::settle(h, cx)?;
            click("send", 0, cx)?;
            wait_for!("generating", |s: &Studio| s.room.runs.is_empty());
            ensure!(
                state!(|s: &Studio| s
                    .thread
                    .last()
                    .is_some_and(|m| m.content.starts_with("潮水"))),
                "generation failed: {:?}",
                state!(|s: &Studio| s.room.error.clone())
            );
            frame("dialogue", cx)?;
            // A result arriving while chat settings are open must survive an
            // unrelated form save, but must never overwrite an actual edit.
            open(Edit::Chat, &first, cx)?;
            update(|s, _, cx| s.summarize(cx), cx)?;
            wait_for!("summary", |s: &Studio| s.room.runs.is_empty());
            ensure!(state!(|s: &Studio| s
                .lib
                .chat(&s.chat_key)
                .unwrap()
                .summary
                .contains("旧码头")));
            click("save", 0, cx)?;
            ensure!(state!(|s: &Studio| s.editor.is_none()
                && s.lib.chat(&s.chat_key).unwrap().summary.contains("旧码头")));
            update(
                |s, _, cx| {
                    s.summarize(cx);
                    s.lib
                        .chats
                        .iter_mut()
                        .find(|c| c.id == s.chat_key)
                        .unwrap()
                        .summary = "亲笔修订的摘要".into();
                    s.current_room(false);
                },
                cx,
            )?;
            wait_for!("late summary after edit", |s: &Studio| s
                .room
                .runs
                .is_empty());
            ensure!(state!(|s: &Studio| s
                .lib
                .chat(&s.chat_key)
                .unwrap()
                .summary
                == "亲笔修订的摘要"
                && s.room.error.contains_key(&s.chat_key)));
            update(
                |s, _, cx| {
                    s.retry(cx);
                    s.thread.path.pop();
                    s.room.reset(s.thread.path.len() + 1);
                },
                cx,
            )?;
            wait_for!("late summary after branch change", |s: &Studio| s
                .room
                .runs
                .is_empty());
            ensure!(state!(|s: &Studio| s
                .lib
                .chat(&s.chat_key)
                .unwrap()
                .summary
                == "亲笔修订的摘要"
                && s.room.error.contains_key(&s.chat_key)));
            update(
                |s, _, cx| {
                    s.thread.select(None);
                    s.retry(cx);
                },
                cx,
            )?;
            wait_for!("summary on restored branch", |s: &Studio| s
                .room
                .runs
                .is_empty());
            ensure!(state!(|s: &Studio| s
                .lib
                .chat(&s.chat_key)
                .unwrap()
                .summary
                .contains("旧码头")
                && !s.room.error.contains_key(&s.chat_key)));
            update(
                |s, _, cx| s.regenerate(&s.thread.last().unwrap().id.clone(), cx),
                cx,
            )?;
            wait_for!("new reply", |s: &Studio| s.room.runs.is_empty());
            let branch = state!(|s: &Studio| s.thread.active().rev().nth(1).unwrap().id.clone());
            ensure!(state!(|s: &Studio| s
                .thread
                .siblings(s.thread.message(&branch).unwrap())
                .len()
                == 2));
            open(Edit::Rewrite, &branch, cx)?;
            fill("instruction", "用环境描写替代人物对白", cx)?;
            fill("text", "【前文】🌊这是一段待替换的话。【后文】", cx)?;
            cx.update(|cx| {
                view.update(cx, |s, cx| {
                    s.editor.as_ref().unwrap().select_text(
                        "text",
                        "【前文】🌊".len().."【前文】🌊这是一段待替换的话。".len(),
                        cx,
                    )
                })
            })?;
            frame("rewrite-selection", cx)?;
            capture::settle(h, cx)?;
            click("save", 0, cx)?;
            wait_for!("rewrite", |s: &Studio| s.room.runs.is_empty());
            ensure!(
                state!(|s: &Studio| s.thread.last().unwrap().content
                    == "【前文】🌊风吹开了信封的一角。【后文】"),
                "rewrite did not preserve selection boundaries: {:?}",
                state!(|s: &Studio| s.thread.last().unwrap().content.clone())
            );
            let previous = state!(|s: &Studio| s.thread.last().unwrap().id.clone());
            open(Edit::Rewrite, &previous, cx)?;
            update(
                |s, _, cx| {
                    s.change("action", serde_json::json!("append"), cx);
                    s.editor
                        .as_ref()
                        .unwrap()
                        .select_text(
                            "text",
                            "【前文】🌊".len().."【前文】🌊风吹开了信封的一角。".len(),
                            cx,
                        )
                        .unwrap()
                },
                cx,
            )?;
            capture::settle(h, cx)?;
            click("save", 0, cx)?;
            wait_for!("append after selection", |s: &Studio| s
                .room
                .runs
                .is_empty());
            ensure!(state!(|s: &Studio| s.thread.last().unwrap().content
                == "【前文】🌊风吹开了信封的一角。海风正暖。【后文】"));
            update(
                |s, _, cx| {
                    s.room.compare = s.thread.last().unwrap().id.clone();
                    s.show_panel(chat::Panel::Branches, cx)
                },
                cx,
            )?;
            frame("branches", cx)?;
            click("close-panel", 0, cx)?;
            update(|s, _, cx| s.show_panel(chat::Panel::Stats, cx), cx)?;
            frame("stats", cx)?;
            click("close-panel", 0, cx)?;
            type_line("等待取消", cx)?;
            capture::settle(h, cx)?;
            click("send", 0, cx)?;
            wait_for!("streaming", |s: &Studio| s
                .room
                .runs
                .values()
                .any(|r| !r.partial.is_empty()));
            frame("stream", cx)?;
            click("stop", 0, cx)?;
            ensure!(state!(|s: &Studio| s.room.runs.is_empty()
                && s.thread.last().unwrap().content == "等待取消"));
            type_line("测试断流", cx)?;
            capture::settle(h, cx)?;
            key("ctrl-enter", cx)?;
            wait_for!("interrupted stream", |s: &Studio| s.room.runs.is_empty());
            ensure!(state!(|s: &Studio| s.room.error.contains_key(&s.chat_key)
                && s.thread.last().unwrap().content == "测试断流"));
            frame("interrupted", cx)?;
            type_line("后台写作", cx)?;
            capture::settle(h, cx)?;
            click("send", 0, cx)?;
            ensure!(state!(|s: &Studio| s.room.runs.contains_key(&first)));
            update(|s, w, cx| s.begin(vec![], w, cx), cx)?;
            type_line("留在第二间的草稿", cx)?;
            wait_for!("background generation", |s: &Studio| s.room.runs.is_empty());
            wait_for!("draft autosave", |s: &Studio| !s.room.draft_changed);
            ensure!(state!(|s: &Studio| s.thread.messages.is_empty()
                && s.history[&first]
                    .last()
                    .unwrap()
                    .content
                    .starts_with("潮水")));
            cx.update(|cx| {
                h.update(cx, |_, w, cx| {
                    view.update(cx, |s, cx| s.open_chat(first.clone(), w, cx))
                })
            })?;
            ensure!(cx.update(|cx| view.read(cx).writer.read(cx).value().is_empty()));
            ensure!(
                state!(|s: &Studio| s
                    .history
                    .values()
                    .any(|t| t.draft.text == "留在第二间的草稿")),
                "room draft not captured"
            );
            cx.update(|cx| view.read(cx).store.as_ref().unwrap().flush())?;
            let on_disk = pb::Database::read_backup(&temp.path().join(pb::DATABASE))?;
            ensure!(
                on_disk
                    .threads
                    .values()
                    .any(|t| t.draft.text == "留在第二间的草稿")
            );
            ensure!(
                on_disk.threads[&first].draft.is_empty(),
                "sent draft persisted"
            );
            frame("story-final", cx)?;
            key("ctrl-k", cx)?;
            update(
                |s, w, cx| s.search.update(cx, |v, cx| v.set_value("突然熄灭", w, cx)),
                cx,
            )?;
            capture::settle(h, cx)?;
            click("result-Message-0", 0, cx)?;
            ensure!(state!(|s: &Studio| s.room.highlight.as_ref().is_some_and(
                |id| s
                    .thread
                    .message(id)
                    .is_some_and(|m| m.content.contains("突然熄灭"))
            )));
            frame("message-location", cx)?;
            click("latest", 0, cx)?;
            ensure!(state!(|s: &Studio| s.room.highlight.is_none()));
            click("theme", 0, cx)?;
            frame("chat-dark", cx)?;
            click("theme", 0, cx)?;
            exchange::media(h, &view, cx, &out, temp.path())?;
            open(Edit::Character, "sample-lin", cx)?;
            frame("character-form", cx)?;
            fill("name", "临时修改", cx)?;
            key("escape", cx)?;
            ensure!(
                cx.update(|cx| view.read(cx).editor.as_ref().is_some_and(|e| e.discarding)),
                "dirty draft should prompt before discarding"
            );
            key("escape", cx)?;
            ensure!(cx.update(|cx| view.read(cx).editor.is_none()
                && view.read(cx).lib.character("sample-lin").unwrap().name == "林夜"));
            capture::resize(h, WINDOW.min_size, cx).await?;
            open(Edit::Entry, "sample-harbor-1", cx)?;
            frame("entry-compact", cx)?;
            click("draft-tabs", 2, cx)?;
            frame("timing-compact", cx)?;
            let scroll = cx.update(|cx| view.read(cx).editor.as_ref().unwrap().scroll.clone());
            ensure!(scroll.max_offset().y > px(1.));
            scroll.set_offset(point(px(0.), -scroll.max_offset().y));
            frame("timing-last", cx)?;
            click("draft-tabs", 0, cx)?;
            ensure!(scroll.offset().y == px(0.));
            click("draft-tabs", 2, cx)?;
            fill("metadata/sticky", "-1", cx)?;
            click("save", 0, cx)?;
            ensure!(cx.update(|cx| {
                view.read(cx)
                    .editor
                    .as_ref()
                    .is_some_and(|e| !e.error.is_empty())
            }));
            fill("metadata/sticky", "5", cx)?;
            click("save", 0, cx)?;
            ensure!(cx.update(
                |cx| view.read(cx).lib.entry("sample-harbor-1").unwrap().metadata["sticky"] == 5
            ));
            key("ctrl-k", cx)?;
            cx.update(|cx| {
                h.update(cx, |_, w, cx| {
                    let q = view.read(cx).search.clone();
                    ensure!(q.focus_handle(cx).is_focused(w));
                    q.update(cx, |s, cx| s.set_value("暗号", w, cx));
                    Ok::<_, anyhow::Error>(())
                })
            })??;
            frame("search", cx)?;
            ensure!(cx.update(|cx| view.read(cx).query == "暗号"));
            key("escape", cx)?;
            ensure!(cx.update(|cx| view.read(cx).query.is_empty()));
            frame("dialogue-compact", cx)?;
            click("profile", 0, cx)?;
            click("settings-Appearance", 0, cx)?;
            frame("appearance-compact", cx)?;
            let settings_scroll = state!(|s: &Studio| s.scroller.clone());
            ensure!(settings_scroll.max_offset().y > px(1.));
            settings_scroll.set_offset(point(px(0.), -settings_scroll.max_offset().y));
            capture::settle(h, cx)?;
            click("language", 1, cx)?;
            ensure!(state!(|s: &Studio| s.english()));
            frame("english", cx)?;
            settings_scroll.set_offset(Default::default());
            capture::settle(h, cx)?;
            click("sections", 2, cx)?;
            frame("characters-compact", cx)?;
            click("sections", 3, cx)?;
            frame("worlds-compact", cx)?;
            click("profile", 0, cx)?;
            click("settings-Models", 0, cx)?;
            frame("models-compact", cx)?;
            key("f1", cx)?;
            frame("guide-compact", cx)?;
            ensure!(state!(|s: &Studio| s.page == Page::Guide));
            key("escape", cx)?;
            ensure!(state!(|s: &Studio| s.page == Page::Settings));
            exchange::restore(h, &view, cx, &out, temp.path())?;
            cx.update(|cx| view.update(cx, |s, _| s.store.take().unwrap().flush()))?;
            let saved = pb::Database::open(temp.path())?.load()?;
            ensure!(
                saved.library.chats.len() == 2
                    && saved.library.characters.len() == 4
                    && saved.library.settings.language == "en"
            );
            ensure!(
                saved.threads[&first].states.len() == 1
                    && saved.threads[&first]
                        .last()
                        .unwrap()
                        .content
                        .starts_with("潮水")
            );
            ensure!(saved.library.entry("sample-harbor-1").unwrap().metadata["sticky"] == 5);
            ensure!(saved.library.settings.media_assets.len() == 3);
            // Render a self-contained example after closing the test database.
            // This also covers all three manual speaker commands end to end.
            capture::resize(h, WINDOW.initial_size, cx).await?;
            update(
                |s, w, cx| {
                    let mut library = pb::sample::library();
                    library.settings.media_assets = s.lib.settings.media_assets.clone();
                    library.settings.motion = "reduced".into();
                    library.settings.theme_mode = "light".into();
                    s.install_archive(
                        pb::Archive {
                            library,
                            ..Default::default()
                        },
                        w,
                        cx,
                    )
                    .unwrap();
                },
                cx,
            )?;
            capture::settle(h, cx)?;
            update(|s, w, cx| s.visit(Page::Extract, w, cx), cx)?;
            capture::settle(h, cx)?;
            click("extract-model", 0, cx)?;
            ensure!(state!(
                |s: &Studio| s.page == Page::Settings && s.section == Section::Models
            ));
            update(|s, w, cx| s.visit(Page::Desk, w, cx), cx)?;
            capture::settle(h, cx)?;
            click("hero", 0, cx)?;
            ensure!(state!(|s: &Studio| s.lib.chat(&s.chat_key).is_some_and(
                |c| c.visual.background_asset_id.as_deref() == Some(HARBOR_SCENE)
                    && c.visual.sprite_asset_ids_by_character_id["sample-lin"] == ACTOR_PORTRAIT
            ) && s
                .thread
                .last()
                .is_some_and(|m| m.content.starts_with("档案馆"))));
            frame("first-meeting", cx)?;
            click("scene-options", 0, cx)?;
            ensure!(state!(|s: &Studio| s
                .editor
                .as_ref()
                .is_some_and(|e| e.active == 3)));
            frame("scene-options", cx)?;
            click("save", 0, cx)?;
            ensure!(state!(|s: &Studio| s.editor.is_none()
                && s.lib
                    .chat(&s.chat_key)
                    .unwrap()
                    .visual
                    .background_asset_id
                    .as_deref()
                    == Some(HARBOR_SCENE)));
            update(
                |s, _, _| {
                    s.thread = Thread::default();
                    let chat = s.lib.chats.iter_mut().find(|c| c.id == s.chat_key).unwrap();
                    chat.title = "雾港旧城 · 第十二声钟".into();
                    chat.summary =
                        "三年前，档案馆的钟楼失火。昨夜，失踪的守钟人寄来了一封信。".into();
                    for (category, content) in [
                        ("location", "档案馆二楼，唯一的窗朝向码头。"),
                        ("event", "城里所有的钟都慢了十二分钟。"),
                    ] {
                        s.thread.states.push(pb::StoryState {
                            id: pb::id(),
                            chat_id: s.chat_key.clone(),
                            category: category.into(),
                            content: content.into(),
                            is_active: true,
                            updated_at: pb::now(),
                            ..Default::default()
                        });
                    }
                },
                cx,
            )?;
            for line in [
                "/user 我把信推过桌面。邮戳上印着**明天的日期**。",
                "/as 林夜 “别拆。”她按住信封的一角，“等钟敲到第十二下，再看收信人的名字。”",
                "/dm 雾气贴着玻璃升起。第十一声钟响过，墙上的指针向后退了一格。",
            ] {
                type_line(line, cx)?;
                capture::settle(h, cx)?;
                click("record", 0, cx)?;
            }
            ensure!(state!(|s: &Studio| s.thread.messages.len() == 3
                && s.thread.messages[0].role == "user"
                && s.thread.messages[1].sender_id.as_deref()
                    == Some("sample-lin")
                && s.thread.messages[2].sender_id.as_deref() == Some("dm")));
            type_line("我举起灯，想看清信纸背面的字迹。", cx)?;
            update(|s, _, _| s.notice.clear(), cx)?;
            frame("scene", cx)?;
            click("theme", 0, cx)?;
            frame("scene-dark", cx)?;
            click("story", 0, cx)?;
            frame("scene-inspector", cx)?;
            click("preview", 0, cx)?;
            ensure!(state!(|s: &Studio| s.room.preview.as_ref().is_some_and(
                |p| p.text().contains("唯一的窗") && p.text().contains("我举起灯")
            )));
            frame("scene-preview", cx)?;
            // Exercise both densities on a library large enough for three pages.
            update(
                |s, w, cx| {
                    let assets = &mut s.lib.settings.media_assets;
                    let mut picture = assets.iter().find(|m| m.kind == "gallery").unwrap().clone();
                    for i in assets.len()..49 {
                        picture.id = format!("plate-{i}");
                        picture.title = format!("印记 {i}");
                        assets.push(picture.clone());
                    }
                    s.visit(Page::Media, w, cx);
                },
                cx,
            )?;
            frame("gallery-pages", cx)?;
            click("catalog-top", 1, cx)?;
            let page_number = |value: &str, cx: &mut AsyncApp| -> Result<()> {
                cx.update(|cx| {
                    h.update(cx, |_, w, cx| {
                        let field = view.read(cx).pager.field.clone();
                        ensure!(
                            field.focus_handle(cx).is_focused(w),
                            "jump field did not get focus"
                        );
                        field.update(cx, |s, cx| s.set_value(value.to_string(), w, cx));
                        Ok(())
                    })
                })?
            };
            page_number("0", cx)?;
            key("enter", cx)?;
            capture::settle(h, cx)?;
            ensure!(state!(|s: &Studio| s.pager.offset == 0));
            page_number("０２", cx)?;
            key("enter", cx)?;
            capture::settle(h, cx)?;
            ensure!(state!(|s: &Studio| s.pager.offset == 24), "full-width jump");
            click("picture-24", 0, cx)?;
            ensure!(state!(|s: &Studio| s
                .viewer
                .as_ref()
                .is_some_and(|v| v.index == 24)));
            key("escape", cx)?;
            capture::resize(h, WINDOW.min_size, cx).await?;
            let scroll = state!(|s: &Studio| s.scroller.clone());
            scroll.set_offset(point(px(0.), -scroll.max_offset().y));
            frame("gallery-footer", cx)?;
            click("catalog-bottom", 1, cx)?;
            page_number("3", cx)?;
            key("enter", cx)?;
            frame("gallery-last", cx)?;
            ensure!(state!(
                |s: &Studio| s.pager.offset == 48 && s.scroller.offset().y == px(0.)
            ));
            click("picture-48", 0, cx)?;
            ensure!(state!(|s: &Studio| s
                .viewer
                .as_ref()
                .is_some_and(|v| v.index == 48)));
            key("escape", cx)?;
            update(
                |s, w, cx| {
                    s.remove(Edit::Media, "plate-48", "印记 48", w, cx);
                    s.answer(true, w, cx);
                },
                cx,
            )?;
            capture::settle(h, cx)?;
            ensure!(state!(|s: &Studio| s.lib.settings.media_assets.len() == 48
                && s.pager.range(48) == (24..48)));
            click("picture-24", 0, cx)?;
            ensure!(state!(|s: &Studio| s
                .viewer
                .as_ref()
                .is_some_and(|v| v.index == 24)));
            key("escape", cx)?;
            eprintln!("Verified native UI, isolated loopback streaming and database reopen.");
            Ok(())
        },
    );
}
