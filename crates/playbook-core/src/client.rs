use crate::{Model, Preview, Profile, stream::Decoder, wire};
use anyhow::{Context as _, Result, anyhow, bail, ensure};
use async_channel::{Receiver, Sender};
use futures_util::StreamExt;
use std::{sync::OnceLock, time::Duration};
use tokio::{runtime::Runtime, sync::watch};

#[derive(Clone)]
pub struct Cancel(watch::Sender<bool>);
impl Cancel {
    pub fn cancel(&self) {
        self.0.send_replace(true);
    }
    pub fn same(&self, other: &Self) -> bool {
        self.0.same_channel(&other.0)
    }
}
pub struct Job {
    pub cancel: Cancel,
    pub events: Receiver<Update>,
}
#[derive(Debug)]
pub enum Update {
    Text(String),
    Done { limited: bool },
    Catalog(Vec<Model>),
    Error(String),
}

fn runtime() -> Result<&'static Runtime> {
    static RUNTIME: OnceLock<std::io::Result<Runtime>> = OnceLock::new();
    RUNTIME
        .get_or_init(|| {
            tokio::runtime::Builder::new_multi_thread()
                .worker_threads(2)
                .thread_name("playbook-http")
                .enable_all()
                .build()
        })
        .as_ref()
        .map_err(|e| anyhow!("无法启动网络运行时 · {e}"))
}
fn client(local: bool) -> Result<&'static reqwest::Client> {
    static LOCAL: OnceLock<reqwest::Result<reqwest::Client>> = OnceLock::new();
    static REMOTE: OnceLock<reqwest::Result<reqwest::Client>> = OnceLock::new();
    let entry = if local { &LOCAL } else { &REMOTE };
    entry
        .get_or_init(|| {
            let builder = reqwest::Client::builder()
                .redirect(reqwest::redirect::Policy::none())
                .connect_timeout(Duration::from_secs(18))
                .read_timeout(Duration::from_secs(120))
                .timeout(Duration::from_secs(600))
                .pool_idle_timeout(Duration::from_secs(75));
            if local {
                builder.no_proxy().build()
            } else {
                builder.build()
            }
        })
        .as_ref()
        .map_err(|_| anyhow!("无法初始化 HTTP 客户端"))
}

fn network(e: reqwest::Error) -> anyhow::Error {
    if e.is_timeout() {
        anyhow!("服务响应超时，请重试")
    } else if e.is_connect() {
        anyhow!("无法连接模型服务，请检查网络、TLS 证书和接口地址")
    } else if e.is_builder() {
        anyhow!("请求参数无效，请检查接口地址和密钥")
    } else {
        anyhow!("网络传输中断，请重试")
    }
}

async fn run(
    profile: Profile,
    task: Option<(Preview, Vec<String>)>,
    output: &Sender<Update>,
) -> Result<Update> {
    let catalog = task.is_none();
    let body = task
        .map(|(preview, stop)| wire::encode(&profile, &preview, &stop))
        .transpose()?;
    let response = profile
        .request(client(profile.local())?, body)?
        .send()
        .await
        .map_err(network)?;
    let status = response.status().as_u16();
    if !(200..300).contains(&status) {
        // Do not echo untrusted bodies, request headers or URLs into the UI.
        let reason = match status {
            300..=399 => "接口返回重定向，请填写最终的服务地址",
            400 | 422 => "参数不受支持，请检查采样设置、图片和工具",
            401 | 403 => "密钥无效或没有模型权限",
            402 => "余额或配额不足",
            404 => "请检查模型 ID 和接口地址",
            413 => "输入内容或附件太大",
            429 => "请求过于频繁或额度不足",
            500..=599 => "服务暂时不可用，请稍后重试",
            _ => "请求未成功，请检查服务配置",
        };
        bail!("HTTP {status} · {reason}")
    }
    let mut stream = response.bytes_stream();
    let mut decoder = Decoder::default();
    let mut raw = Vec::new();
    let mut size = 0;
    while let Some(chunk) = stream.next().await {
        let chunk = chunk.map_err(network)?;
        size += chunk.len();
        ensure!(size <= 32 * 1024 * 1024, "服务返回内容超过 32 MiB");
        if catalog {
            raw.extend_from_slice(&chunk);
            continue;
        }
        let text = decoder.push(&chunk)?;
        if !text.is_empty() {
            output.send(Update::Text(text)).await?
        }
        if decoder.done {
            break;
        }
    }
    if catalog {
        let v = serde_json::from_slice(&raw).context("模型目录不是有效 JSON")?;
        Ok(Update::Catalog(wire::catalog(v, &profile)?))
    } else {
        let (final_text, limited) = decoder.finish()?;
        if !final_text.is_empty() {
            output.send(Update::Text(final_text)).await?
        }
        Ok(Update::Done { limited })
    }
}

impl Job {
    pub fn generate(profile: Profile, view: Preview, stops: Vec<String>) -> Result<Self> {
        Self::start(profile, Some((view, stops)))
    }
    pub fn models(profile: Profile) -> Result<Self> {
        Self::start(profile, None)
    }
    fn start(profile: Profile, task: Option<(Preview, Vec<String>)>) -> Result<Self> {
        profile.ready()?;
        let (tx, events) = async_channel::bounded(64);
        let (handle, mut cancel) = watch::channel(false);
        runtime()?.spawn(async move {
            tokio::select! {
                biased;
                _ = cancel.changed() => {},
                _ = tx.closed() => {},
                result = run(profile, task, &tx) => {
                    let update = match result {
                        Ok(v) => v,
                        Err(e) => Update::Error(e.to_string()),
                    };
                    let _ = tx.send(update).await;
                }
            }
        });
        Ok(Self {
            cancel: Cancel(handle),
            events,
        })
    }
}
