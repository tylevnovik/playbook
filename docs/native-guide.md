# Playbook for Windows

Extract the archive and open `playbook.exe`. This is a native x64 desktop application. A Rust toolchain, Flutter, Python and a browser runtime are unnecessary on the destination computer. The build is unsigned. Check the ZIP against its accompanying SHA-256 file using `Get-FileHash` before installing.

## Start a story

1. Choose the featured story on the Desk or create a new chat. Select several characters for a group, or leave the cast empty. The starter characters and world books can be edited or removed.
2. Enter `/dm The clock strikes twelve.` and choose **Add only**. That writes a local line without contacting any model. A draft belongs to its conversation and survives restarting the app.
3. Write a question. Open **Prompt** to inspect the draft, the active story constraints, matched lore and remaining budget. Copy the full preview to inspect it elsewhere.
4. Choose **Settings → Models** to enable generation. F1 opens the built-in guide, and Esc returns to the previous view. You can switch language, theme, materials, message size, motion and Enter behavior in the appearance settings.

## Set up the scene

The featured chat opens with a greeting from 林夜, the archivist, with her portrait and Fog Harbor in the background. Select the image button **Scene artwork** in the chat header, or open **More → Chat settings → Visuals** to preview backgrounds and individual sprites. Try **Built-in · Fog Harbor** and **Use character portrait**. Choose **None** and save to clear a selection. Add custom backgrounds and sprites to **Media** first.

Chats, characters, world book entries and media have page controls above and below lists longer than 24 items. Click the current page, type a number and press Enter, or drag the slider and release it on the desired page. Esc cancels. Ctrl + K or Ctrl + F searches across pages.

## Connect a model

Edit an existing profile or add your own. Fill in its protocol, API base URL, model ID and key. Save it and select **Test**. This sends a short generation request that can use provider credits. Model discovery is optional. Built-in model IDs are editable starting points, and availability depends on the provider and account.

For OpenAI-compatible servers, use a versioned base such as `https://example.org/v1`. The application appends the operation path. Loopback servers such as `http://127.0.0.1:1234/v1` may omit the key. Remote endpoints require HTTPS and a key. There are also profiles for DeepSeek, MiMo, MiMo Token Plan, Anthropic Messages and native Gemini. Image, sampling and tool support depends on the selected endpoint.

The default applies to chats without an override. Use **More → Chat settings** for a chat-specific model, identity or prompt preset. Profile copies omit keys. Changing a server address or protocol requires clearing or replacing the previous key. Playbook uses the current Windows account to protect saved credentials with DPAPI.

Generating, continuing, rewriting, summarizing and extracting lore send the relevant text and attachments to the configured server. Review what you share. Returned tool calls are displayed as data. Playbook never runs a returned command. The chat history, images, drafts and backups themselves are plain local data.

## Write and revise

| Goal | Controls |
| --- | --- |
| Change speaker | Use the identity picker, `/user I look around.`, `/dm Fog rolls in.` or `/as "Jane Doe" Welcome.`. Use the actual name from your library |
| Keep track of facts | Use **Story state** to add character, location, event, relationship, boundary or style notes. Uncheck an item to keep the note outside the next prompt |
| Trigger lore | Link a book to a chat or character. Set primary and secondary phrases, exclusions, case and word handling, priority, probability, delay, sticky and cooldown turns. Inspect actual matches in **Prompt** |
| Try another ending | Use **Regenerate** for a sibling reply or **Branch from here** to start from an earlier message. Click a branch counter to compare or switch. A canonical sibling takes precedence when following a path |
| Revise a passage | In **Rewrite selection**, select part of the editor text and choose to replace the span or continue immediately after it. A blank selection means the whole message. Generation creates a new branch |
| Fix a typo | **Edit** changes the message in place. Deleting a message removes its descendant branches after confirmation |
| Extract setting details | Paste text or pick a chat in **Extract lore**. Review the results, select the items to keep and choose a new or existing world book. If you change the source, a warning identifies the previous results. Choose **Extract** again to refresh them |
| Add images | Attach a file or gallery image in the composer. Click a picture in a message or in Media to enlarge it. Use the arrow keys to browse the collection |
| Find a line | Ctrl + K searches chats, including alternate messages, characters, books, entries and media. Selecting a message opens the matching branch. **Jump to latest** resumes following the newest reply |
| Inspect usage | **More → Statistics** shows speaker and turn estimates on the current branch. Export detailed statistics as JSON. These counts are approximations and cannot determine a bill |

