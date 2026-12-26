//! A pure, branch-local world book matcher. Opening a prompt preview cannot
//! advance timers, poison a sibling branch or change a probability roll.
use crate::{Chat, Entry, Library, Message};
use serde_json::Value;
use std::collections::{HashMap, HashSet};

impl Entry {
    pub fn meta(&self, keys: &[&str]) -> Option<&Value> {
        let raw = self.metadata.get("raw");
        keys.iter()
            .find_map(|k| self.metadata.get(*k))
            .or_else(|| keys.iter().find_map(|k| raw?.get(*k)))
    }
    pub fn flag(&self, keys: &[&str], fallback: bool) -> bool {
        self.meta(keys)
            .and_then(|v| match v {
                Value::Bool(b) => Some(*b),
                Value::Number(n) => Some(n.as_i64() == Some(1)),
                Value::String(s) => match s.to_ascii_lowercase().as_str() {
                    "true" | "1" => Some(true),
                    "false" | "0" => Some(false),
                    _ => None,
                },
                _ => None,
            })
            .unwrap_or(fallback)
    }
    pub fn number(&self, keys: &[&str], fallback: usize) -> usize {
        self.meta(keys)
            .and_then(|v| v.as_i64().or_else(|| v.as_str()?.parse().ok()))
            .map_or(fallback, |n| n.clamp(0, 10_000) as usize)
    }
    pub fn after(&self) -> bool {
        matches!(
            self.meta(&["position"]).and_then(Value::as_str),
            Some("after" | "after_history" | "after_char" | "1" | "3" | "6")
        ) || matches!(self.number(&["position"], 0), 1 | 3 | 6)
    }
}

struct Trigger<'a> {
    entry: &'a Entry,
    primary: Vec<String>,
    secondary: Vec<String>,
    excluded: Vec<String>,
    always: bool,
    selective: bool,
    primary_all: bool,
    secondary_all: bool,
    sensitive: bool,
    whole: bool,
    probability: usize,
    depth: usize,
    delay: usize,
    sticky: usize,
    cooldown: usize,
}

struct Text {
    raw: String,
    folded: String,
}
impl Text {
    fn new(raw: String) -> Self {
        Self {
            folded: raw.to_lowercase(),
            raw,
        }
    }
}

fn is_always(s: &str) -> bool {
    matches!(
        s.to_ascii_lowercase().as_str(),
        "*" | "always" | "always-on" | "always_on"
    )
}
fn word(c: u8) -> bool {
    c.is_ascii_alphanumeric() || c == b'_'
}

