//! Only connect to ephemeral loopback endpoints. No credentials or live APIs.
use playbook_core::*;
use serde_json::{Value, json};
use std::{
    io::{Read, Write},
    net::{TcpListener, TcpStream},
    sync::mpsc,
    thread,
    time::Duration,
};

fn read_request(s: &mut TcpStream) -> (String, Value) {
    let mut buf = vec![];
    s.set_read_timeout(Some(Duration::from_secs(5))).unwrap();
    let mut chunk = [0; 2048];
    loop {
        let n = s.read(&mut chunk).unwrap();
        assert_ne!(n, 0);
        buf.extend_from_slice(&chunk[..n]);
        let Some(end) = buf.windows(4).position(|s| s == b"\r\n\r\n") else {
            continue;
        };
        let header = String::from_utf8(buf[..end].to_vec())
            .unwrap()
            .to_lowercase();
        let len = header
            .lines()
            .find_map(|s| s.strip_prefix("content-length: "))
            .map_or(0, |n| n.parse().unwrap());
        if buf.len() >= end + 4 + len {
            return (
                header,
                if len == 0 {
                    Value::Null
                } else {
                    serde_json::from_slice(&buf[end + 4..end + 4 + len]).unwrap()
                },
            );
        }
    }
}
fn serve(
    kind: &str,
    suffix: &str,
    status: u16,
    body: &'static str,
) -> (Profile, thread::JoinHandle<(String, Value)>) {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let profile = Profile {
        base_url: format!("http://{}{suffix}", listener.local_addr().unwrap()),
        api_key: "test-only".into(),
        provider_type: kind.into(),
        model: "test-model".into(),
        ..Profile::default()
    };
    let handle = thread::spawn(move || {
        let (mut s, _) = listener.accept().unwrap();
        let request = read_request(&mut s);
        write!(s,"HTTP/1.1 {status} Test\r\nContent-Type: text/event-stream\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",body.len()).unwrap();
        for b in body.as_bytes().chunks(3) {
            if s.write_all(b).is_err() {
                break;
            }
        }
        request
    });
    (profile, handle)
}
fn exchange(profile: Profile) -> Result<(String, bool), String> {
    let mut preview = Preview::task(&profile, "SYS1", "question").unwrap();
    preview.blocks.insert(
        1,
        Block {
            name: "lore".into(),
            role: "system".into(),
            content: "SYS2".into(),
            tokens: 1,
            attachments: vec![],
        },
    );
    preview
        .blocks
        .last_mut()
        .unwrap()
        .attachments
        .push(Attachment {
            path: "data:image/png;base64,eHl6".into(),
            mime_type: "image/png".into(),
        });
    let job = Job::generate(profile, preview, vec!["STOP".into()]).unwrap();
    let mut reply = String::new();
    while let Ok(event) = job.events.recv_blocking() {
        match event {
            Update::Text(t) => reply.push_str(&t),
            Update::Error(e) => return Err(e),
            Update::Done { limited } => return Ok((reply, limited)),
            _ => panic!("unexpected catalog"),
        }
    }
    panic!("job did not deliver a terminal event")
}

