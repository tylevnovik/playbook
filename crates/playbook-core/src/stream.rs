//! Transport chunks are not UTF-8 or SSE boundaries. Decode only complete
//! records. A truncated reply never becomes canonical story history.
use anyhow::{Context as _, Result, bail, ensure};
use serde_json::{Value, json};
use std::collections::BTreeMap;

#[derive(Default)]
pub(crate) struct Decoder {
    buffer: Vec<u8>,
    event: Vec<u8>,
    json: Option<bool>,
    calls: BTreeMap<usize, (String, String)>,
    pub done: bool,
    finished: bool,
    pub limited: bool,
    wrote: bool,
}

impl Decoder {
    pub fn push(&mut self, bytes: &[u8]) -> Result<String> {
        self.buffer.extend_from_slice(bytes);
        let mut output = String::new();
        if self.json.is_none() {
            if self.buffer.starts_with(&[0xef, 0xbb, 0xbf]) {
                self.buffer.drain(..3);
            }
            if let Some(b) = self
                .buffer
                .iter()
                .find(|b| !b.is_ascii_whitespace() && **b != 0xef && **b != 0xbb)
            {
                self.json = Some(matches!(b, b'{' | b'['));
            }
        }
        if self.json == Some(false) {
            let mut from = 0;
            while let Some(next) = self.buffer[from..].iter().position(|&b| b == b'\n') {
                let end = from + next;
                let mut line = &self.buffer[from..end];
                if line.last() == Some(&b'\r') {
                    line = &line[..line.len() - 1]
                }
                let data = line
                    .strip_prefix(b"data:")
                    .map(|s| s.strip_prefix(b" ").unwrap_or(s).to_vec());
                let blank = line.is_empty();
                from = end + 1;
                if let Some(data) = data {
                    if !self.event.is_empty() {
                        self.event.push(b'\n')
                    }
                    self.event.extend(data);
                    // Some compatible servers omit blank lines between chunks.
                    if self.event == b"[DONE]"
                        || serde_json::from_slice::<Value>(&self.event).is_ok()
                    {
                        self.dispatch(&mut output)?
                    }
                } else if blank {
                    self.dispatch(&mut output)?
                }
                if self.done {
                    break;
                }
            }
            self.buffer.drain(..from);
        }
        self.wrote |= !output.is_empty();
        Ok(output)
    }

