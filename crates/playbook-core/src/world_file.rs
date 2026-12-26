use crate::{
    backup::{clean, decode_json, unpack},
    session::strings,
    *,
};
use anyhow::{Context as _, Result, bail, ensure};
use serde_json::{Value, from_value, json};

pub(crate) fn first_str<'a>(v: &'a Value, keys: &[&str]) -> &'a str {
    keys.iter()
        .find_map(|k| v[*k].as_str().map(str::trim).filter(|v| !v.is_empty()))
        .unwrap_or_default()
}
fn list(v: &Value, keys: &[&str]) -> Vec<String> {
    keys.iter()
        .map(|key| strings(&v[*key]))
        .find(|s| !s.is_empty())
        .unwrap_or_default()
}
fn bool_field(v: &Value, keys: &[&str], default: bool) -> bool {
    keys.iter()
        .find_map(|key| match &v[*key] {
            Value::Bool(b) => Some(*b),
            Value::Number(n) => Some(n.as_i64() == Some(1)),
            Value::String(s) => match s.as_str() {
                "true" | "1" => Some(true),
                "false" | "0" => Some(false),
                _ => None,
            },
            _ => None,
        })
        .unwrap_or(default)
}
fn number(v: &Value, keys: &[&str], default: i64) -> i64 {
    keys.iter()
        .find_map(|key| v[*key].as_i64().or_else(|| v[*key].as_str()?.parse().ok()))
        .unwrap_or(default)
}