impl<'a> Trigger<'a> {
    fn new(e: &'a Entry) -> Self {
        let sensitive = e.flag(&["case_sensitive", "caseSensitive"], false);
        let mut excluded = vec![];
        let mut keys = |names: &[&str], fallback: &[String]| {
            let mut values = match e.meta(names) {
                Some(Value::Array(v)) => v
                    .iter()
                    .filter_map(Value::as_str)
                    .map(str::to_owned)
                    .collect(),
                Some(Value::String(v)) => v.split([',', '，']).map(str::to_owned).collect(),
                _ => vec![],
            };
            if values.is_empty() {
                values = fallback.to_vec()
            }
            values
                .iter()
                .filter_map(|s| {
                    let s = s.trim();
                    let val = if sensitive {
                        s.to_string()
                    } else {
                        s.to_lowercase()
                    };
                    if let Some(key) = val.strip_prefix(['!', '-']) {
                        if !key.trim().is_empty() {
                            excluded.push(key.trim().to_string())
                        }
                        None
                    } else {
                        (!s.is_empty()).then_some(val)
                    }
                })
                .collect::<Vec<_>>()
        };
        let primary = keys(
            &["primary_keywords", "primaryKeywords", "key", "keys"],
            &e.keywords,
        );
        let secondary = keys(
            &[
                "secondary_keywords",
                "secondaryKeywords",
                "keysecondary",
                "key_secondary",
                "secondary_keys",
            ],
            &[],
        );
        let all = |names: &[&str]| {
            e.meta(names).is_some_and(|v| {
                v == 1
                    || v.as_str().is_some_and(|s| {
                        matches!(s.to_ascii_lowercase().as_str(), "all" | "and" | "1")
                    })
            })
        };
        let depth = e.number(&["scan_depth", "scanDepth", "depth"], 12).min(200);
        Self {
            entry: e,
            always: e.flag(&["constant", "always_on", "alwaysOn"], false)
                || primary.iter().any(|s| is_always(s)),
            selective: e.flag(&["selective"], !secondary.is_empty()),
            primary,
            secondary,
            excluded,
            sensitive,
            primary_all: all(&["primary_logic", "primaryLogic", "logic"]),
            secondary_all: all(&["secondary_logic", "secondaryLogic", "selectiveLogic"]),
            whole: e.flag(
                &["match_whole_words", "matchWholeWords", "whole_word"],
                false,
            ),
            probability: if e.flag(&["use_probability", "useProbability"], false) {
                e.number(&["probability"], 100)
            } else {
                100
            },
            depth: if depth == 0 { 12 } else { depth },
            delay: e.number(&["delay"], 0),
            sticky: e.number(&["sticky"], 4),
            cooldown: e.number(&["cooldown"], 0),
        }
    }
    /// A lone term cannot span the separators between messages or lore
    /// fragments. If no other rule can introduce it, a pulse train depends
    /// only on the last occurrence in each scan window. Replay that rule
    /// in one pass instead of testing every unrelated entry at every turn.
    fn isolated_term<'b>(&'b self, rules: &[Trigger<'_>]) -> Option<&'b str> {
        let [term] = self.primary.as_slice() else {
            return None;
        };
        if self.always
            || self.whole
            || self.probability < 100
            || (self.selective && !self.secondary.is_empty())
            || !self.excluded.is_empty()
            || term.contains([' ', '\n'])
        {
            return None;
        }
        let contains = |s: &str| {
            if self.sensitive {
                s.contains(term)
            } else {
                s.to_lowercase().contains(term)
            }
        };
        // A rule cannot recursively activate itself without an initial hit.
        if rules.iter().any(|other| {
            !std::ptr::eq(self.entry, other.entry)
                && (contains(&other.entry.name) || contains(&other.entry.content))
        }) {
            return None;
        }
        Some(term)
    }

    fn replay_term(&self, term: &str, history: &[&Message]) -> Timer {
        let mut timer = Timer::default();
        let mut through = 0;
        for (index, m) in history.iter().enumerate() {
            // A matching literal already has the desired case. Only fold
            // on a miss, which keeps repeated Chinese terms allocation-free.
            let hit = m.content.contains(term)
                || (!self.sensitive && m.content.to_lowercase().contains(term));
            if hit {
                through = index + self.depth;
            }
            let now = index + 1;
            timer.tick(self, now, now <= through);
        }
        timer
    }

    fn matches(&self, text: &Text) -> bool {
        let hay = if self.sensitive {
            &text.raw
        } else {
            &text.folded
        };
        let contains = |k: &String| {
            if !self.whole {
                return hay.contains(k);
            }
            let b = hay.as_bytes();
            hay.match_indices(k).any(|(i, _)| {
                (i == 0 || !word(b[i - 1])) && b.get(i + k.len()).is_none_or(|&c| !word(c))
            })
        };
        let check = |keys: &[String], all: bool| {
            let hit = |k: &String| is_always(k) || contains(k);
            if all {
                !keys.is_empty() && keys.iter().all(hit)
            } else {
                keys.iter().any(hit)
            }
        };
        if self.probability == 0
            || !(self.always || check(&self.primary, self.primary_all))
            || (self.selective
                && !self.secondary.is_empty()
                && !check(&self.secondary, self.secondary_all))
            || self.excluded.iter().any(contains)
        {
            return false;
        }
        if self.probability >= 100 {
            return true;
        }
        // Preserve the Flutter client's deterministic UTF-16 probability roll.
        let h = self
            .entry
            .id
            .encode_utf16()
            .chain("|".encode_utf16())
            .chain(text.raw.encode_utf16())
            .fold(0u32, |n, c| {
                n.wrapping_mul(31).wrapping_add(u32::from(c)) & 0x7fff_ffff
            });
        (h % 100) < self.probability as u32
    }
}

#[derive(Default)]
struct Timer {
    active: Option<(usize, usize)>,
    next: usize,
}
impl Timer {
    fn tick(&mut self, rule: &Trigger<'_>, now: usize, hit: bool) {
        if let Some((_, end)) = self.active
            && now > end
        {
            self.active = None;
            self.next = end + rule.cooldown + 1;
        }
        if hit && now >= self.next {
            let start = self.active.map_or(now + rule.delay, |(start, _)| start);
            self.active = Some((start, start.max(now) + rule.sticky));
        }
    }
}

impl Library {
    pub fn linked_worlds(&self, chat: &Chat) -> Vec<String> {
        let mut seen = HashSet::new();
        chat.world_book_ids
            .iter()
            .chain(self.cast(chat).flat_map(|v| &v.world_book_ids))
            .filter(|s| seen.insert(s.as_str()))
            .cloned()
            .collect()
    }
    pub fn matched<'a>(&'a self, chat: &Chat, history: &[&Message]) -> Vec<&'a Entry> {
        let books: HashSet<_> = self.linked_worlds(chat).into_iter().collect();
        let rules: Vec<_> = self
            .entries
            .iter()
            .filter(|e| e.enabled && books.contains(&e.world_book_id))
            .map(Trigger::new)
            .collect();
        if rules.is_empty() {
            return vec![];
        }
        choose(&rules, history, false)
    }
}

