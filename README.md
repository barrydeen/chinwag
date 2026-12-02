# Chinwag

A calm, minimal, local-first Flutter Android AI chat client for custom OpenAI-compatible endpoints.

Built with 100% open-source, MIT-compatible dependencies and zero cloud accounts or telemetry.

## Features

- **Calm monochrome UI:** Minimal Material 3 Light and Dark themes with full-width editorial assistant messages, collapsible reasoning blocks, copyable code blocks, and generous breathing room.
- **Local-first persistence:** Conversations, messages, endpoints, models, settings, and media attachments are stored locally on-device in SQLite (with automatic local file cleanup when conversations or pending attachments are deleted).
- **Multiple OpenAI-compatible endpoints & models:** Configure any number of local LAN or cloud servers, auto-fetch models via `GET /models`, add/remove manual model IDs, and switch endpoints or models mid-chat from the top pill.
- **Thinking / reasoning tokens:** Streams both structured reasoning fields (`reasoning_content`, `reasoning`, `thought`) and inline `<think>` / `<thought>` / `<reasoning>` tags into a collapsible block with elapsed timing (`Thinking… 2.4s` → `Thought for 2.4s`).
- **Live token speed telemetry (`tok/s`):** Real-time tokens-per-second calculation excluding TTFT (reconciled with `usage.completion_tokens` when supported, or prefixed with `~` when estimated) and persisted per assistant message.
- **Client-side tool calling:** Built-in, API-key-free `web_search` (DuckDuckGo HTML/Lite with optional custom SearXNG instance), `fetch_webpage`, and `get_current_time` tools with expandable source links and automatic fallback when a model or server does not support `tools`.
- **Multimodal attachments:**
  - **Images:** On-device EXIF orientation baking, resizing, and JPEG encoding (sent as `image_url` data URIs).
  - **PDFs:** On-device text and page-count extraction via Android PDFBox.
  - **Videos:** On-device thumbnail and evenly-spaced JPEG keyframe extraction (universal across vision models) plus an optional native raw `video_url` toggle (guarded at 25 MB).
- **Follow-up suggestions:** Generates up to 3 contextual follow-up questions beneath the latest assistant reply (persisted locally per conversation and one-tap to send, toggleable in Settings).
- **Selective local memory (`memory.md`):** Conservatively remembers only durable user facts and preferences in an on-device plain-text `memory.md` file with a configurable character cap, built-in editor and clear controls, and automatic `<user_memory>` context injection across chats.
- **Auxiliary (Aux) model:** Optionally configure a dedicated fast endpoint/model in Settings for background tasks (smart chat titles, follow-up suggestions, and memory updates), seamlessly falling back to the active chat model when unset.

## Endpoint Setup Examples

Open **Settings → Add endpoint** (or tap **Add an endpoint** on the home screen). Local HTTP endpoints on your LAN are supported out of the box.

| Provider / Server | Example Base URL | API Key |
|---|---|---|
| **Ollama (LAN)** | `http://192.168.1.50:11434/v1` | *(optional — leave blank)* |
| **LM Studio (LAN)** | `http://192.168.1.50:1234/v1` | *(optional — leave blank)* |
| **llama.cpp (`llama-server`)** | `http://192.168.1.50:8080/v1` | *(optional — leave blank)* |
| **vLLM** | `http://192.168.1.50:8000/v1` | *(optional)* |
| **OpenAI** | `https://api.openai.com/v1` | `sk-...` |
| **OpenRouter** | `https://openrouter.ai/api/v1` | `sk-or-...` |

Tap **Fetch Models** to import available models from `GET /models`, or add model IDs manually (e.g. `deepseek-r1:14b`, `qwen2.5-vl:7b`).

## Development

### Prerequisites

- Flutter SDK `>=3.44.0` (Dart `^3.12.0`)
- Android SDK & JDK 17+ for Android builds
- `libsqlite3` available on the host for `flutter test` (`sqflite_common_ffi`)

### Commands

```bash
# Install dependencies
flutter pub get

# Static analysis
flutter analyze

# Run all unit, widget, and end-to-end integration tests
flutter test

# Run on a connected Android device or emulator
flutter run

# Build an Android debug APK
flutter build apk --debug
```

## License

MIT — see [LICENSE](LICENSE).
