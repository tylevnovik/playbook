//! Ephemeral loopback only. The replay never opens the user's database and
//! never consults the network to simulate a session.
use anyhow::{Context as _, Result, ensure};
use serde_json::{Value, json};
use std::{
    io::{Read, Write},
    net::{TcpListener, TcpStream},
    sync::{
        Arc,
        atomic::{AtomicBool, Ordering},
    },
    thread,
    time::Duration,
};

pub struct Endpoint {
    pub url: String,
    stop: Arc<AtomicBool>,
    worker: Option<thread::JoinHandle<()>>,
}
impl Endpoint {
    pub fn start() -> Result<Self> {
        let socket = TcpListener::bind("127.0.0.1:0")?;
        socket.set_nonblocking(true)?;
        let url = format!("http://{}", socket.local_addr()?);
        let stop = Arc::new(AtomicBool::new(false));
        let end = stop.clone();
        let worker = thread::spawn(move || {
            let mut children = vec![];
            while !end.load(Ordering::SeqCst) {
                if let Ok((stream, _)) = socket.accept() {
                    let flag = end.clone();
                    children.push(thread::spawn(move || {
                        if let Err(error) = reply(stream, flag) {
                            eprintln!("Loopback fixture: {error:#}");
                        }
                    }));
                } else {
                    thread::sleep(Duration::from_millis(8))
                }
            }
            for h in children {
                let _ = h.join();
            }
        });
        Ok(Self {
            url,
            stop,
            worker: Some(worker),
        })
    }
}
impl Drop for Endpoint {
    fn drop(&mut self) {
        self.stop.store(true, Ordering::SeqCst);
        if let Some(h) = self.worker.take() {
            let _ = h.join();
        }
    }
}

fn reply(mut sock: TcpStream, stop: Arc<AtomicBool>) -> Result<()> {
    // Windows passes the listener's nonblocking mode to accepted sockets.
    // Each connection has its own worker. Wait for its request bytes even
    // when the TCP handshake completes before the client writes the GET.
    sock.set_nonblocking(false)?;
    sock.set_read_timeout(Some(Duration::from_secs(3)))?;
    sock.set_write_timeout(Some(Duration::from_secs(3)))?;
    let mut bytes = vec![];
    let body = loop {
        let mut chunk = [0; 8192];
        let n = sock.read(&mut chunk)?;
        ensure!(n != 0 && bytes.len() < 2_000_000, "invalid request");
        bytes.extend_from_slice(&chunk[..n]);
        let Some(end) = bytes.windows(4).position(|s| s == b"\r\n\r\n") else {
            continue;
        };
        let header = std::str::from_utf8(&bytes[..end])?.to_ascii_lowercase();
        if header.starts_with("get /v1/models") {
            let files = json!({"data":[{"id":"test-a","context_length":16000},{"id":"test-b"}]})
                .to_string();
            write!(
                sock,
                "HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: {}\r\n\r\n{files}",
                files.len()
            )?;
            return Ok(());
        }
        let len = header
            .lines()
            .find_map(|line| line.strip_prefix("content-length: "))
            .context("no length")?
            .parse::<usize>()?;
        if bytes.len() >= end + 4 + len {
            break serde_json::from_slice::<Value>(&bytes[end + 4..end + 4 + len])?;
        }
    };
    let input = body["messages"].as_array().context("no messages")?;
    let last = input.last().context("empty prompt")?["content"]
        .as_str()
        .unwrap_or("");
    let system = input[0]["content"].as_str().unwrap_or("");
    write!(
        sock,
        "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nConnection: close\r\n\r\n"
    )?;
    let reply = if system == pb::EXTRACT {
        vec![
            r#"{"characters":[{"name":"艾琳","description":"看守灯塔的报务员","tags":["灯塔"]}],"entries":[{"name":"灰潮","keywords":["灰潮"],"content":"日落之后才能看见的逆流。","category":"event"}]}"#,
        ]
    } else if last == pb::SUMMARY {
        vec!["钟声过后，众人沿着旧码头寻找失踪的船。"]
    } else if last.starts_with("Continue immediately") {
        vec!["海风正暖。"]
    } else if last.starts_with("Rewrite only") {
        vec!["风吹开了信封的一角。"]
    } else if last == "Connection test" {
        vec!["OK"]
    } else {
        vec![
            "[林夜]: 风穿过长廊。",
            "**第十二声**还没有响。",
            "\n[DM]: 潮水漫上第三级台阶。",
        ]
    };
    for piece in reply {
        let data = json!({"choices":[{"delta":{"content":piece}}]});
        write!(sock, "data: {data}\n\n")?;
        sock.flush()?;
        if last.contains("等待取消") {
            for _ in 0..400 {
                if stop.load(Ordering::SeqCst) {
                    break;
                }
                thread::sleep(Duration::from_millis(20));
            }
            return Ok(());
        }
        if last.contains("测试断流") {
            return Ok(());
        }
        thread::sleep(Duration::from_millis(if last.contains("后台写作") {
            230
        } else {
            40
        }));
    }
    write!(sock, "data: [DONE]\n\n")?;
    Ok(())
}
use super::pb;

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::mpsc;

    #[test]
    fn catalog_get_may_arrive_after_accept() -> Result<()> {
        let listener = TcpListener::bind("127.0.0.1:0")?;
        listener.set_nonblocking(true)?;
        let mut client = TcpStream::connect(listener.local_addr()?)?;
        client.set_read_timeout(Some(Duration::from_secs(4)))?;
        let (server, _) = listener.accept()?;
        let (ready, wait) = mpsc::channel();
        let worker = thread::spawn(move || {
            ready.send(()).unwrap();
            reply(server, Arc::new(AtomicBool::new(false)))
        });
        wait.recv_timeout(Duration::from_secs(4))?;
        // A connection may be open before the client has sent any bytes.
        thread::sleep(Duration::from_millis(50));
        let send = client.write_all(b"GET /v1/models HTTP/1.1\r\nHost: localhost\r\n\r\n");
        let mut response = String::new();
        let read = client.read_to_string(&mut response);
        worker.join().unwrap()?;
        send?;
        read?;
        let (_, body) = response.split_once("\r\n\r\n").context("no catalog body")?;
        let catalog: Value = serde_json::from_str(body)?;
        assert_eq!(catalog["data"].as_array().unwrap().len(), 2);
        Ok(())
    }
}
