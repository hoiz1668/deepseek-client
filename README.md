# Ownkey Chat

**Unofficial Android client for the DeepSeek API — bring your own key.**

A Flutter client that talks to `api.deepseek.com` directly. No account with us, no backend, no telemetry: your API key is stored on your device and sent only to DeepSeek, and chat requests go straight from your phone to `api.deepseek.com`.

[![CI](https://github.com/hoiz1668/deepseek-client/actions/workflows/ci.yml/badge.svg)](https://github.com/hoiz1668/deepseek-client/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/hoiz1668/deepseek-client?display_name=tag&sort=semver)](https://github.com/hoiz1668/deepseek-client/releases/latest)
[![License: GPL-3.0](https://img.shields.io/badge/license-GPL--3.0-blue.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-Android%2024%2B-3ddc84.svg)](https://developer.android.com)
[![Flutter](https://img.shields.io/badge/Flutter-3.50-02569B.svg)](https://flutter.dev)

<p align="center">
  <img src="docs/screenshots/01-new-chat.png" width="220" alt="New chat with prompt suggestions">
  <img src="docs/screenshots/02-settings-dark.png" width="220" alt="Settings in the OLED theme">
  <img src="docs/screenshots/03-settings-light.png" width="220" alt="Settings in the light theme">
</p>
<p align="center">
  <img src="docs/screenshots/04-usage.png" width="220" alt="Token usage and cost per chat">
  <img src="docs/screenshots/05-attachments.png" width="340" alt="Files and photos attachment menu">
</p>
<p align="center">
  <img src="docs/screenshots/06-tablet-adaptive.png" width="520" alt="Adaptive two-pane tablet layout">
</p>
<p align="center">
  <img src="docs/screenshots/07-export.png" width="520" alt="Export and import chat history">
</p>

## Features

- **Streaming chat** with the DeepSeek Chat Completions API (`deepseek-flash`, `deepseek-v4-pro`).
- **Large chats**: paginated history, “load earlier” keeps your place, instant jump to the latest message, and unsent drafts survive a restart.
- **Live API health indicator**: green/yellow/red/grey dot driven by real request latency and HTTP status, with a cached `GET /models` probe and network-vs-API distinction.
- **DeepThink** — `reasoning_content` streamed into a collapsible reasoning panel, with `low` / `high` / `max` effort.
- **Tactile and sound feedback** with independent switches, Liquid Glass-style press animations, and animated chat deletion.
- **Adaptive phone and tablet layout**: on tablets the chat list stays visible in a two-pane layout, while the message feed, composer and settings keep a readable width. Phones keep the familiar drawer navigation, and the layout adapts to rotation and large system fonts. In phone landscape the app bar steps aside while the keyboard is open, so the input field, tools and send button stay visible even with SwiftKey.
- **Web search** with citations: server-side `deepseek_web_search` and `deepseek_read_url`, query cards, source list, inline citation links. Search uses `deepseek-flash` and is mutually exclusive with local function tools in the same request, as required by the DeepSeek API.
- **Files and photos**: PDF, Word, PowerPoint via layout recognition; text, spreadsheets and ebooks as plain data; images through vision. Files are checked on the device before upload against the DeepSeek size, type and filename limits.
- **Rich rendering**: markdown, tables, code blocks with a copy button, and native LaTeX formulas.
- **Token usage and cost** for every reply, estimated from the DeepSeek tariff table of 2026-12-05 with peak/off-peak hours, shown in RUB, USD, CNY or EUR. The chat menu also has overall usage across all chats, with a per-model breakdown.
- **Voice input** through the system speech recognition service (depending on the device, audio may be processed in the cloud by that service) and **read aloud** via system TTS.
- **Local history** in SQLCipher-encrypted SQLite: search by text, rename, pin, animated delete, restore after restart; unsent drafts are stored in the same encrypted database and survive force-stop.
- **Message branches**: regenerate keeps previous answers, switch with ‹ 1/2 ›.
- **Export / import**: a chat as Markdown, the whole history as JSON.
- **DeepSeek export import**: `deepseek_data-*.zip` up to 1 GB, streamed to disk,
  with the full message tree, branches and images. Progress shows
  “processed X of Y” and the current chat title.
- **Tools (function calling)**: time, calculator, reading a text file and saving
  a file to `Downloads/Ownkey` on Android 10+, or to the app folder on Android 9
  and below — every call requires explicit confirmation.
- **Over-the-air updates** via GitHub Releases.

## Install

1. Download the latest `ownkey-*.apk` from [Releases](https://github.com/hoiz1668/deepseek-client/releases/latest).
2. Allow installing from unknown sources for your file manager.
3. Open the app, paste your DeepSeek API key and tap **Validate and start**. The UI follows the system language: Russian or English.

> **Upgrading from DeepChat 2.x?** Ownkey Chat 3.x uses a new package id
> (`io.github.hoiz1668.ownkey`) and does not update the old app automatically.
> Export history in DeepChat (**Settings → Export to JSON**), then import it in
> Ownkey Chat (**Settings → Import**). The API key has to be entered again.

The key is validated with `GET /models` before it is stored. It is stored on your device and sent only to `api.deepseek.com` in the `Authorization` header.

Updates are delivered in-app: at most once every 24 hours the client checks the latest GitHub release and offers to install a newer APK.

Ownkey Chat is distributed via GitHub Releases. If you plan to publish it on Google Play, review the self-update and `REQUEST_INSTALL_PACKAGES` policy plus the AI-content requirements; see [docs/STORE_LISTING.md](docs/STORE_LISTING.md).

## Build from source

Requirements: Flutter 3.50+, JDK 17, Android SDK 36.

```bash
git clone https://github.com/hoiz1668/deepseek-client.git
cd deepseek-client
flutter pub get
flutter run
```

Release build:

```bash
flutter build apk --release
```

The output is `build/app/outputs/flutter-apk/app-release.apk`.

Debug builds use the `io.github.hoiz1668.ownkey.debug` application id, so they
can be installed alongside a release build without replacing its data.

### Tests

```bash
flutter analyze --no-fatal-infos
flutter test
```

Device test for large chats (seeds 5 000 messages into the real SQLCipher
database and checks pagination, scroll anchoring and the long jump):

```bash
flutter test integration_test/large_chat_seed_test.dart -d <device-id>
```

### Signing

Release builds are signed with `android/key.properties` + `android/app/release.jks`, both git-ignored. To keep signing material out of the project tree, the build also looks for `key.properties` + `release.jks` in `OWNKEY_SIGNING_DIR` (default: `~/.ownkey-signing`). There is **no fallback to the debug signature**: `flutter build apk --release` fails if the release keystore is not configured. Debug builds (`flutter build apk --debug`) work without it.

The release workflow derives `versionCode` as `1000 + github.run_number`, so every published APK has a monotonically increasing build number and can update the previous one.

The release workflow expects these repository secrets:

| Secret | Purpose |
|---|---|
| `KEYSTORE_BASE64` | Base64 of `release.jks` |
| `KEYSTORE_PASSWORD` | Keystore password |
| `KEY_PASSWORD` | Key password |
| `KEY_ALIAS` | Key alias (`deepchat`; keep it — this is the alias in the already-issued keystore) |

### Verifying a release APK

Every release is built by GitHub Actions and signed with the same release certificate. The certificate SHA-256 fingerprint is `31e73eb58536b1440284e44121116647600812e6260525e916652af9c249042f`. See [docs/SIGNING.md](docs/SIGNING.md) for the full verification steps and safety rules.

```bash
apksigner verify --print-certs ownkey-v3.0.1.apk
sha256sum ownkey-v3.0.1.apk
```

Download APKs only from [GitHub Releases](https://github.com/hoiz1668/deepseek-client/releases/latest). Do not install builds from mirrors or file-sharing sites.

## Project structure

```
lib/
  app/            app shell, theme, dependency wiring
  core/
    api/          SSE client, request/response models, errors
    billing/      tariffs, peak hours, currency formatting
    db/           SQLite schema, migrations, repository
    models/       conversations, messages, attachments, usage
    storage/      Keystore, settings, FX rates
    text/         input normalization helpers
    update/       GitHub Releases update checks and download
  features/
    onboarding/   API key setup
    chats/        history drawer
    chat/         chat screen, streaming controller, widgets
    settings/     preferences, currency, updates
    update/       update dialog
```

Architecture notes: [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) (Russian).
Local environment setup: [`docs/SETUP.md`](docs/SETUP.md) (Russian).

## How requests are built

- Streaming SSE with `stream: true` and `stream_options.include_usage`.
- `thinking: {type: enabled}` + `reasoning_effort` for DeepThink.
- Server-side tools declared only when Search is on; the raw `server_tool_calls` blocks are stored and replayed verbatim on the next turn, as the API requires.
- Files are uploaded with `POST /files` and referenced by `file_id`; images are auto-switched to `deepseek-flash`, the only vision model.
- Cost is estimated from `usage` with the published per-million prices, halved outside peak hours (01:00–04:00 and 06:00–10:00 UTC, Mon–Fri).

## Privacy

- The API key is stored on your device in encrypted storage backed by the Android Keystore through `flutter_secure_storage`. It is sent only to `api.deepseek.com` in the `Authorization` header.
- Conversations and attachments metadata live in a local SQLCipher-encrypted SQLite database; the database key is stored separately in the Android Keystore.
- Network calls are made to `api.deepseek.com` (your requests), `open.er-api.com` and currency-rate mirrors (`latest.currency-api.pages.dev`, jsDelivr, the Bank of Russia daily feed) for daily FX rates, and `api.github.com` plus GitHub download hosts such as `objects.githubusercontent.com` (update checks and APK download). Voice input uses the system speech recognition service, which may process audio in the cloud depending on the device. External links open in your browser, and sharing opens the app you choose.
- No analytics, no crash reporting, no advertising SDKs. The app uses open-source Flutter libraries only.
- Full policy: [PRIVACY.md](PRIVACY.md) / [PRIVACY.en.md](PRIVACY.en.md). It describes local storage, data sent to DeepSeek, retention, deletion and contacts.

## Disclaimer

This is an independent, community-built client. It is **not affiliated with, endorsed by, or supported by DeepSeek**. DeepSeek and the DeepSeek logo are trademarks of their respective owners. You are responsible for your own API usage and for complying with the DeepSeek Open Platform Terms of Service. See [PRIVACY.md](PRIVACY.md) / [PRIVACY.en.md](PRIVACY.en.md) for how data is handled and [TERMS.md](TERMS.md) / [TERMS.en.md](TERMS.en.md) for the terms of use.

## License

[GNU General Public License v3.0](LICENSE).

---

### Кратко по-русски

Неофициальный Android-клиент DeepSeek, работающий напрямую с API на вашем ключе: стриминг, DeepThink, веб-поиск с цитатами, файлы и фото, формулы, стоимость запросов и обновления через GitHub Releases. Ключ хранится на устройстве и передаётся только в DeepSeek, своего сервера нет. Лицензия GPL-3.0. Политика конфиденциальности: [PRIVACY.md](PRIVACY.md). Условия использования: [TERMS.md](TERMS.md).
