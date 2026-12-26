# Playbook

**English** · [简体中文](README.zh-CN.md) · [User guide and migration](docs/native-guide.md) · [Architecture and measurements (中文)](docs/native-architecture.md)

Playbook is a local writing studio for roleplay. Build a cast, link a world book and play through different versions of the same scene. Write offline or connect a model to take the next turn. Inspect the prompt before you send it.

The Windows desktop app is written in Rust with [GPUI Liquid Glass](https://github.com/tylevnovik/gpui-liquid-glass) and Direct3D 11. The editor, prompt engine, model client, file exchange and SQLite storage run in one native application. Android and web use the [Flutter client](docs/flutter.md).

![Playbook Desk showing the harbor story, cast and world books](docs/native/desk.png)

## Begin with a letter

1. Download and extract [Playbook-Native-Windows-x64.zip](https://github.com/tylevnovik/playbook/releases/latest/download/Playbook-Native-Windows-x64.zip) and double-click `playbook.exe`. Choose English under **设置 → 外观与输入** (Settings → Appearance). Open the featured story on the Desk to meet the archivist. You can write without a model key.
2. Enter `/dm A letter with tomorrow's postmark lands on the table.` and choose **Add only**. Try `/as 林夜 Don't open it yet.` to speak as the archivist.
3. Record “Every clock in the city is twelve minutes slow” under **Story state**. Write your next line, then open **Prompt** to inspect active clues, history and remaining context.
4. Try a different ending by branching from a message. You can also select a passage to rewrite or continue. F1 opens the guide and Ctrl + K searches across stories and reference material.

Use the image button in the chat header to preview the built-in harbor scene, swap a portrait or turn the artwork off.

![Writing at night with a character portrait, scene background and story state](docs/native/scene.png)

## What you can do

| Task | Features |
| --- | --- |
| Set the stage | Empty or group chats, speaker queues, personas, narration, character cards, greetings and sample dialogue |
| Track continuity | World book keywords, exclusions, depth, probability, delay, retention and cooldown. Toggle notes on characters, places, events, relationships, boundaries or style |
| Revise a scene | Selectable Markdown, in-place edits, passage rewrites, alternate replies, canonical paths, search across branches and local per-chat drafts |
| Check the context | Live prompt preview, summaries, prompt presets, regex replacements, quick replies with variables, speaker and turn estimates |
| Organize references | Backgrounds, character sprites, attachments and a gallery viewer. Extract suggested characters and lore from text or a chat and review each before import |
| Exchange files | Playbook backups and sessions, SillyTavern PNG / JSON character cards, World Info, JSONL, Group and prompt presets. Use Playbook JSON to retain a complete branch tree |

Configure an OpenAI-compatible endpoint, Anthropic Messages or native Gemini under **Settings → Models**. The client supports loopback servers, streaming, cancellation, retry, sampler presets and per-chat model selection. Remote endpoints require HTTPS and a key. A connection test sends a short generation request that may cost credits. Returned tool calls are displayed as data.

## Move an existing library

The default database is `%LOCALAPPDATA%\Playbook\Native\playbook-native.sqlite3`. The app does not scan for earlier installations. Export a full JSON backup from the older app, import it in **Settings → Data**, and review counts before confirming. You can also migrate from `playbook.db` and `shared_preferences.json`. See [migration, backups and rollback](docs/native-guide.md#migration-and-recovery).

Playbook saves a checkpoint before replacing or resetting the library. Portable exports omit API keys and unsent drafts. Local credentials are protected with DPAPI under your Windows account. Chats, images and exported content are plaintext. Older backup files may contain credentials.

## Run from source

Use Windows x64, Rustup, the MSVC C++ build tools and a Windows SDK with `fxc.exe`. The repository pins the Rust version and dependency graph in `rust-toolchain.toml` and `Cargo.lock`. The first build downloads dependencies.

```powershell
git clone https://github.com/tylevnovik/playbook.git
Set-Location playbook
.\run-playbook.ps1
```

```powershell
# Develop with an isolated library
.\run-playbook.ps1 -DebugBuild -DataDir "$env:TEMP\Playbook-Trial"

# Check formatting, Clippy, tests and temporary storage
.\scripts\verify-windows.ps1

# Also exercise a native window with default and solid rendering
.\scripts\verify-windows.ps1 -Replay -Solid

# Build, unpack and verify the portable package with Python 3.11+
python scripts/package-windows.py
```

The unsigned executable and notices are in `dist\Playbook-Native-Windows-x64` with a ZIP and SHA-256 file alongside. The destination computer needs no build tools. Start with the [desktop entry point](crates/playbook-desktop/src/main.rs), [standalone core](crates/playbook-core/src/lib.rs) or [architecture and benchmark notes](docs/native-architecture.md).

## License

[MIT](LICENSE). The Windows package includes a dependency inventory and third-party notices.