fn choose<'a>(rules: &[Trigger<'a>], history: &[&Message], full: bool) -> Vec<&'a Entry> {
    let n = history.len();
    let horizon = rules.iter().map(|r| r.sticky).max().unwrap_or_default();
    let cutoff = n.saturating_sub(horizon);
    let timing = rules
        .iter()
        .filter(|r| r.delay != 0 || r.cooldown != 0)
        .map(|r| r.delay + r.cooldown + r.sticky + 1)
        .max()
        .unwrap_or_default();
    let mut lookback = if full { n } else { horizon + timing };
    let timers = loop {
        let first = n.saturating_sub(lookback);
        let mut timers: Vec<_> = rules.iter().map(|_| Timer::default()).collect();
        let mut hits = vec![false; rules.len()];
        let mut streaks = vec![(false, 0usize); rules.len()];
        let mut settled = rules
            .iter()
            .map(|r| first == 0 || r.delay == 0 && r.cooldown == 0)
            .collect::<Vec<_>>();
        for now in first..=n {
            let mut windows = HashMap::new();
            let mut frontier = None;
            hits.fill(false);
            for _ in 0..3 {
                let mut next = String::new();
                for (i, r) in rules.iter().enumerate() {
                    if hits[i] {
                        continue;
                    }
                    let text = frontier.as_ref().unwrap_or_else(|| {
                        windows.entry(r.depth).or_insert_with(|| {
                            Text::new(
                                history[..now]
                                    .iter()
                                    .rev()
                                    .take(r.depth)
                                    .map(|m| m.content.as_str())
                                    .collect::<Vec<_>>()
                                    .join(" "),
                            )
                        })
                    });
                    if r.matches(text) {
                        hits[i] = true;
                        if !next.is_empty() {
                            next.push_str("\n\n")
                        }
                        next.push_str(&r.entry.name);
                        next.push('\n');
                        next.push_str(&r.entry.content);
                    }
                }
                if next.is_empty() || hits.iter().all(|v| *v) {
                    break;
                }
                frontier = Some(Text::new(next));
            }
            for (i, (t, r)) in timers.iter_mut().zip(rules).enumerate() {
                let hit = hits[i];
                t.tick(r, now, hit);
                if !settled[i] {
                    let (prev, run) = &mut streaks[i];
                    if hit != *prev {
                        *prev = hit;
                        *run = 0
                    }
                    *run += 1;
                    // Before an unseen hit can matter again it must survive
                    // its delay, sticky interval and cooldown. A run of misses
                    // longer than that interval clears all three. With positive
                    // retention, continuous hits outlast an initial cooldown
                    // and delay. Zero retention instead produces a periodic
                    // pulse that still depends on the first hit.
                    let needed = r.delay + r.cooldown + if hit { 0 } else { r.sticky };
                    if *run > needed && (!hit || (r.sticky > 0 && now <= cutoff)) {
                        settled[i] = true
                    }
                }
            }
        }

        // Unconditional rules hit at every tick, including zero. When a
        // pulse has no retention we can determine its phase in constant
        // time. Keep the reference replay independent of this shortcut.
        for (i, r) in rules.iter().enumerate() {
            if !settled[i]
                && r.sticky == 0
                && r.always
                && r.probability >= 100
                && r.excluded.is_empty()
                && (!r.selective || r.secondary.is_empty())
            {
                let period = r.delay + r.cooldown + 1;
                timers[i].active = (n % period == r.delay).then_some((n, n));
                settled[i] = true;
            }
        }
        if settled.iter().all(|v| *v) {
            break timers;
        }
        // Allow short, naturally resetting streaks to settle first. This
        // threshold only selects an algorithm and never limits correctness.
        if lookback >= 16 {
            let independent = rules
                .iter()
                .enumerate()
                .filter(|(i, _)| !settled[*i])
                .map(|(i, r)| r.isolated_term(rules).map(|term| (i, term)))
                .collect::<Option<Vec<_>>>();
            if let Some(independent) = independent {
                for (i, term) in independent {
                    timers[i] = rules[i].replay_term(term, history);
                }
                break timers;
            }
        }
        // There is no guessed hard cap. An ambiguous periodic pattern takes
        // the slow path as far back as necessary, up to the actual root.
        lookback = (lookback * 2 + 1).min(n);
    };
    let mut out = rules
        .iter()
        .zip(timers)
        .filter_map(|(r, t)| {
            let (start, _) = t.active?;
            // Equally ranked entries that predate the sticky horizon are mature.
            // Their order must not vary when the replay window is extended.
            (start <= n).then_some((start.max(cutoff), r.entry))
        })
        .collect::<Vec<_>>();
    out.sort_by(|(sa, a), (sb, b)| {
        b.priority
            .cmp(&a.priority)
            .then(sa.cmp(sb))
            .then(a.name.cmp(&b.name))
    });
    out.into_iter().map(|(_, e)| e).collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;
    #[test]
    fn repeated_hits_keep_their_phase_when_retention_is_zero() {
        let active = Message {
            content: "bell".into(),
            ..Message::default()
        };
        let quiet = Message {
            content: "fog".into(),
            ..Message::default()
        };
        for delay in 0..=3 {
            for sticky in 0..=3 {
                for cooldown in 0..=3 {
                    for keyword in ["*", "bell"] {
                        let e = Entry {
                            name: keyword.into(), keywords: vec![keyword.into()],
                            metadata: serde_json::from_value(json!({
                                "scan_depth":1, "delay": delay, "sticky": sticky, "cooldown": cooldown
                            })).unwrap(),
                            ..Entry::default()
                        };
                        let rules = [Trigger::new(&e)];
                        for gap in [0usize, 2, 5, 17] {
                            let history = (0..48)
                                .map(|i| {
                                    if gap > 0 && i % gap == 0 {
                                        &quiet
                                    } else {
                                        &active
                                    }
                                })
                                .collect::<Vec<_>>();
                            for n in [0, 1, 7, 16, 23, 34, 45, 48] {
                                assert_eq!(
                                    choose(&rules, &history[..n], false),
                                    choose(&rules, &history[..n], true),
                                    "delay={delay} sticky={sticky} cooldown={cooldown} keyword={keyword} gap={gap} n={n}"
                                );
                            }
                        }
                    }
                }
            }
        }
    }

    #[test]
    fn accelerated_timers_agree_with_full_replay() {
        // Includes persistent hits, chained triggers, gaps, alternate hits
        // and cooldowns crossing the boundary of the first suffix.
        let mut seed = 142u32;
        let mut roll = || {
            seed = seed.wrapping_mul(1664525).wrapping_add(1013904223);
            seed as usize
        };
        for scenario in 0..80 {
            let entries: Vec<_> = (0..6)
                .map(|i| Entry {
                    id: format!("t{i}"),
                    name: format!("e{i}"),
                    keywords: vec![format!("key{i}")],
                    content: if i % 3 == 0 {
                        format!("key{}", i + 1)
                    } else {
                        String::new()
                    },
                    metadata: serde_json::from_value(json!({
                        "scan_depth": roll() % 4 + 1,
                        "delay": roll() % 4,
                        "sticky": roll() % 6,
                        "cooldown": roll() % 6
                    }))
                    .unwrap(),
                    ..Entry::default()
                })
                .collect();
            let rules: Vec<_> = entries.iter().map(Trigger::new).collect();
            let messages: Vec<_> = (0..130)
                .map(|i| {
                    let content = match scenario % 5 {
                        0 => format!("key{}", i % 6),
                        1 => "key1 key2 key3".to_string(),
                        2 => format!("key{} key{}", (roll() >> 12) % 7, (roll() >> 14) % 7),
                        3 => {
                            if i % 25 == 0 {
                                "key2 key3 key5".into()
                            } else {
                                "none".into()
                            }
                        }
                        _ => {
                            if i < 100 {
                                "key0".into()
                            } else {
                                format!("key{}", (roll() >> 11) % 6)
                            }
                        }
                    };
                    Message {
                        content,
                        ..Message::default()
                    }
                })
                .collect();
            let history = messages.iter().collect::<Vec<_>>();
            for at in [0, 5, 17, 63, 100, 109, 126, 130] {
                let h = &history[..at];
                assert_eq!(
                    choose(&rules, h, false),
                    choose(&rules, h, true),
                    "case {scenario}, turn {at}"
                );
            }
        }
    }
}