    fn dispatch(&mut self, out: &mut String) -> Result<()> {
        if self.event.is_empty() {
            return Ok(());
        }
        let data = std::mem::take(&mut self.event);
        if data.trim_ascii() == b"[DONE]" {
            self.done = true;
            return Ok(());
        }
        let v: Value = serde_json::from_slice(&data).context("流式事件不是有效 JSON")?;
        self.decode(&v, out)
    }
    fn decode(&mut self, v: &Value, out: &mut String) -> Result<()> {
        if v.get("error").is_some_and(|e| !e.is_null()) || v["type"] == "error" {
            bail!("模型服务返回错误，请核对模型、参数和额度")
        }
        if let Some(arr) = v.as_array() {
            for item in arr {
                self.decode(item, out)?
            }
            return Ok(());
        }
        let choice = &v["choices"][0];
        if let Some(reason) = choice["finish_reason"].as_str() {
            self.finished = true;
            match reason {
                "length" => self.limited = true,
                "content_filter" => bail!("服务未返回可用的回复，已被内容过滤"),
                _ => {}
            }
        }
        let message = choice
            .get("delta")
            .or_else(|| choice.get("message"))
            .unwrap_or(choice);
        if let Some(s) = message["content"]
            .as_str()
            .or_else(|| message["text"].as_str())
            .or_else(|| message["refusal"].as_str())
        {
            out.push_str(s)
        }
        if let Some(items) = message["content"].as_array() {
            for item in items {
                if let Some(s) = item["text"].as_str() {
                    out.push_str(s)
                }
            }
        }
        if let Some(calls) = message["tool_calls"].as_array() {
            for (i, call) in calls.iter().enumerate() {
                self.function(
                    call["index"].as_u64().map_or(i, |i| i as usize),
                    &call["function"]["name"],
                    &call["function"]["arguments"],
                );
            }
        }
        let idx = v["index"].as_u64().unwrap_or(0) as usize;
        match v["type"].as_str() {
            Some("content_block_start") => self.anthropic(idx, &v["content_block"], out),
            Some("content_block_delta") => {
                let delta = &v["delta"];
                if let Some(s) = delta["text"].as_str() {
                    out.push_str(s)
                }
                if let Some(args) = delta["partial_json"].as_str() {
                    self.calls.entry(idx).or_default().1.push_str(args)
                }
            }
            Some("message_delta") => {
                if v["delta"]["stop_reason"] == "max_tokens" {
                    self.limited = true
                }
                self.finished = v["delta"]["stop_reason"].is_string();
            }
            Some("message_stop") => self.done = true,
            _ => {}
        }
        if let Some(items) = v["content"].as_array() {
            for (i, item) in items.iter().enumerate() {
                self.anthropic(i, item, out)
            }
        }
        let candidate = &v["candidates"][0];
        if let Some(reason) = candidate["finishReason"].as_str() {
            self.finished = true;
            if reason == "MAX_TOKENS" {
                self.limited = true
            }
            if matches!(
                reason,
                "SAFETY" | "RECITATION" | "BLOCKLIST" | "PROHIBITED_CONTENT"
            ) {
                bail!("模型服务中止了回复（{reason}）")
            }
        }
        if let Some(items) = candidate["content"]["parts"].as_array() {
            for item in items {
                if item["thought"] == true {
                    continue;
                }
                if let Some(s) = item["text"].as_str() {
                    out.push_str(s)
                }
                if let Some(call) = item.get("functionCall") {
                    self.function(self.calls.len(), &call["name"], &call["args"])
                }
            }
        }
        Ok(())
    }
    fn anthropic(&mut self, idx: usize, item: &Value, out: &mut String) {
        match item["type"].as_str() {
            Some("text") => {
                if let Some(s) = item["text"].as_str() {
                    out.push_str(s)
                }
            }
            Some("tool_use") => {
                let args = &item["input"];
                self.function(
                    idx,
                    &item["name"],
                    if args.as_object().is_some_and(|o| o.is_empty()) {
                        &Value::Null
                    } else {
                        args
                    },
                )
            }
            _ => {}
        }
    }
    fn function(&mut self, index: usize, name: &Value, args: &Value) {
        let call = self.calls.entry(index).or_default();
        if let Some(s) = name.as_str() {
            call.0.push_str(s)
        }
        if let Some(s) = args.as_str() {
            call.1.push_str(s)
        } else if !args.is_null() {
            call.1.push_str(&args.to_string())
        }
    }
    pub fn finish(mut self) -> Result<(String, bool)> {
        let mut out = String::new();
        if self.json == Some(true) {
            let data: Value =
                serde_json::from_slice(&self.buffer).context("模型回复不是有效 JSON")?;
            self.decode(&data, &mut out)?;
        } else {
            if !self.done {
                out.push_str(&self.push(b"\n\n")?)
            }
            ensure!(
                self.done || self.finished,
                "流式连接提前关闭。请检查网络，然后重新生成"
            );
        }
        for (_, (name, params)) in self.calls {
            let args = serde_json::from_str::<Value>(&params).unwrap_or(Value::String(params));
            let call = json!({"tool":name,"arguments":args,"executed":false});
            out.push_str(&format!("\n\n```json\n{call:#}\n```"));
        }
        ensure!(
            self.wrote || !out.trim().is_empty(),
            "模型没有返回文本。请检查回复上限或工具配置"
        );
        Ok((out, self.limited))
    }
}
