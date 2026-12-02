# Security Policy

## Reporting a Vulnerability

If you discover a security vulnerability in Chinwag, **please do not open a public GitHub issue**.

Instead, report it privately using GitHub Security Advisories:

- https://github.com/barrydeen/chinwag/security/advisories/new

Please include:
- A clear description of the vulnerability and its potential impact.
- Steps to reproduce or a minimal proof of concept.
- Affected version or commit hash.

We aim to acknowledge reports promptly and coordinate a fix before public disclosure.

## Local-Only Data & Credential Storage Notes

Chinwag is designed as a strictly local-first client with no cloud backend or telemetry:

- **API keys & endpoints:** Endpoint URLs and optional API keys are stored locally in the app's private on-device SQLite database inside the Android application sandbox. They are sent only in `Authorization: Bearer` headers to the specific endpoint you configure.
- **Conversations & memory:** Chat history, attachments, and `memory.md` remain exclusively on-device in private app storage. Deleting a conversation removes its database records and associated local attachment files.
- **Cleartext HTTP (LAN endpoints):** Chinwag permits plain HTTP connections so users can reach local LAN servers (such as Ollama, LM Studio, llama.cpp, or vLLM) without self-signed certificate friction. Always use `https://` for remote or untrusted networks, especially when sending an API key.
- **Web tools:** When tools are enabled, `web_search` and `fetch_webpage` perform direct outbound HTTP(S) requests from your device to DuckDuckGo, your configured SearXNG instance, or target URLs chosen by the model. You can disable tools globally in Settings.
