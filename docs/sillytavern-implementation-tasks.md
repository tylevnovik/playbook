# SillyTavern Compatibility Implementation Tasks

Date: 2026-06-02

Scope: track incremental implementation batches from `docs/sillytavern-gap-analysis.md`.

## Batch 1: Compat Import + Prompt Preset

- [x] Read the gap analysis, current repo state, and prior Playbook context.
- [x] Inspect the current character/world-book/import/settings/prompt/chat seams.
- [x] Add SillyTavern-compatible character card JSON/PNG metadata import and Character Card V2 JSON export.
- [x] Add SillyTavern World Info JSON import/export and preserve advanced entry fields.
- [x] Add Prompt Preset model, persistence, import/export, built-in defaults, and settings state.
- [x] Wire Prompt Preset into prompt assembly, stop strings, macros, and preview metadata.
- [x] Add usable settings/chat UI for preset management and prompt preview source/token details.
- [x] Add focused tests and run build_runner, analyze, test, web debug build, and Windows debug build.

## Batch 2: Persona / User Identity Library

- [x] Add Persona entity, settings persistence, backup keys, and default persona selection.
- [x] Wire default Persona into chat prompt assembly, prompt preview, and streaming/non-streaming send paths.
- [x] Add Persona sender identities to the chat input identity picker.
- [x] Add settings UI for Persona creation, editing, deletion, and default selection.
- [x] Add focused Persona tests and run analyze/test/build verification for this batch.
- [x] Commit the Persona batch as a small checkpoint before continuing the roadmap.

## Batch 3: World Book Advanced Trigger Engine

- [x] Add advanced World Info trigger matching for secondary keywords and any/all logic.
- [x] Add case-sensitive, whole-word, constant/selective, and probability-aware entry matching.
- [x] Preserve and export SillyTavern trigger controls in world-book metadata.
- [x] Add focused DAO/repository tests for advanced world-book triggers.
- [x] Run focused verification and commit this engine batch before exposing UI controls.

## Batch 4: World Book Advanced Trigger UI

- [x] Add world-book entry form controls for primary/secondary keywords and trigger logic.
- [x] Add controls for constant/selective, case-sensitive, whole-word, probability, depth, delay, cooldown, and sticky metadata.
- [x] Preserve imported raw SillyTavern metadata while saving user-edited trigger fields.
- [x] Add localized labels and a compact advanced trigger summary on entry cards.
- [x] Run UI/data verification and commit this UI batch before continuing the roadmap.

## Batch 5: Provider Sampler Controls

- [x] Add sampler fields to LLM config and provider profiles with JSON persistence.
- [x] Include top_p/top_k, frequency/presence penalty, and seed in provider payloads where supported.
- [x] Expose sampler controls in provider settings with localized labels.
- [x] Add payload tests for sampler parameter emission.
- [x] Run verification and commit this provider batch before continuing the roadmap.

## Batch 6: Chat Branch Candidate UX

- [x] Make branch counters open the candidate picker/compare dialog directly.
- [x] Add a direct generate-alternate control on assistant and DM messages.
- [x] Add localized labels/tooltips for candidate picker and alternate generation.
- [x] Run analyze and UI build verification for this chat UX batch.
- [x] Commit this branch UX batch before continuing the roadmap.

## Batch 7: Lightweight Slash Commands

- [x] Add a slash command parser for `/dm`, `/user`, and `/as`.
- [x] Resolve `/as` targets against character names and user personas.
- [x] Wire slash commands into ChatInput send behavior without changing normal sends.
- [x] Add parser tests and run UI verification.
- [x] Commit this Slash Command batch before continuing the roadmap.

## Batch 8: Chat Session Import / Export

- [x] Add a Playbook chat-session JSON export format with chat metadata, linked ids, and full message tree.
- [x] Add chat-session import that creates a new chat and remaps message parent ids.
- [x] Add export action on chat pages and import action on the chat home.
- [x] Add focused import/export tests and run verification.
- [x] Commit this chat-session data batch before continuing the roadmap.

## Batch 9: SillyTavern Chat JSONL Compatibility

- [x] Add SillyTavern-compatible chat JSONL export with metadata header, speaker names, timestamps, and swipe data.
- [x] Add SillyTavern-compatible chat JSONL import that creates a readable Playbook chat and preserves speaker names.
- [x] Add UI affordances for JSONL export and JSON/JSONL import detection.
- [x] Add focused JSONL import/export tests and run verification.
- [x] Commit this SillyTavern chat compatibility batch before continuing the roadmap.

## Batch 10: Group Chat Scheduling Controls

- [x] Add a lightweight group chat control model for natural/list/order activation and disabled speakers.
- [x] Thread group chat controls through prompt building, preview, send, regenerate, and director actions.
- [x] Add session drawer controls for activation mode and disabled group members.
- [x] Add focused prompt tests and run verification.
- [x] Commit this group chat scheduling batch before continuing the roadmap.

## Batch 11: Quick Replies and Variables

