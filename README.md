# Chinwag

[![CI](https://github.com/barrydeen/chinwag/actions/workflows/ci.yml/badge.svg)](https://github.com/barrydeen/chinwag/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-black.svg)](LICENSE)

A minimal, local-first Flutter Android AI chat client for any OpenAI-compatible API.

Built with 100% permissive open-source dependencies (MIT / BSD / Apache-2.0), zero accounts, zero telemetry, and full support for local LAN inference servers and cloud providers alike.

## Features

- **Multi-endpoint & multi-model switching:** Configure any number of OpenAI-compatible servers (LAN or cloud), auto-import models via `GET /models`, add or remove custom model IDs manually, and switch endpoints or models mid-conversation from the top pill.
- **Reasoning & thinking parser:** Streams both structured reasoning fields (`reasoning_content`, `reasoning`, `thought`) and inline `<think>` / `<thought>` / `<reasoning>` tags into a collapsible reasoning block with live elapsed timing (`Thinking… 2.4s` → `Thought for 2.4s`).
- **Live token speed (`tok/s`):** Real-time throughput measurement excluding time-to-first-token (reconciled against `usage.completion_tokens` when reported, or prefixed with `~` when estimated) and persisted per assistant reply.
- **Built-in web search & client-side tools:** API-key-free `web_search` (DuckDuckGo HTML/Lite with optional custom SearXNG instance), `fetch_webpage`, and `get_current_time` tools with expandable source links and automatic fallback when a model or server does not support tool calling.
- **Multimodal attachments (Images, Video, PDFs):**
  - **Images:** On-device EXIF orientation baking, resizing, and JPEG encoding sent as `image_url` data URIs.
  - **Videos:** On-device thumbnail and evenly-spaced JPEG keyframe extraction for broad vision-model compatibility, plus an optional native raw `video_url` toggle (guarded at 25 MB).
  - **PDFs:** On-device text and page-count extraction via Android PDFBox.
- **Follow-up suggestions:** Generates up to 3 contextual one-tap follow-up prompts beneath the latest assistant message (persisted locally per conversation and toggleable in Settings).
- **Selective local memory (`memory.md`):** Conservatively remembers only durable user facts and preferences in a plain-text on-device `memory.md` file with a configurable character cap, built-in editor/clear UI, and automatic `<user_memory>` context injection across chats.
- **Auxiliary (Aux) model:** Optionally designate a fast endpoint/model in Settings for background tasks (chat titles, follow-up suggestions, and memory updates), seamlessly falling back to the active chat model when unset.
- **Calm monochrome UI:** Minimal Material 3 Light and Dark themes with full-width editorial assistant replies, copyable code blocks, and distraction-free typography.

## Privacy & Local-First Storage

Chinwag has no backend server, no analytics, and no cloud sync:

- Conversations, messages, endpoints, API keys, models, and app settings live strictly inside your device's local SQLite database.
- Local memory is stored as a readable plain-text `memory.md` file in the app's private storage directory and can be inspected, edited, or cleared at any time.
- Media attachments are processed on-device and cleaned up automatically when conversations or pending attachments are deleted.
- Network requests go solely to the inference endpoints you configure and—only when you enable tools—to DuckDuckGo/SearXNG or webpages requested by `fetch_webpage`.

## Project Structure

```text
lib/
├── app/                 # App shell, Riverpod providers, Light/Dark monochrome theme
├── core/
│   ├── interfaces/      # Repository, LLM client, media processor, and tool contracts
│   └── models/          # Immutable domain models (messages, endpoints, settings, events)
├── data/
│   ├── database/        # SQLite schema & migrations
│   └── repositories/    # SQLite repositories and plain-text file memory repository
└── features/
    ├── chat/            # Chat screen, composer, markdown/code view, thinking & tool cards
    ├── llm/             # OpenAI SSE client, payload builder, thinking parser, tok/s tracker, orchestrator, post-gen
    ├── media/           # On-device image, video, and PDF processors + Android MethodChannel bridge
    ├── settings/        # Settings, endpoint editor, and memory.md editor screens
    └── tools/           # Tool registry, DuckDuckGo/SearXNG search, webpage fetcher, clock tool
```

## Compatible Endpoint Examples

Open **Settings → Add endpoint** (or tap **Add an endpoint** on the welcome screen). Plain HTTP LAN endpoints work out of the box.

| Provider / Server | Example Base URL | API Key |
|---|---|---|
| **Ollama (LAN)** | `http://192.168.1.50:11434/v1` | *(optional — leave blank)* |
| **LM Studio (LAN)** | `http://192.168.1.50:1234/v1` | *(optional — leave blank)* |
| **llama.cpp (`llama-server`)** | `http://192.168.1.50:8080/v1` | *(optional — leave blank)* |
| **vLLM** | `http://192.168.1.50:8000/v1` | *(optional)* |
| **OpenRouter** | `https://openrouter.ai/api/v1` | `sk-or-...` |
| **OpenAI** | `https://api.openai.com/v1` | `sk-...` |

Tap **Fetch Models** to populate models from `GET /models`, or add model IDs manually (e.g. `deepseek-r1:14b`, `qwen2.5-vl:7b`).

## Quick Start

### Prerequisites

- Flutter SDK `>=3.44.0` (Dart `^3.12.0`)
- Android SDK & JDK 17+ for Android builds
- `libsqlite3-dev` (or host `libsqlite3`) for running `flutter test` with `sqflite_common_ffi`

### Build & Test

```bash
# Install dependencies
flutter pub get

# Check formatting
dart format --output=none --set-exit-if-changed lib test

# Run static analysis
flutter analyze

# Run unit, widget, and integration tests
flutter test

# Run on a connected Android device or emulator
flutter run

# Build a debug APK
flutter build apk --debug
```

## Contributing & Security

- Contributions are welcome — please read [CONTRIBUTING.md](CONTRIBUTING.md) and our [Code of Conduct](CODE_OF_CONDUCT.md) before opening a pull request.
- To report a security issue, please see [SECURITY.md](SECURITY.md).
- Release history is tracked in [CHANGELOG.md](CHANGELOG.md).

## License

MIT — see [LICENSE](LICENSE).
