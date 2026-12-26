//! Reproducible local smoke benchmark. No external dependencies, model calls
//! or access to a real profile. Results are timings, not release assertions.
use anyhow::{Result, ensure};
use playbook_core::*;
use std::{hint::black_box, time::Instant};

fn measure<T>(name: &str, n: usize, mut f: impl FnMut() -> T) {
    black_box(f());
    let mut samples = Vec::new();
    for _ in 0..n {
        let start = Instant::now();
        black_box(f());
        samples.push(start.elapsed().as_secs_f64() * 1_000.);
    }
    samples.sort_by(f64::total_cmp);
    println!(
        "{name:<44} median {:>10.3} ms   p95 {:>10.3} ms   n={n}",
        samples[n / 2],
        samples[(n * 95 / 100).min(n - 1)]
    );
}
fn main() -> Result<()> {
    let n: usize = std::env::args()
        .nth(1)
        .map(|s| s.parse())
        .transpose()?
        .unwrap_or(10_000);
    let rules: usize = std::env::args()
        .nth(2)
        .map(|s| s.parse())
        .transpose()?
        .unwrap_or(300);
    ensure!(
        (100..=100_000).contains(&n) && (10..=3000).contains(&rules),
        "use 100..100000 messages and 10..3000 rules"
    );
    let mut archive = Archive {
        library: sample::library(),
        ..Archive::default()
    };
    let l = &mut archive.library;
    let book = &l.worlds[0];
    let c = Chat {
        id: "room".into(),
        title: "Synthetic".into(),
        character_ids: vec![l.characters[0].id.clone()],
        world_book_ids: vec![book.id.clone()],
        ..Default::default()
    };
    l.chats.push(c.clone());
    l.settings.provider_profiles[0].context_window = 16_384;
    l.settings.provider_profiles[0].max_tokens = 2048;
    l.entries = (0..rules)
        .map(|i| Entry {
            id: format!("item-{i}"),
            name: format!("Secret {i}"),
            keywords: vec![format!("signal-{i:04}")],
            world_book_id: book.id.clone(),
            content: format!("A fact about mystery {i}."),
            priority: i as i32,
            ..Default::default()
        })
        .collect();
    let messages: Vec<_> = (0..n)
        .map(|i| Message {
            id: format!("message-{i}"),
            parent_id: (i > 0).then(|| format!("message-{}", i - 1)),
            chat_id: "room".into(),
            role: if i % 2 == 0 { "user" } else { "assistant" }.into(),
            content: format!(
                "Turn {i} · 海风漫过钟楼，河岸边的船只渐渐隐入灰白色的薄雾。 \
                 Only a faint light remained in the archive. signal-{:04}",
                i % rules
            ),
            ..Default::default()
        })
        .collect();
    let bytes = messages.iter().map(|m| m.content.len()).sum::<usize>();
    println!("Synthetic fixture · {n} messages · {bytes} UTF-8 bytes · {rules} lore entries");
    let t = Thread::new(messages, vec![], None);
    let history = t.active().collect::<Vec<_>>();
    measure("active branch walk", 31, || {
        t.active().map(|v| v.content.len()).sum::<usize>()
    });
    measure("search all messages for an absent phrase", 21, || {
        find(l, |_| Some(&t), "一条不会出现的线索", 60)
    });
    measure("search with first 60 hits", 31, || {
        find(l, |_| Some(&t), "薄雾", 60)
    });
    measure("statistics", 21, || l.stats(&c, &t));
    measure("match, no delayed triggers", 21, || l.matched(&c, &history));
    measure("prompt 16K context", 21, || {
        l.prompt(&c, &history, &[], None).unwrap()
    });
    l.entries[1].metadata.insert("delay".into(), 1.into());
    l.entries[2].metadata.insert("cooldown".into(), 5.into());
    measure("match, delayed + cooldown", 5, || l.matched(&c, &history));
    let saved = l.entries[2].clone();
    l.entries[2].metadata.insert("sticky".into(), 0.into());
    l.entries[2].keywords = vec!["*".into()];
    measure("match, periodic constant trigger", 7, || {
        l.matched(&c, &history)
    });
    l.entries[2].keywords = vec!["海风".into()];
    measure("match, periodic keyword every turn", 7, || {
        l.matched(&c, &history)
    });
    l.entries[2] = saved;
    drop(history);
    let mut reindex = t.clone();
    measure("append by rebuilding entire path", 11, || {
        let mut old = std::mem::take(&mut reindex);
        old.messages.push(Message::new(
            "room",
            old.last().map(|m| m.id.clone()),
            "user",
            "Next line",
        ));
        reindex = Thread::new(old.messages, old.states, None);
        reindex.messages.len()
    });
    let mut incremental = t.clone();
    measure("indexed append, 100 messages", 31, || {
        for _ in 0..100 {
            incremental.push(
                Message::new(
                    "room",
                    incremental.last().map(|m| m.id.clone()),
                    "user",
                    "Next line",
                ),
                true,
            )
        }
        incremental.messages.len()
    });
    archive.threads.insert(c.id.clone(), t);
    let temp = tempfile::tempdir()?;
    let mut db = Database::open(temp.path())?;
    db.replace(&archive, false)?;
    measure("SQLite reload + validation", 7, || db.load().unwrap());
    let mut thread = archive.threads.remove(&c.id).unwrap();
    measure("WAL append + commit", 31, || {
        let m = Message::new(
            &c.id,
            thread.last().map(|m| m.id.clone()),
            "user",
            "Next line",
        );
        thread.push(m.clone(), true);
        let update = RoomUpdate::new(&c, &thread, Delta::Upsert(vec![m]));
        db.commit(Change::Room(Box::new(update))).unwrap();
    });
    measure("WAL append + rolling JSON backup", 7, || {
        let m = Message::new(
            &c.id,
            thread.last().map(|m| m.id.clone()),
            "user",
            "Next line",
        );
        thread.push(m.clone(), true);
        let mut update = RoomUpdate::new(&c, &thread, Delta::Upsert(vec![m]));
        update.auto_backup = true;
        db.commit(Change::Room(Box::new(update))).unwrap();
    });
    ensure!(db.load()?.threads["room"].messages.len() == thread.messages.len());
    let mut rev = 0usize;
    let mid = thread.messages[n / 2].id.clone();
    measure("WAL edit one indexed message", 31, || {
        rev += 1;
        let row = thread
            .edit_content(&mid, format!("Revised line {rev}"))
            .unwrap();
        let update = RoomUpdate::new(&c, &thread, Delta::Upsert(vec![row]));
        db.commit(Change::Room(Box::new(update))).unwrap();
    });
    let mut settings = archive.library.settings;
    settings.media_assets.push(Media {
        id: "photo".into(),
        title: "Synthetic".into(),
        kind: "background".into(),
        data_uri: "X".repeat(8 * 1024 * 1024).into(),
        ..Default::default()
    });
    db.commit(Change::Preferences(Box::new(settings.clone())))?;
    measure("preferences with an unchanged 8 MiB asset", 31, || {
        settings.auto_backup = !settings.auto_backup;
        db.commit(Change::Preferences(Box::new(settings.clone())))
            .unwrap();
    });
    Ok(())
}