- [x] Add Quick Reply entities, settings persistence, and built-in examples.
- [x] Add settings UI for creating, editing, duplicating, and deleting quick replies.
- [x] Add a chat input quick-reply picker with variable expansion.
- [x] Add focused quick-reply tests and run verification.
- [x] Commit this quick reply batch before continuing the roadmap.

## Batch 12: Message Token Usage Estimates

- [x] Store estimated token usage on user and assistant messages created by generation flows.
- [x] Show compact token usage metadata on chat bubbles.
- [x] Add focused token usage tests and run verification.
- [x] Commit this token usage batch before continuing the roadmap.

## Batch 13: Media Asset Library

- [x] Add media asset entities and settings persistence for backgrounds, sprites, and gallery images.
- [x] Add settings UI for importing, previewing, categorizing, and deleting media assets.
- [x] Add focused media asset persistence tests and run verification.
- [x] Commit this media asset batch before continuing the roadmap.

## Batch 14: Settings Snapshots and Backup Coverage

- [x] Include prompt presets, quick replies, media assets, personas, and provider profiles in backup preference coverage.
- [x] Add settings snapshot export/import that only touches local preferences.
- [x] Add settings page actions for exporting and importing settings snapshots.
- [x] Add focused snapshot tests and run verification.
- [x] Commit this settings snapshot batch before continuing the roadmap.

## Batch 15: Provider Model Catalog Cache

- [x] Add model catalog entities and settings persistence keyed by provider profile.
- [x] Parse discovered model metadata such as display name, context length, and pricing when providers return it.
- [x] Cache successful model discovery results and include them in settings snapshots/backups.
- [x] Show cached model metadata in the provider settings UI with apply-model actions.
- [x] Add focused model catalog tests and run verification.
- [x] Commit this provider model catalog batch before continuing the roadmap.

## Batch 16: SillyTavern Group File Compatibility

- [x] Export multi-character chats as SillyTavern group JSON metadata with Playbook ids preserved.
- [x] Import SillyTavern group JSON into a Playbook chat with member and world-book metadata restored when available.
- [x] Add a chat export menu action for SillyTavern group JSON.
- [x] Add focused group file tests and run verification.
- [x] Commit this group compatibility batch before continuing the roadmap.

## Batch 17: Provider Advanced Sampler Controls

- [x] Add min_p and repetition_penalty to LLM config/provider profiles with JSON persistence.
- [x] Emit min_p and repetition_penalty for OpenAI-compatible provider payloads when configured.
- [x] Expose min_p and repetition_penalty controls in provider settings.
- [x] Add focused sampler persistence/payload tests and run verification.
- [x] Commit this provider advanced sampler batch before continuing the roadmap.

## Batch 18: World Book Entry Insertion Position

- [x] Split matched world-book entries by SillyTavern insertion position metadata.
- [x] Insert before-position entries before recent chat history and after-position entries after recent history.
- [x] Add focused prompt ordering tests and run verification.
- [x] Commit this world-book position batch before continuing the roadmap.

## Batch 19: Provider Logit Bias Controls

- [x] Add logit_bias map support to LLM config/provider profiles with JSON persistence.
- [x] Emit logit_bias for OpenAI-compatible provider payloads when configured.
- [x] Expose logit_bias editing in provider settings as token=bias lines.
- [x] Add focused logit bias persistence/payload tests and run verification.
- [x] Commit this provider logit bias batch before continuing the roadmap.

## Batch 20: Chat Background Asset Application

- [x] Add per-chat visual settings persistence and settings snapshot coverage.
- [x] Load media assets and selected background into chat session state.
- [x] Add a session drawer background selector and render selected backgrounds in chat.
- [x] Add focused persistence and snapshot tests for background settings.
- [x] Run focused tests, analyze, full tests, and debug builds for this batch.
- [x] Commit this chat background batch before continuing the roadmap.

## Batch 21: Gallery Asset Chat Attachments

- [x] Add a reusable gallery asset to message attachment conversion helper.
- [x] Add a chat input gallery picker for saved gallery assets.
- [x] Thread media assets from chat session state into chat input.
- [x] Add focused attachment conversion tests.
- [x] Run focused tests, analyze, full tests, and debug builds for this batch.
- [x] Commit this gallery attachment batch before continuing the roadmap.

## Batch 22: World Book Scan Depth Matching

- [x] Thread recent message chunks from prompt assembly into world-book matching.
- [x] Respect per-entry scan_depth/depth metadata during keyword matching.
- [x] Preserve legacy full-text matching when no scan chunks are provided.
- [x] Add focused usecase and DAO tests for scan depth behavior.
- [x] Run focused tests, analyze, full tests, and debug builds for this batch.
- [x] Commit this world-book scan depth batch before continuing the roadmap.

## Batch 23: World Book Sticky Retention

- [x] Respect per-entry sticky metadata when retaining matched world-book entries.
- [x] Preserve the existing four-turn retention default for entries without sticky metadata.
- [x] Add focused prompt tests for sticky=0 expiration behavior.
- [x] Run focused tests, analyze, full tests, and debug builds for this batch.
- [x] Commit this world-book sticky batch before continuing the roadmap.

## Batch 24: World Book Delay and Cooldown