#[test]
fn openai_family_utf8_sse_and_queue() {
    for (kind, path, expected) in [
        ("openai", "/v1/", "/v1"),
        ("deepseek", "", "/v1"),
        ("mimo", "/api", "/api/v1"),
        ("tokenPlan", "/v1", "/v1"),
        ("gemini", "/v1beta/openai", "/v1beta/openai"),
    ] {
        let (mut profile, server) = serve(
            kind,
            path,
            200,
            "data: {\"choices\":[{\"delta\":{\"content\":\"你好\"}}]}\r\n\r\n: heartbeat\n\ndata: {\"choices\":[{\"delta\":{\"content\":\"🌊\"},\"finish_reason\":\"length\"}]}\n\ndata: [DONE]\n\n",
        );
        profile.params.temperature = Some(0.65);
        profile.tools_json = Some(r#"[{"type":"function","function":{"name":"example"}}]"#.into());
        profile.tool_choice = Some("auto".into());
        assert_eq!(exchange(profile).unwrap(), ("你好🌊".into(), true));
        let (head, body) = server.join().unwrap();
        assert!(head.starts_with(&format!("post {expected}/chat/completions ")));
        assert!(head.contains("authorization: bearer test-only"));
        assert_eq!(
            body["messages"][2]["content"][1]["image_url"]["url"],
            "data:image/png;base64,eHl6"
        );
        assert_eq!(body["temperature"], 0.65);
        assert_eq!(body["stop"], json!(["STOP"]));
        assert_eq!(body["tool_choice"], "auto");
        assert!(body.get("logprobs").is_none());
    }
}
#[test]
fn anthropic_preserves_multiple_system_messages() {
    let (p, server) = serve(
        "anthropic",
        "/v1",
        200,
        "event: content_block_delta\ndata: {\"type\":\"content_block_delta\",\"delta\":{\"type\":\"text_delta\",\"text\":\"你好\"}}\n\nevent: message_stop\ndata: {\"type\":\"message_stop\"}\n\n",
    );
    assert_eq!(exchange(p).unwrap(), ("你好".into(), false));
    let (head, body) = server.join().unwrap();
    assert!(head.starts_with("post /v1/messages "));
    assert!(head.contains("x-api-key: test-only"));
    assert_eq!(body["system"], "SYS1\n\nSYS2");
    assert_eq!(body["messages"][0]["role"], "user");
    assert_eq!(body["messages"][0]["content"][1]["source"]["data"], "eHl6");
}
#[test]
fn gemini_does_not_put_credentials_in_the_url() {
    let (p, server) = serve(
        "gemini",
        "",
        200,
        r#"{"candidates":[{"content":{"parts":[{"text":"hidden","thought":true},{"text":"晴天"}]},"finishReason":"STOP"}]}"#,
    );
    assert_eq!(exchange(p).unwrap(), ("晴天".into(), false));
    let (head, body) = server.join().unwrap();
    assert!(head.starts_with("post /v1beta/models/test-model:streamgeneratecontent?alt=sse http"));
    assert!(head.contains("x-goog-api-key: test-only"));
    assert_eq!(
        body["systemInstruction"]["parts"][0]["text"],
        "SYS1\n\nSYS2"
    );
    assert_eq!(
        body["contents"][0]["parts"][1]["inlineData"]["mimeType"],
        "image/png"
    );
}
#[test]
fn tool_calls_are_inert_and_concatenated() {
    let (p, server) = serve(
        "openai",
        "",
        200,
        concat!(
            "data: {\"choices\":[{\"delta\":{\"tool_calls\":[{\"index\":0,\"function\":{\"name\":\"weather\",\"arguments\":\"{\\\"city\\\":\"}}]}}]}\n\n",
            "data: {\"choices\":[{\"delta\":{\"tool_calls\":[{\"index\":0,\"function\":{\"arguments\":\"\\\"London\\\"}\"}}]},\"finish_reason\":\"tool_calls\"}]}\n\n",
            "data: [DONE]\n\n"
        ),
    );
    let (text, _) = exchange(p).unwrap();
    assert!(
        text.contains("weather") && text.contains("London") && text.contains("\"executed\": false")
    );
    server.join().unwrap();
}
#[test]
fn errors_do_not_echo_secrets_or_accept_partial_streams() {
    for (status, text, expected) in [
        (401, "error test-only", "401"),
        (302, "redirect test-only", "302"),
        (
            200,
            "data: {\"choices\":[{\"delta\":{\"content\":\"partial\"}}]}\n\n",
            "提前",
        ),
        (
            200,
            "data: {\"error\":{\"message\":\"test-only\"}}\n\n",
            "错误",
        ),
    ] {
        let (p, server) = serve("openai", "", status, text);
        let error = exchange(p).unwrap_err();
        assert!(
            error.contains(expected) && !error.contains("test-only"),
            "{error}"
        );
        server.join().unwrap();
    }
}
#[test]
fn discover_models_and_prices() {
    let (p, server) = serve(
        "openai",
        "",
        200,
        r#"{"data":[{"id":"z"},{"id":"a","context_length":4096,"pricing":{"prompt":"0.000003"}},{"id":"z"}]}"#,
    );
    let job = Job::models(p).unwrap();
    let Update::Catalog(models) = job.events.recv_blocking().unwrap() else {
        panic!()
    };
    assert_eq!(models.len(), 2);
    assert_eq!(models[0].context_window, Some(4096));
    assert_eq!(models[0].prompt_price_per_million, Some(3.));
    assert!(server.join().unwrap().0.starts_with("get /v1/models "));
}
#[test]
fn cancelling_a_stalled_stream_closes_the_channel() {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let profile = Profile {
        base_url: format!("http://{}", listener.local_addr().unwrap()),
        model: "test".into(),
        ..Profile::default()
    };
    let (tx, rx) = mpsc::channel();
    let wait = thread::spawn(move || {
        let (mut s, _) = listener.accept().unwrap();
        read_request(&mut s);
        write!(s,"HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\n\r\ndata: {{\"choices\":[{{\"delta\":{{\"content\":\"a\"}}}}]}}\n\n").unwrap();
        let _ = rx.recv_timeout(Duration::from_secs(4));
    });
    let preview = Preview::task(&profile, "Test", "Hi").unwrap();
    let job = Job::generate(profile, preview, vec![]).unwrap();
    assert!(matches!(job.events.recv_blocking(), Ok(Update::Text(_))));
    let start = std::time::Instant::now();
    job.cancel.cancel();
    assert!(job.events.recv_blocking().is_err());
    assert!(start.elapsed() < Duration::from_secs(2));
    tx.send(()).unwrap();
    wait.join().unwrap();
}
