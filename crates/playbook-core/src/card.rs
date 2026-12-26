use crate::{
    backup::{clean, decode_json, field},
    session::strings,
    world_file::first_str,
    *,
};
use anyhow::{Context as _, Result, bail, ensure};
use base64::{Engine as _, engine::general_purpose::STANDARD};
use serde_json::{Value, from_value, json};
use std::io::Cursor;

const SIGNATURE: &[u8] = b"\x89PNG\r\n\x1a\n";

/// Rebuild the PNG container without stale card metadata. Leave pixel data,
/// palettes and color profiles untouched. Validate lengths before indexing.
fn png_container(bytes: &[u8], card: Option<&[u8]>) -> Result<Vec<u8>> {
    ensure!(bytes.starts_with(SIGNATURE), "不是 PNG 文件");
    let mut pos = 8;
    let mut output = SIGNATURE.to_vec();
    let mut pixels = false;
    while bytes.len().saturating_sub(pos) >= 12 {
        let len = u32::from_be_bytes(bytes[pos..pos + 4].try_into()?) as usize;
        ensure!(len <= bytes.len() - pos - 12, "PNG 数据不完整");
        let kind = &bytes[pos + 4..pos + 8];
        let end = pos + 8 + len;
        let data = &bytes[pos + 8..end];
        ensure!(
            crc32fast::hash(&bytes[pos + 4..end])
                == u32::from_be_bytes(bytes[end..end + 4].try_into()?),
            "PNG 校验失败"
        );
        if pos == 8 {
            ensure!(kind == b"IHDR" && len == 13, "PNG 头无效");
            let w = u32::from_be_bytes(data[..4].try_into()?);
            let h = u32::from_be_bytes(data[4..8].try_into()?);
            ensure!(
                w > 0 && h > 0 && u64::from(w) * u64::from(h) <= 32_000_000,
                "PNG 尺寸无效或超过 3200 万像素"
            );
        }
        if kind == b"IDAT" {
            pixels = true
        }
        if !matches!(kind, b"tEXt" | b"zTXt" | b"iTXt")
            || !(data.starts_with(b"chara\0") || data.starts_with(b"ccv3\0"))
        {
            output.extend_from_slice(&bytes[pos..end + 4]);
        }
        if kind == b"IHDR"
            && let Some(card) = card
        {
            let payload = format!("chara\0{}", STANDARD.encode(card));
            output.extend_from_slice(&u32::try_from(payload.len())?.to_be_bytes());
            let start = output.len();
            output.extend_from_slice(b"tEXt");
            output.extend_from_slice(payload.as_bytes());
            output.extend_from_slice(&crc32fast::hash(&output[start..]).to_be_bytes());
        }
        if kind == b"IEND" {
            ensure!(pixels && len == 0, "PNG 缺少有效图片数据");
            return Ok(output);
        }
        pos = end + 4;
    }
    bail!("PNG 缺少 IEND")
}

fn png_data(bytes: &[u8]) -> Result<Value> {
    let decoder = png::Decoder::new_with_limits(
        Cursor::new(bytes),
        png::Limits {
            bytes: 64 * 1024 * 1024,
        },
    );
    let mut reader = decoder.read_info()?;
    reader.finish()?;
    let info = reader.info();
    for keyword in ["ccv3", "chara"] {
        let mut raw = None;
        for chunk in &info.uncompressed_latin1_text {
            if chunk.keyword == keyword {
                raw = Some(chunk.text.clone())
            }
        }
        for chunk in &info.compressed_latin1_text {
            if chunk.keyword == keyword {
                raw = Some(chunk.get_text()?)
            }
        }
        for chunk in &info.utf8_text {
            if chunk.keyword == keyword {
                raw = Some(chunk.get_text()?)
            }
        }
        if let Some(s) = raw {
            if s.trim_start().starts_with('{') {
                return decode_json(s.as_bytes());
            }
            let encoded = s.split_ascii_whitespace().collect::<String>();
            return decode_json(
                &STANDARD
                    .decode(encoded)
                    .context("PNG 角色卡的 Base64 数据无效")?,
            );
        }
    }
    bail!("PNG 没有 chara 或 ccv3 卡片数据。仅添加头像请在角色编辑器中选择图片")
}

pub struct CardFile {
    pub character: Character,
    pub book: Option<WorldFile>,
}

