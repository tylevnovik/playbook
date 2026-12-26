//! Provider-specific request adapters. Callers submit the very same blocks
//! the user inspected. A tool declaration is data only, never a local action.
use crate::*;
use anyhow::{Context as _, Result, ensure};
use serde_json::{Value, json};

#[derive(Copy, Clone, Debug, PartialEq, Eq)]
pub(crate) enum Protocol {
    OpenAi,
    Anthropic,
    Gemini,
}
impl Profile {
    pub fn local(&self) -> bool {
        let Ok(url) = reqwest::Url::parse(self.base_url.trim()) else {
            return false;
        };
        url.host_str().is_some_and(|host| {
            host.eq_ignore_ascii_case("localhost")
                || host
                    .trim_matches(['[', ']'])
                    .parse::<std::net::IpAddr>()
                    .is_ok_and(|addr| addr.is_loopback())
        })
    }
    pub fn ready(&self) -> Result<()> {
        self.validate()?;
        ensure!(
            self.local() || !self.api_key.trim().is_empty(),
            "请先在「设置 → 模型服务」配置 API 密钥，或选择「仅记录」"
        );
        ensure!(
            self.local()
                || self
                    .base_url
                    .trim()
                    .to_ascii_lowercase()
                    .starts_with("https://"),
            "远程服务请使用 HTTPS，HTTP 仅用于本机调试"
        );
        Ok(())
    }
    pub(crate) fn protocol(&self) -> Protocol {
        match self.provider_type.as_str() {
            "anthropic" => Protocol::Anthropic,
            "gemini" if !self.base_url.trim_end_matches('/').ends_with("/openai") => {
                Protocol::Gemini
            }
            _ => Protocol::OpenAi,
        }
    }
    pub(crate) fn endpoint(&self, models: bool) -> Result<reqwest::Url> {
        let mut url = reqwest::Url::parse(self.base_url.trim())?;
        let protocol = self.protocol();
        let versioned = url.path().split('/').any(|s| {
            s.eq_ignore_ascii_case("openai")
                || s.strip_prefix('v')
                    .is_some_and(|v| v.starts_with(|c: char| c.is_ascii_digit()))
        });
        let mut path = url
            .path_segments_mut()
            .map_err(|_| anyhow::anyhow!("无法构建接口地址"))?;
        path.pop_if_empty();
        if !versioned {
            path.push(if protocol == Protocol::Gemini {
                "v1beta"
            } else {
                "v1"
            });
        }
        match (models, protocol) {
            (true, _) => {
                path.push("models");
            }
            (_, Protocol::OpenAi) => {
                path.extend(["chat", "completions"]);
            }
            (_, Protocol::Anthropic) => {
                path.push("messages");
            }
            (_, Protocol::Gemini) => {
                let model = self.model.trim().trim_start_matches("models/");
                ensure!(
                    !model.contains('/') && !model.is_empty(),
                    "Gemini 模型名称无效"
                );
                path.extend(["models", &format!("{model}:streamGenerateContent")]);
            }
        }
        drop(path);
        if !models && protocol == Protocol::Gemini {
            url.set_query(Some("alt=sse"))
        }
        Ok(url)
    }
    pub(crate) fn request(
        &self,
        client: &reqwest::Client,
        body: Option<Value>,
    ) -> Result<reqwest::RequestBuilder> {
        let url = self.endpoint(body.is_none())?;
        let builder = if let Some(body) = body {
            client.post(url).json(&body)
        } else {
            client.get(url)
        };
        let key = self.api_key.trim();
        let builder = if self.protocol() == Protocol::Anthropic {
            builder.header("anthropic-version", "2023-06-01")
        } else {
            builder
        };
        if key.is_empty() {
            return Ok(builder);
        }
        Ok(match self.protocol() {
            Protocol::OpenAi => builder.bearer_auth(key),
            Protocol::Anthropic => builder.header("x-api-key", key),
            Protocol::Gemini => builder.header("x-goog-api-key", key),
        })
    }
}

