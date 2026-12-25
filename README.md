# Orbit

Minimal OLED-dark SwiftUI chat client for OpenAI-compatible servers (like Strata / PolyStrata) with remote **MCP (Streamable HTTP + SSE)** tool support.

## Features (v0.1.0)
- **Clean OLED-dark & Light UI** with frosted glass navigation and composer bars
- **OpenAI-compatible SSE streaming** (`/models`, `/chat/completions`), live `tok/s · TTFT · tokens` stats, stop/regenerate, and image attachments
- **Thinking disclosure** (`reasoning_content` and `<think>...</think>`) with per-chat `reasoning_effort` (`Off`, `Low`, `Medium`, `High`)
- **Remote MCP support** (Streamable HTTP & SSE): tool discovery, per-server and per-tool toggles, Keychain-stored auth headers, automatic tool-call loop, and collapsible inline `tool · server` cards
- **Rich Markdown**: H1–H3, bold/italic/strikethrough, inline code pills, links, blockquotes, nested bullet/numbered lists, interactive checklists, syntax-highlighted code blocks with Copy, aligned tables, and inline/block math
- **No agent/assistant bloat** — just direct system prompt, thinking level, MCP toggle, and inference defaults
- **iOS Keychain storage** for API keys & MCP auth headers (zero hardcoded secrets)
- **iOS 18+ App Icons**: Light, Dark, and transparent-background white-foreground Tinted variant

## Build & Sideload
Unsigned generic iOS builds (`Orbit-unsigned.ipa`) are produced automatically via GitHub Actions on `macos-15` and published to **Releases**.

### AltStore / SideStore Source
Add this source URL in AltStore or SideStore (updated automatically on every release):
```text
https://raw.githubusercontent.com/ItsA13c/orbit-ios/main/source.json
```
Or download `Orbit-unsigned.ipa` directly from Releases and sideload with TrollStore / Sideloadly.
