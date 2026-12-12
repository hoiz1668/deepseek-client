# Ownkey Chat Privacy Policy

_Effective December 12, 2026._

Ownkey Chat is an unofficial Android client for the DeepSeek API. It is not affiliated with or supported by DeepSeek. This policy describes what data the app stores on your device, what it sends and to whom, and how to delete it.

## Summary

- The app has no server, analytics, ads or crash reporting.
- Your API key and chat history are stored on your device. The key is encrypted with Android Keystore; history is encrypted with SQLCipher.
- Request text, attachments and images are sent to DeepSeek because DeepSeek generates the answers.
- Exchange rates are loaded from `open.er-api.com` and `currency-api` / Bank of Russia mirrors; updates come from GitHub.
- Voice input uses the system speech recognition service. On some devices it may process audio in the cloud.
- You can delete chats, the key or all app data at any time.

## 1. Who is responsible for the data

The app is distributed as an open-source project. The developer does not receive your chats, files or API key and has no remote access to them. You can contact the developer via GitHub Issues:

https://github.com/hoiz1668/deepseek-client/issues

If you write in GitHub Issues, you voluntarily publish the text of your request, your GitHub username and any attachments there. This data is visible to all visitors of the repository.

## 2. What is stored on the device

- **DeepSeek API key.** Stored in Android secure storage (`flutter_secure_storage`). The value is encrypted with a key stored in Android Keystore. The key is not written to regular settings, logs or app backups.
- **Chat history.** Messages, branches, titles, citations, tool results and attachment metadata are stored in a local SQLCipher database. The database key is stored separately in Android secure storage.
- **Settings.** The selected model, theme, currency, reasoning effort and switches are stored in local app settings. They are not secret.
- **Files.** Images selected for a message may be stored locally until sent. Imported images are saved in the app folder. Files created by the `save_file` tool are saved to `Downloads/Ownkey` on Android 10+; on Android 9 and below they go to the app folder.
- **Workspace.** Workspace files are stored in the app's private folder. They are not sent to DeepSeek until the agent reads them with your approval. JavaScript and Lua run in isolated engines without network or file access. Python is full CPython inside the app process: it can use the network and files within the app's permissions, so each run requires confirmation and shows the source.

The local database and settings are not synchronized with a server. Android backup for the app is disabled.

## 3. What is sent to DeepSeek

When you send a message, the app calls `https://api.deepseek.com`. The request includes:

- the text of your messages and the current chat history;
- attachments, images and files you attached;
- the selected model, DeepThink mode, reasoning effort, web search and tool parameters;
- the API key in the `Authorization` header — DeepSeek needs it to authorize the request and charge your balance.

DeepSeek processes this data under its own terms and privacy policy. DeepSeek is a separate data controller; the Ownkey Chat developer does not control storage and processing on DeepSeek's side. Do not send information you are not prepared to share with DeepSeek.

Request costs are charged to your DeepSeek account balance at DeepSeek's rates. The cost estimate in the app is not an official DeepSeek invoice.

## 4. Other network requests

- `open.er-api.com` and `currency-api` / Bank of Russia mirrors — daily exchange-rate refresh for displaying costs. A regular HTTP request is sent; the API key and conversations are not sent.
- `api.github.com`, `github.com` and GitHub download hosts (`objects.githubusercontent.com`) — update checks and APK downloads. Standard HTTP request data, including your IP address and User-Agent, is sent.
- **System speech recognition.** The microphone button uses Android or the device manufacturer's speech recognition service. Depending on the device and settings, this service may process audio in the cloud. The app does not send audio to its own server.
- **System TTS.** Read-aloud uses the system TTS engine. If cloud voices are installed on the device, the engine may download data to run them.
- **External links.** Links from answers and the source list open in your browser or the app you choose.
- **Export and Share.** The export file is created locally and passed only to the app you choose in the system menu.

The app has no analytics, advertising SDKs or crash reporting. It uses only open-source Flutter and Android libraries.

## 5. Import, export and updates

- **Export.** The JSON file contains all chat history and attachment metadata. The Markdown file contains a single chat. These files are not encrypted by the app — store them safely and do not publish them.
- **Encrypted export.** A `.ownkey` file is encrypted on the device with PBKDF2-HMAC-SHA256 and AES-256-GCM. The password is never stored or transmitted.
- **Wi-Fi sync.** History is transferred directly to another device on the local network; no internet server is involved. The channel uses X25519 and AES-256-GCM, and both devices compare a six-digit code.
- **Import.** When importing JSON, ZIP or `.ownkey`, the app reads and decrypts the file locally. Imported chats are added to the current ones; existing chats with matching IDs are not overwritten.
- **Updates.** The app checks the latest GitHub release and, after your confirmation, downloads an APK. Before opening the system installer, it verifies the package name, signature and versionCode. Installation requires Android permission.

## 6. Retention and deletion

Data stays on the device until you delete it.

- **Delete a single chat:** chat menu → Delete.
- **Delete all chats:** Settings → Data → Delete all chats.
- **Delete the API key:** Settings → API key → Delete.
- **Delete all app data:** clear Ownkey Chat data in Android settings or uninstall the app.

Files saved to `Downloads/Ownkey` are not deleted with chats. Delete them separately with a file manager. Files you shared through the system menu are controlled by the app you sent them to.

## 7. Children

The app is not intended for children. Use of DeepSeek is governed by its own rules and age restrictions. Do not send children's data to the chat without a legal basis.

## 8. Policy changes

This policy may be updated with the app. The current version is always in this file; the date at the top shows the last change. Material changes will be noted in the CHANGELOG or release notes.

## 9. Contact

Questions about privacy and data deletion:

https://github.com/hoiz1668/deepseek-client/issues