fn parts(block: &Block, protocol: Protocol) -> Result<Vec<Value>> {
    let mut parts = vec![];
    if !block.content.is_empty() {
        parts.push(if protocol == Protocol::Gemini {
            json!({"text":block.content})
        } else {
            json!({"type":"text","text":block.content})
        });
    }
    for image in &block.attachments {
        let (mime, b64) = image.image_data().context("附件编码无效，请重新选择图片")?;
        parts.push(match protocol {
            Protocol::OpenAi => {
                json!({"type":"image_url","image_url":{"url":format!("data:{mime};base64,{b64}")}})
            }
            Protocol::Anthropic => {
                json!({"type":"image","source":{"type":"base64","media_type":mime,"data":b64}})
            }
            Protocol::Gemini => json!({"inlineData":{"mimeType":mime,"data":b64}}),
        });
    }
    Ok(parts)
}

fn nonempty(v: &Value) -> bool {
    !v.is_null()
        && v.as_object().is_none_or(|o| !o.is_empty())
        && v.as_str().is_none_or(|s| !s.is_empty())
}
fn tools(profile: &Profile, protocol: Protocol, body: &mut Value) -> Result<()> {
    let Some(data) = profile
        .tools_json
        .as_deref()
        .filter(|s| !s.trim().is_empty())
    else {
        return Ok(());
    };
    let defs = serde_json::from_str::<Vec<Value>>(data)?;
    if defs.is_empty() {
        return Ok(());
    }
    let choice = profile.tool_choice.as_deref().unwrap_or_default();
    match protocol {
        Protocol::OpenAi => {
            body["tools"] = json!(defs);
            if !choice.is_empty() {
                body["tool_choice"] = json!(choice)
            }
            if let Some(v) = profile.parallel_tool_calls {
                body["parallel_tool_calls"] = json!(v)
            }
        }
        Protocol::Anthropic => {
            if choice == "none" {
                return Ok(());
            }
            let mut list = vec![];
            for def in &defs {
                let f = def.get("function").unwrap_or(def);
                let mut tool = json!({"name":f["name"],"input_schema":f.get("input_schema").or_else(||f.get("parameters")).cloned().unwrap_or_else(||json!({"type":"object","properties":{}}))});
                if let Some(d) = f.get("description") {
                    tool["description"] = d.clone()
                }
                list.push(tool)
            }
            body["tools"] = json!(list);
            if !choice.is_empty() || profile.parallel_tool_calls.is_some() {
                body["tool_choice"] = json!({"type":if choice=="required"{"any"}else{"auto"}});
                if let Some(v) = profile.parallel_tool_calls {
                    body["tool_choice"]["disable_parallel_tool_use"] = json!(!v)
                }
            }
        }
        Protocol::Gemini => {
            let list = defs
                .iter()
                .map(|d| d.get("function").unwrap_or(d))
                .collect::<Vec<_>>();
            body["tools"] = if defs[0].get("functionDeclarations").is_some() {
                json!(defs)
            } else {
                json!([{"functionDeclarations":list}])
            };
            if !choice.is_empty() {
                body["toolConfig"] = json!({"functionCallingConfig":{"mode":match choice{"none"=>"NONE","required"=>"ANY",_=>"AUTO"}}})
            }
        }
    }
    Ok(())
}

