# Changelog

All notable changes to this project are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and the project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.5.0] — 2026-12-05

### Added

- Copy button in the corner of every code block.
- Import progress dialog with a progress bar, percentage and the name of the
  chat being imported.

### Fixed

- Long code lines wrap inside the block instead of being clipped on the right.

## [1.4.1] — 2026-12-05

### Fixed

- Branch switcher is shown on user messages too, so branches created by
  editing a prompt can be flipped.

## [1.4.0] — 2026-12-05

### Added

- Import of the official DeepSeek export (`deepseek_data-*.zip`,
  `export_format_version: 3`): full message tree with branches, images from
  the archive, thinking, search steps and pinned chats.
- Messages are now stored as a tree (`parent_id` + `current_message_id`);
  existing chats are migrated automatically.
- Branch switcher works for any message with siblings.
- Non-image attachments are kept as labels when the export has no file bytes.
- Imported images are uploaded to the Files API lazily on first use.

### Notes

- The archive is parsed on the UI isolate; very large exports may block the
  interface while importing.

## [1.3.1] — 2026-12-05

### Changed

- The model selector in the composer is labelled **Flash** / **Pro** and the
  whole pill row fits without horizontal scrolling, even with the microphone
  button.
- Removed the temporary model caption below the composer; full model names
  remain in Settings.

## [1.3.0] — 2026-12-05

### Added

- Files saved by the model go to the public `Downloads/DeepChat` folder through
  MediaStore and are visible in any file manager.
- **Share** button in the tool card for a saved file.
- Fixed model caption at the bottom of the chat that does not scroll.
- Animated update check: rotating spinner and a live status line.

## [1.2.1] — 2026-12-05

### Fixed

- Sending a new message while a tool call is still waiting for confirmation
  is blocked with a hint instead of producing an API error.
- Missing tool results in imported or interrupted history no longer break
  the next request.

## [1.2.0] — 2026-12-05

### Added

- Client-side tools (function calling): current date and time, arithmetic
  calculator, reading a local text file, saving a file.
- Every tool call asks for confirmation in a card with **Allow** / **Deny**;
  the result is shown in the same card and sent back to the model.
- Tools toggle in settings.

### Notes

- The DeepSeek API does not allow web-search tools and function tools in the
  same request, so Search mode takes precedence when both are enabled.

## [1.1.1] — 2026-12-05

### Fixed

- The chat cost in the header and the usage sheet now include regenerated
  branches, not only the visible answer.

## [1.1.0] — 2026-12-05

### Added

- Voice input: on-device speech recognition with a microphone button in the composer.
- Read aloud: any answer can be spoken with the system TTS engine.
- Chat history search by title, preview and full message text.
- Message branching: regenerating keeps earlier answers and the ‹ 1/2 › switcher flips between them.
- Export a single chat as Markdown, export and import the whole history as JSON.

### Fixed

- The history filter no longer stays applied after the drawer is closed.

## [1.0.3] — 2026-12-05

### Added

- OLED theme with a true black interface.

### Fixed

- The keyboard no longer flashes when opening the chat drawer.
- All web-search results are visible: the source list expands to show every hit.

## [1.0.2] — 2026-12-05

### Changed

- Release notes in the update dialog are rendered as markdown.

## [1.0.1] — 2026-12-05

### Added

- Branded adaptive launcher icon (gradient sparkle) instead of the Flutter default.
- Unit tests for update version comparison.

### Changed

- Settings footer now shows the project and license instead of a phase marker.

## [1.0.0] — 2026-12-05

First public release.

### Added

- Streaming chat against the DeepSeek Chat Completions API with `deepseek-flash` and `deepseek-v4-pro`.
- DeepThink mode: `reasoning_content` panel, `low` / `high` / `max` effort, collapsible reasoning.
- Web search and URL reading through the server-side `deepseek_web_search` / `deepseek_read_url` tools:
  query cards, source list, inline citation links.
- Attachments: images (vision), PDF / Word / PowerPoint (layout recognition), plain text, spreadsheets and ebooks.
- Markdown with tables, code blocks and native LaTeX rendering.
- Token usage and cost per reply, peak/off-peak pricing, RUB / USD / CNY / EUR with daily FX refresh.
- Local SQLite history with rename, pin and delete.
- API key onboarding with validation, stored in the Android Keystore.
- Over-the-air updates through GitHub Releases with in-app download and install.
- Automatic retry on transient transport failures before the first token.

### Security

- No backend and no telemetry; requests go directly to `api.deepseek.com`.
- Release builds signed with a dedicated keystore; the key is never committed.