pub struct WorldFile {
    pub world: World,
    pub entries: Vec<Entry>,
}
impl WorldFile {
    pub fn parse(bytes: &[u8]) -> Result<Self> {
        Self::from_json(decode_json(bytes)?)
    }
    pub(crate) fn from_json(mut doc: Value) -> Result<Self> {
        ensure!(doc.is_object(), "世界书必须是对象");
        let native = doc
            .get("world_book")
            .or_else(|| doc.get("worldBook"))
            .filter(|v| v.is_object());
        let source = native.unwrap_or(&doc);
        let name = first_str(source, &["name", "title"]);
        let name = if name.is_empty() {
            first_str(&source["world_info"], &["name"])
        } else {
            name
        };
        let world = World {
            id: id(),
            name: if name.is_empty() {
                "Imported World Info".into()
            } else {
                name.into()
            },
            description: first_str(source, &["description"]).into(),
            created_at: now(),
            updated_at: now(),
        };
        let native = native.is_some();
        let raw = if doc["entries"].is_null() {
            doc["world_book_entries"].take()
        } else {
            doc["entries"].take()
        };
        let rows = match raw {
            Value::Object(map) => map.into_values().collect(),
            Value::Array(items) => items,
            _ => bail!("未找到世界书词条"),
        };
        let mut entries = Vec::new();
        for (i, mut row) in rows.into_iter().enumerate() {
            ensure!(row.is_object(), "第 {} 条词条不是对象", i + 1);
            if native {
                unpack(&mut row, "metadata")?;
                unpack(&mut row, "keywords")?;
                if let Some(n) = row["enabled"].as_i64() {
                    row["enabled"] = json!(n != 0)
                }
                let mut e: Entry = from_value(clean(row)?)?;
                e.id = id();
                e.world_book_id = world.id.clone();
                entries.push(e);
                continue;
            }
            let content = first_str(&row, &["content"]);
            if content.is_empty() {
                continue;
            }
            let primary = list(&row, &["key", "keys", "keywords"]);
            let secondary = list(&row, &["keysecondary", "key_secondary", "secondary_keys"]);
            let always = primary.is_empty()
                || primary.iter().any(|k| {
                    matches!(
                        k.to_ascii_lowercase().as_str(),
                        "*" | "always" | "always-on" | "always_on"
                    )
                });
            let logic = |keys: &[&str]| {
                if number(&row, keys, 0) == 1
                    || matches!(
                        first_str(&row, keys).to_ascii_lowercase().as_str(),
                        "all" | "and"
                    )
                {
                    "all"
                } else {
                    "any"
                }
            };
            let position = if row["position"].is_string() {
                row["position"].clone()
            } else {
                json!(number(&row, &["position"], 0))
            };
            let meta = json!({
                "source_format":"sillytavern_world_info","primary_keywords":primary,"secondary_keywords":secondary,
                "constant":bool_field(&row,&["constant"],always),"selective":bool_field(&row,&["selective"],!secondary.is_empty()),
                "primary_logic":logic(&["primaryLogic","logic"]),"secondary_logic":logic(&["secondaryLogic","selectiveLogic"]),
                "case_sensitive":bool_field(&row,&["case_sensitive","caseSensitive"],false),
                "match_whole_words":bool_field(&row,&["matchWholeWords","match_whole_words","whole_word"],false),
                "use_probability":bool_field(&row,&["useProbability","use_probability"],false),
                "probability":number(&row,&["probability"],100).clamp(0,100),
                "scan_depth":number(&row,&["scan_depth","scanDepth","depth"],4).clamp(0,200),
                "position":position,"delay":number(&row,&["delay"],0).clamp(0,10000),
                "sticky":number(&row,&["sticky"],0).clamp(0,10000),"cooldown":number(&row,&["cooldown"],0).clamp(0,10000),
            });
            let name = first_str(&row, &["comment", "name"]);
            let category = first_str(&row, &["category", "group"]);
            let name = if name.is_empty() {
                format!("Entry {}", i + 1)
            } else {
                name.to_owned()
            };
            let mut entry = Entry {
                world_book_id: world.id.clone(),
                name,
                keywords: primary,
                content: content.into(),
                category: if category.is_empty() {
                    "general".into()
                } else {
                    category.into()
                },
                priority: number(&row, &["order", "insertion_order", "priority"], 0)
                    .clamp(-1_000_000, 1_000_000) as i32,
                enabled: !bool_field(&row, &["disable"], false)
                    && bool_field(&row, &["enabled"], true),
                metadata: from_value(meta)?,
                ..Entry::default()
            };
            // Keep unknown vendor fields without recursively nesting a previous
            // Playbook export's copy of the raw payload.
            if let Some(obj) = row.get_mut("extensions").and_then(Value::as_object_mut) {
                obj.remove("playbook");
            }
            entry.metadata.insert("raw".into(), row);
            entries.push(entry);
        }
        ensure!(
            !entries.is_empty()
                || native
                || doc["extensions"]["playbook"]["type"] == "playbook_world_book",
            "没有可导入的世界书词条"
        );
        Ok(Self { world, entries })
    }
    pub fn export(&self) -> Result<Vec<u8>> {
        let mut entries = json!({});
        for (i, e) in self.entries.iter().enumerate() {
            let mut row = e
                .metadata
                .get("raw")
                .filter(|v| v.is_object())
                .cloned()
                .unwrap_or_else(|| json!({}));
            if row["uid"].is_null() {
                row["uid"] = json!(i)
            }
            let primary = e
                .meta(&["primary_keywords"])
                .map(strings)
                .filter(|v| !v.is_empty())
                .unwrap_or_else(|| e.keywords.clone());
            let secondary = e
                .meta(&["secondary_keywords"])
                .map(strings)
                .unwrap_or_default();
            row["key"] = json!(primary);
            row["keysecondary"] = json!(secondary);
            row["comment"] = json!(e.name);
            row["content"] = json!(e.content);
            row["constant"] = json!(e.flag(&["constant"], primary.is_empty()));
            row["selective"] = json!(e.flag(&["selective"], !secondary.is_empty()));
            row["primaryLogic"] = e.meta(&["primary_logic"]).cloned().unwrap_or(json!("any"));
            row["selectiveLogic"] = e
                .meta(&["secondary_logic"])
                .cloned()
                .unwrap_or(json!("any"));
            row["case_sensitive"] = json!(e.flag(&["case_sensitive"], false));
            row["matchWholeWords"] = json!(e.flag(&["match_whole_words"], false));
            row["order"] = json!(e.priority);
            row["disable"] = json!(!e.enabled);
            row["enabled"] = json!(e.enabled);
            row["position"] = json!(if e.after() { 1 } else { 0 });
            if let Some(n) = e.meta(&["position"]).and_then(Value::as_i64) {
                row["position"] = json!(n)
            }
            row["probability"] = json!(e.number(&["probability"], 100));
            row["useProbability"] = json!(e.flag(&["use_probability"], false));
            row["depth"] = json!(e.number(&["scan_depth"], 12));
            row["delay"] = json!(e.number(&["delay"], 0));
            row["cooldown"] = json!(e.number(&["cooldown"], 0));
            row["sticky"] = json!(e.number(&["sticky"], 4));
            row["category"] = json!(e.category);
            if row["group"].is_null() {
                row["group"] = json!(if e.category == "general" {
                    ""
                } else {
                    &e.category
                })
            }
            if !row["extensions"].is_object() {
                row["extensions"] = json!({})
            }
            row["extensions"]["playbook"] = json!({"id":e.id,"category":e.category});
            entries[i.to_string()] = row;
        }
        Ok(serde_json::to_vec_pretty(
            &json!({"name":self.world.name,"description":self.world.description,"entries":entries,
            "extensions":{"playbook":{"type":"playbook_world_book","version":2,"id":self.world.id}}}),
        )?)
    }
}
impl Library {
    pub fn world_file(&self, key: &str) -> Result<WorldFile> {
        let world = self.world(key).context("世界书已移除")?.clone();
        let entries = self
            .entries
            .iter()
            .filter(|v| v.world_book_id == key)
            .cloned()
            .collect();
        Ok(WorldFile { world, entries })
    }
}