Stopping generation keeps your sent line. A truncated reply is not committed. You can continue working in another chat while a request runs. Only the source chat receives its result. Quick replies accept `{{user}}`, `{{char}}`, `{{characters}}`, `{{date}}` and `{{time}}`. Group controls guide the model and preserve scheduling metadata. No unattended request loop is started.

## Migration and recovery

The default database directory is `%LOCALAPPDATA%\Playbook\Native`. Choose **Settings → Data → Open folder** to locate it. Playbook never scans for an old library on startup. To try migration separately, run the following in PowerShell.

```powershell
.\playbook.exe --data-dir "D:\Playbook Trial"
```

A command-line directory takes priority over `PLAYBOOK_HOME`. Use a writable local directory. Only one writer may open a directory at once.

**If the earlier app works**, export a full Playbook backup from it. Keep the original. Select **Full backup → Import** in the native Data settings, choose the v1/v2 JSON and check the counts before confirming. Inspect chats, alternate replies, linked lore, personas and model settings after the import. Old exports may contain plaintext API keys.

**If you only have old files**, close the old app first. Keep its data directory intact, including any WAL and SHM files. Work on a copy. Select **Restore from database** to read the old `playbook.db`. The importer reads known tables and keeps current preferences. Then use **Settings snapshot → Import** with a v1 settings snapshot or the corresponding `shared_preferences.json`. Reattach images that were stored only as paths on the previous device.

**Unlinked records in older data.** Some Flutter libraries retained rows after a chat, character or world book was deleted. For a complete Flutter v2 export or matching database, the confirmation dialog counts messages, notes, entries and links with missing owners. Cancel to leave the current library alone. Choose **Skip and restore** only if the counts make sense. This reads the original file without changing it. Old exports may include previously deleted content, so keep them private.

A missing parent inside a surviving chat, a cycle or duplicate IDs still stops the import. Keep the source and try a complete backup.

| File | When to use it |
| --- | --- |
| Full backup JSON | Move a library with preferences, cast, lore, chats and every branch. Native portable exports omit keys and unsent drafts |
| Settings snapshot JSON | Transfer preferences, personas, model profiles, presets and media while retaining chats and local drafts. A saved key can be reused only if the profile ID, protocol and base URL match |
| `backups\before-restore-*.sqlite3` | Roll back a restore or library reset. Use **Restore from database** with the original Windows account. These checkpoints include drafts and protected credentials |
| `backups\sessions\chat-*.json` | Recover a single chat. When enabled, the rolling copy updates after a completed reply. Import it from the Chats page to create a separate copy |
| Individual exports | Exchange character cards as JSON or PNG, world info as JSON, chats as Playbook JSON, SillyTavern JSONL or group metadata. Use Playbook JSON for the full branch tree |

A local checkpoint is verified before a library replacement or reset. Resetting the library keeps previous backup files. For a write failure, keep the window open and retry. If only the separate JSON backup failed, the database transaction has succeeded. Check permissions and free space.

## Keyboard

| Keys | Action |
| --- | --- |
| F1 | Toggle the guide |
| Ctrl + K or Ctrl + F | Search the library |
| Ctrl + N | New chat |
| Ctrl + B | Toggle sidebar |
| Ctrl + S | Save a form |
| Ctrl + Enter | Send for generation |
| Shift + Enter | Insert a line break. Plain Enter also does so by default |
| Left or Right | Previous or next image in the viewer |
| Esc | Cancel, close or return |

For a local diagnostic, run `Start-Process .\playbook.exe -ArgumentList '--self-test' -Wait -PassThru`. Exit code 0 indicates success. The diagnostic exercises prompt construction, saving, backup and reopening in a temporary folder without using your account or a remote model.
