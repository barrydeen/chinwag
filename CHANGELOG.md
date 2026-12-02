# Changelog

All notable changes to Chinwag will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.1.0] - 2026-12-02

### Added

- Initial open-source MIT release of Chinwag (`dev.chinwag.app`).
- Minimal Material 3 Light and Dark monochrome chat UI with copyable code blocks, full-width editorial assistant replies, and conversation drawer.
- Local-first SQLite persistence for conversations, messages, endpoints, models, settings, and managed local media attachment storage.
- Multi-endpoint and multi-model OpenAI-compatible client with `GET /models` discovery, manual model entry, and mid-chat model switching.
- Real-time SSE streaming with structured and inline `<think>` / `<thought>` / `<reasoning>` parser, collapsible reasoning blocks, and live `tok/s` speed telemetry.
- Built-in client-side tools: API-key-free `web_search` (DuckDuckGo HTML/Lite + optional custom SearXNG instance), `fetch_webpage`, and `get_current_time`, with automatic fallback when endpoints do not support tool calling.
- On-device multimodal attachment pipeline for images (EXIF baking, resize, JPEG encoding), videos (thumbnail + keyframe extraction and optional raw `video_url`), and PDFs (Android PDFBox text extraction).
- Contextual follow-up suggestions (up to 3 per assistant turn), selective capped local `memory.md` with editor/clear controls, and optional dedicated Auxiliary (Aux) model configuration for background tasks.
