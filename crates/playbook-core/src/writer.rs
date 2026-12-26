//! The UI owns one handle. Dropping it waits for the final transaction.
//! A failed write blocks later deltas until a full resync, preventing a
//! successful later delta from hiding a missing parent row.
use crate::{Archive, Change, Database};
use anyhow::{Result, anyhow};
use std::{
    sync::mpsc::{self, SyncSender},
    thread::JoinHandle,
};

enum Command {
    Change(Change),
    Replace(Box<Archive>, bool, mpsc::Sender<Result<()>>),
    Barrier(mpsc::Sender<Result<()>>),
    Stop,
}

#[derive(Debug)]
pub enum StorageEvent {
    /// A transaction was rolled back. Downstream deltas wait for a resync.
    WriteFailed(String),
    /// SQLite has committed. Further saves must continue even if the backup
    /// directory is inaccessible or full.
    BackupFailed(String),
    BackupRecovered,
}

pub struct Writer {
    tx: SyncSender<Command>,
    worker: Option<JoinHandle<()>>,
}

impl Writer {
    pub fn start(mut db: Database) -> Result<(Self, async_channel::Receiver<StorageEvent>)> {
        let (tx, rx) = mpsc::sync_channel(32);
        let (errors, events) = async_channel::unbounded();
        let worker = std::thread::Builder::new()
            .name("playbook-sqlite".into())
            .spawn(move || {
                let mut failure = None;
                let mut backup_failed = false;
                while let Ok(command) = rx.recv() {
                    match command {
                        Command::Stop => break,
                        Command::Change(change) => {
                            if failure.is_some() {
                                continue;
                            }
                            match db.write(change) {
                                Err(e) => {
                                    let _ = errors
                                        .try_send(StorageEvent::WriteFailed(format!("{e:#}")));
                                    failure = Some(e.to_string());
                                }
                                Ok(Some(chat)) => match db.backup_room(&chat) {
                                    Err(e) => {
                                        backup_failed = true;
                                        let _ = errors
                                            .try_send(StorageEvent::BackupFailed(format!("{e:#}")));
                                    }
                                    Ok(()) if backup_failed => {
                                        backup_failed = false;
                                        let _ = errors.try_send(StorageEvent::BackupRecovered);
                                    }
                                    Ok(()) => {}
                                },
                                Ok(None) => {}
                            }
                        }
                        Command::Replace(data, checkpoint, reply) => {
                            let result = db.replace(&data, checkpoint);
                            if result.is_ok() {
                                failure = None
                            }
                            let _ = reply.send(result);
                        }
                        Command::Barrier(reply) => {
                            let _ = reply
                                .send(failure.as_ref().map_or(Ok(()), |s| Err(anyhow!("{s}"))));
                        }
                    }
                }
            })?;
        Ok((
            Self {
                tx,
                worker: Some(worker),
            },
            events,
        ))
    }
    fn queue(&self, command: Command) -> Result<()> {
        self.tx
            .send(command)
            .map_err(|_| anyhow!("数据库写入进程已停止"))
    }
    pub fn save(&self, change: Change) -> Result<()> {
        self.queue(Command::Change(change))
    }
    pub fn flush(&self) -> Result<()> {
        let (tx, rx) = mpsc::channel();
        self.queue(Command::Barrier(tx))?;
        rx.recv()?
    }
    pub fn replace(&self, archive: Archive, checkpoint: bool) -> Result<()> {
        let (tx, rx) = mpsc::channel();
        self.queue(Command::Replace(Box::new(archive), checkpoint, tx))?;
        rx.recv()?
    }
}

impl Drop for Writer {
    fn drop(&mut self) {
        let _ = self.tx.send(Command::Stop);
        if let Some(worker) = self.worker.take() {
            let _ = worker.join();
        }
    }
}