impl CardFile {
    pub fn parse(bytes: &[u8]) -> Result<Self> {
        let (doc, picture) = if bytes.starts_with(SIGNATURE) {
            let avatar = png_container(bytes, None)?;
            ensure!(avatar.len() <= 16 * 1024 * 1024, "角色卡的头像超过 16 MiB");
            (
                png_data(bytes)?,
                Some(format!("data:image/png;base64,{}", STANDARD.encode(avatar))),
            )
        } else {
            (decode_json(bytes)?, None)
        };
        let data = doc.get("data").filter(|v| v.is_object()).unwrap_or(&doc);
        let name = first_str(data, &["name", "char_name"]);
        ensure!(
            !name.is_empty()
                && [
                    "description",
                    "desc",
                    "greeting",
                    "first_mes",
                    "first_message",
                    "firstMessage",
                    "personality",
                    "scenario",
                    "system_prompt"
                ]
                .iter()
                .any(|key| data.get(*key).is_some()),
            "未找到有效的角色名称或设定"
        );
        let mut description = first_str(data, &["description", "desc"]).to_string();
        for (field, label) in [
            ("personality", "Personality"),
            ("scenario", "Scenario"),
            ("creator_notes", "Creator notes"),
        ] {
            let extra = first_str(data, &[field]);
            let part = format!("{label}: {extra}");
            if !extra.is_empty() && !description.contains(&part) {
                if !description.is_empty() {
                    description.push_str("\n\n")
                }
                description.push_str(&part)
            }
        }
        let meta = &data["extensions"]["playbook"];
        let avatar_path = picture.or_else(|| {
            [
                first_str(data, &["avatar_path", "avatar", "image"]),
                field(meta, "avatar_path"),
            ]
            .into_iter()
            .find(|v| v.starts_with("data:image/") && v.len() <= 24 * 1024 * 1024)
            .map(str::to_string)
        });
        let tags = if data["tags"].is_null() {
            strings(&data["tag"])
        } else {
            strings(&data["tags"])
        };
        let mut world_book_ids = strings(&data["world_book_ids"]);
        if world_book_ids.is_empty() {
            world_book_ids = strings(&meta["world_book_ids"])
        }
        let book = if let Some(embedded) = data.get("character_book").filter(|b| {
            b["entries"].as_array().is_some_and(|rows| !rows.is_empty())
                || b["entries"].as_object().is_some_and(|o| !o.is_empty())
        }) {
            let mut file = WorldFile::from_json(embedded.clone())?;
            if file.world.name == "Imported World Info" {
                file.world.name = name.into()
            }
            world_book_ids.push(file.world.id.clone());
            Some(file)
        } else {
            None
        };
        let mut raw = data.clone();
        if let Some(obj) = raw.as_object_mut() {
            for k in ["avatar_path", "avatar", "image"] {
                obj.remove(k);
            }
            if let Some(ext) = obj.get_mut("extensions").and_then(Value::as_object_mut) {
                ext.remove("playbook");
            }
        }
        let character = Character {
            id: id(),
            name: name.into(),
            avatar_path: avatar_path.map(Into::into),
            description,
            greeting: first_str(
                data,
                &["greeting", "first_mes", "first_message", "firstMessage"],
            )
            .into(),
            example_messages: first_str(
                data,
                &[
                    "example_messages",
                    "mes_example",
                    "example_dialogue",
                    "exampleDialogue",
                ],
            )
            .into(),
            system_prompt: first_str(
                data,
                &[
                    "system_prompt",
                    "systemPrompt",
                    "post_history_instructions",
                    "postHistoryInstructions",
                ],
            )
            .into(),
            tags,
            world_book_ids,
            created_at: now(),
            updated_at: now(),
            card: Some(raw),
            last_chatted_at: None,
        };
        Ok(Self { character, book })
    }
}

impl Character {
    fn data(&self, include_avatar: bool) -> Result<Vec<u8>> {
        let mut data = self
            .card
            .as_ref()
            .filter(|v| v.is_object())
            .cloned()
            .unwrap_or_else(|| json!({}));
        let avatar = self
            .avatar_path
            .as_deref()
            .filter(|s| include_avatar && s.starts_with("data:image/"));
        let mut description = self.description.clone();
        for (key, label) in [
            ("creator_notes", "Creator notes"),
            ("scenario", "Scenario"),
            ("personality", "Personality"),
        ] {
            let suffix = format!("{label}: {}", field(&data, key));
            if let Some(value) = description.strip_suffix(&suffix) {
                description = value.trim_end().into()
            }
        }
        data["name"] = json!(self.name);
        data["description"] = json!(description);
        for field in [
            "personality",
            "scenario",
            "creator_notes",
            "post_history_instructions",
            "creator",
        ] {
            if data[field].is_null() {
                data[field] = json!("")
            }
        }
        if !data["alternate_greetings"].is_array() {
            data["alternate_greetings"] = json!([])
        }
        if data["character_version"].is_null() {
            data["character_version"] = json!("1.0")
        }
        if !data["extensions"].is_object() {
            data["extensions"] = json!({})
        }
        data["extensions"]["playbook"] = json!({"id":self.id,"avatar_path":avatar,"world_book_ids":self.world_book_ids,"created_at":self.created_at,"updated_at":self.updated_at});
        for stale in [
            "greeting",
            "example_messages",
            "systemPrompt",
            "first_message",
            "firstMessage",
            "avatar",
            "avatar_path",
            "image",
        ] {
            data.as_object_mut().unwrap().remove(stale);
        }
        data["first_mes"] = json!(self.greeting);
        data["mes_example"] = json!(self.example_messages);
        data["system_prompt"] = json!(self.system_prompt);
        data["tags"] = json!(self.tags);
        Ok(serde_json::to_vec_pretty(
            &json!({"spec":"chara_card_v2","spec_version":"2.0","data":data}),
        )?)
    }
    pub fn export_json(&self) -> Result<Vec<u8>> {
        self.data(true)
    }
    pub fn export_png(&self, image: &[u8]) -> Result<Vec<u8>> {
        png_container(image, Some(&self.data(false)?))
    }
}

impl PromptPreset {
    pub fn import(bytes: &[u8]) -> Result<Self> {
        let mut doc = decode_json(bytes)?;
        if doc["preset"].is_object() {
            doc = doc["preset"].take()
        }
        ensure!(
            [
                "context_template",
                "contextTemplate",
                "system_prompt",
                "systemPrompt",
                "instruct_template",
                "instructTemplate"
            ]
            .iter()
            .any(|k| doc[*k].is_string()),
            "文件不包含提示词模板"
        );
        if let Some(s) = doc["stop"].as_str() {
            doc["stop"] = json!([s])
        }
        let mut preset: PromptPreset = from_value(clean(doc)?)?;
        preset.id = id();
        preset.is_built_in = false;
        ensure!(!preset.name.trim().is_empty(), "预设缺少名称");
        Ok(preset)
    }
    pub fn export(&self) -> Result<Vec<u8>> {
        Ok(serde_json::to_vec_pretty(
            &json!({"type":"playbook_prompt_preset","version":1,"preset":self}),
        )?)
    }
}