pub(crate) fn encode(profile: &Profile, preview: &Preview, stop: &[String]) -> Result<Value> {
    let protocol = profile.protocol();
    let params = serde_json::to_value(&profile.params)?;
    let mut messages = vec![];
    let mut system = vec![];
    for block in &preview.blocks {
        if block.role == "system" && protocol != Protocol::OpenAi {
            system.push(block.content.as_str());
            continue;
        }
        let role = if block.role == "assistant" && protocol == Protocol::Gemini {
            "model"
        } else {
            &block.role
        };
        let v = if protocol == Protocol::OpenAi && block.attachments.is_empty() {
            json!({"role":role,"content":block.content})
        } else {
            let content = parts(block, protocol)?;
            if protocol == Protocol::Gemini {
                json!({"role":role,"parts":content})
            } else {
                json!({"role":role,"content":content})
            }
        };
        messages.push(v)
    }
    ensure!(
        messages.iter().any(|v| v["role"] == "user"),
        "请先输入消息，或选择「继续」"
    );
    let mut body = match protocol {
        Protocol::OpenAi => {
            let mut body = json!({"model":profile.model.trim(),"messages":messages,"stream":true});
            let model = profile.model.to_ascii_lowercase();
            let completion = ["gpt-5", "o1", "o3", "o4"]
                .iter()
                .any(|prefix| model.starts_with(prefix));
            body[if completion {
                "max_completion_tokens"
            } else {
                "max_tokens"
            }] = json!(profile.max_tokens);
            for (k, v) in params.as_object().unwrap() {
                if nonempty(v) {
                    body[k] = v.clone()
                }
            }
            if !stop.is_empty() {
                body["stop"] = json!(stop)
            }
            body
        }
        Protocol::Anthropic => {
            // Represent the greeting as prior assistant output, preserving it
            // for endpoints that require the first message to be from a user.
            if messages.first().is_some_and(|v| v["role"] == "assistant") {
                messages.insert(0, json!({"role":"user","content":"Begin."}));
            }
            let mut body = json!({"model":profile.model.trim(),"max_tokens":profile.max_tokens,"messages":messages,"stream":true});
            if !system.is_empty() {
                body["system"] = json!(system.join("\n\n"))
            }
            for key in ["temperature", "top_p", "top_k"] {
                if nonempty(&params[key]) {
                    body[key] = params[key].clone()
                }
            }
            if !stop.is_empty() {
                body["stop_sequences"] = json!(stop)
            }
            body
        }
        Protocol::Gemini => {
            let mut config = json!({"maxOutputTokens":profile.max_tokens});
            for (from, to) in [
                ("temperature", "temperature"),
                ("top_p", "topP"),
                ("top_k", "topK"),
                ("frequency_penalty", "frequencyPenalty"),
                ("presence_penalty", "presencePenalty"),
                ("seed", "seed"),
            ] {
                if nonempty(&params[from]) {
                    config[to] = params[from].clone()
                }
            }
            if !stop.is_empty() {
                config["stopSequences"] = json!(stop)
            }
            let mut body = json!({"contents":messages,"generationConfig":config});
            if !system.is_empty() {
                body["systemInstruction"] = json!({"parts":[{"text":system.join("\n\n")}]})
            }
            body
        }
    };
    tools(profile, protocol, &mut body)?;
    Ok(body)
}

pub(crate) fn catalog(data: Value, profile: &Profile) -> Result<Vec<Model>> {
    let items = data
        .as_array()
        .or_else(|| data["data"].as_array())
        .or_else(|| data["models"].as_array())
        .context("返回内容没有模型列表")?;
    let mut entries = Vec::new();
    for v in items.iter().take(10_000) {
        let Some(id) = v["id"]
            .as_str()
            .or_else(|| v["name"].as_str())
            .or_else(|| v.as_str())
        else {
            continue;
        };
        let id = id.trim().trim_start_matches("models/");
        if id.is_empty() {
            continue;
        }
        let price = |field: &str| {
            v["pricing"][field]
                .as_f64()
                .or_else(|| v["pricing"][field].as_str()?.parse().ok())
                .map(|n: f64| n * 1_000_000.)
                .filter(|n| n.is_finite() && *n >= 0.)
        };
        let context_window = [
            "context_length",
            "context_window",
            "inputTokenLimit",
            "max_input_tokens",
        ]
        .into_iter()
        .find_map(|key| v[key].as_u64().map(|n| n as usize));
        entries.push(Model {
            id: id.to_string(),
            display_name: ["displayName", "display_name", "name"]
                .into_iter()
                .find_map(|key| v[key].as_str().map(String::from)),
            context_window,
            prompt_price_per_million: price("prompt"),
            completion_price_per_million: price("completion"),
            provider_name: Some(profile.name.clone()),
        });
    }
    entries.sort_by(|a, b| a.id.cmp(&b.id));
    entries.dedup_by(|a, b| a.id == b.id);
    ensure!(!entries.is_empty(), "服务没有返回可用模型");
    Ok(entries)
}