- [x] Add delayed activation support for matched world-book entries.
- [x] Add cooldown suppression after retained entries expire.
- [x] Preserve immediate activation and no-cooldown defaults for existing entries.
- [x] Add focused prompt tests for delay and cooldown behavior.
- [x] Run focused tests, analyze, full tests, and debug builds for this batch.
- [x] Commit this world-book delay/cooldown batch before continuing the roadmap.

## Batch 25: Persona Avatar Management

- [x] Add persona avatar selection and removal in the settings persona editor.
- [x] Store persona avatars as portable data URI payloads.
- [x] Show persona avatars in the persona list and existing chat identity picker.
- [x] Add focused persona entity tests for clearing avatar paths.
- [x] Run focused tests, analyze, full tests, and debug builds for this batch.
- [x] Commit this persona avatar batch before continuing the roadmap.

## Batch 26: Provider Reasoning and Logprobs Controls

- [x] Add provider profile persistence for logprobs, top_logprobs, and reasoning_effort.
- [x] Emit logprobs, top_logprobs, and reasoning_effort in OpenAI-compatible payloads.
- [x] Expose reasoning/logprobs controls in provider settings.
- [x] Add focused persistence and payload tests for the new provider controls.
- [x] Run focused tests, analyze, full tests, and debug builds for this batch.
- [x] Commit this provider reasoning/logprobs batch before continuing the roadmap.

## Batch 27: OpenAI-Compatible Top K

- [x] Emit top_k for OpenAI-compatible provider payloads when configured.
- [x] Expose Top K for OpenAI-compatible provider profiles.
- [x] Update focused provider payload tests for OpenAI-compatible top_k emission.
- [x] Run focused tests, analyze, full tests, and debug builds for this batch.
- [x] Commit this OpenAI-compatible top_k batch before continuing the roadmap.

## Batch 28: Chat Stats and Auto Backups

- [x] Add chat-session statistics with per-role and per-turn token usage summaries.
- [x] Add a Playbook auto-backup chat JSON payload that includes stats and remains importable.
- [x] Write native automatic chat backups after completed send/regenerate flows, with web no-op behavior.
- [x] Expose chat stats and auto-backup export actions in the chat UI.
- [x] Add focused stats/backup tests and run verification.
- [x] Commit this chat stats/auto-backup batch before continuing the roadmap.

## Batch 29: Character Sprite Application

- [x] Persist per-chat character sprite selections in visual settings.
- [x] Load valid sprite selections into chat session state.
- [x] Add a session drawer sprite selector for active chat characters.
- [x] Render selected character sprites on assistant chat messages.
- [x] Add focused persistence tests and run verification.
- [x] Commit this character sprite batch before continuing the roadmap.

## Batch 30: Provider Sampler Presets

- [x] Add reusable sampler preset entities with built-in defaults.
- [x] Persist sampler presets in settings and include them in snapshots/backups.
- [x] Add temperature to provider profiles so presets can control default generation temperature.
- [x] Add provider settings UI to apply, save, and delete sampler presets.
- [x] Add focused persistence tests and run verification.
- [x] Commit this provider sampler preset batch before continuing the roadmap.

## Batch 31: Regex Text Replacement Rules

- [x] Add text replacement rule entities and settings persistence.
- [x] Apply enabled replacement rules to outgoing prompt history without mutating saved chat messages.
- [x] Add settings UI for creating, editing, duplicating, and deleting replacement rules.
- [x] Include replacement rules in settings snapshots/backups.
- [x] Add focused replacement and prompt tests, then run verification.
- [x] Commit this regex replacement batch before continuing the roadmap.

## Batch 32: Group Chat Advanced Scheduling Metadata

- [x] Add group generation mode, auto delay, queue, and depth prompt controls to the group chat control model.
- [x] Thread advanced group controls through chat page, drawer, prompt preview, send, regenerate, and export paths.
- [x] Import/export SillyTavern group scheduling metadata without losing existing group compatibility.
- [x] Add drawer UI for generation mode, auto delay, queue order, and depth prompt text.
- [x] Add focused group prompt and group file compatibility tests, then run verification.
- [x] Commit this advanced group scheduling batch before continuing the roadmap.

## Batch 33: Tokenizer Profile Estimates

- [x] Add provider/model-aware tokenizer profiles to the token estimator.
- [x] Return active and comparison token estimates from Prompt Preview.
- [x] Show multi-profile token counts in the Prompt Preview dialog.
- [x] Add focused tokenizer estimate tests and run verification.
- [x] Commit this tokenizer profile batch before continuing the roadmap.

## Batch 34: OpenAI-Compatible Tool Calling Controls

- [x] Add tool choice, parallel tool calls, and raw tools JSON controls to provider profiles.
- [x] Persist tool-calling controls and thread them into active LLM config.
- [x] Emit valid OpenAI-compatible tools/tool_choice/parallel_tool_calls payload fields.
- [x] Add settings UI for editing tool-calling controls.
- [x] Add focused persistence and payload tests, then run verification.
- [x] Commit this tool-calling batch before continuing the roadmap.
