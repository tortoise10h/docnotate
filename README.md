# DocNotate

## Contents

- [Introduction](#introduction)
- [Demo](#demo)
- [Features](#features)
- [Usage scenarios](#usage-scenarios)
- [Keybindings](#keybindings)
- [Installation](#installation)
  - [Run locally](#run-locally)
  - [Install as a PWA (Chromium)](#install-as-a-pwa-chromium)
  - [Run with Docker](#run-with-docker)
- [Tech stack](#tech-stack)
- [MCP server](#mcp-server)
- [Credits](#credits)

## Introduction

DocNotate is a web-based Rails application designed to solve a major pain point in the age of AI-driven development.

When you're using AI agents to build features day by day, efficiency is everything. Usually, you plan the workflow with the agent beforehand, and the agent generates a markdown file outlining the full plan. To ensure everything is on track, you have to review and validate that plan. But what happens when you disagree with a specific part?

Normally, you'd have to stop reading, copy the problematic section, paste it into the AI console, and tell the agent to fix it. This constant back-and-forth causes massive context switching. But if you wait until the end, you'll probably forget half of your feedback.

That's where DocNotate comes in. It lets you open local **Markdown** (`.md`, `.markdown`, `.mdx`), **Org-mode** (`.org`), **HTML** (`.html`, `.htm`, rendered as a web page), **PDF** (`.pdf`), and **plain text** (`.txt`) files in a clean reading view (with inline editing for Markdown and Org-mode). As you read, if you spot something you want to change or clarify, just highlight the text, add an inline comment, and keep reading. Once you're done, hit the copy button to grab all your comments and their corresponding snippets at once — or let your agent read them directly over MCP.

It works the other way around, too: AI agents can generate anchored inline comments, highlights, and general feedback directly in DocNotate via the MCP server's `create_comment` tool, turning DocNotate into a shared review surface for both human-to-agent and agent-to-human feedback.

## Quick look
<img width="1792" height="961" alt="file-aae08513cc3a2f4c4619dfc7b96d3841" src="https://github.com/user-attachments/assets/21917910-3adb-4491-b0e3-0ec40bf823b3" />

<img width="1792" height="961" alt="image" src="https://github.com/user-attachments/assets/d6335117-4320-4a4a-9a4f-00bd8d764c65" />

<img width="1777" height="961" alt="image" src="https://github.com/user-attachments/assets/510dbd50-0db2-44a8-98cb-48f21a7948b1" />

<img width="1792" height="961" alt="image" src="https://github.com/user-attachments/assets/8cb1bb60-2ad0-490f-ba50-a6f6f4d423f8" />

<img width="1792" height="961" alt="image" src="https://github.com/user-attachments/assets/6e2de3c5-3edd-44b7-8a9f-8b48c9296232" />


## Features

- Open local documents across multiple formats — Markdown (`.md`, `.markdown`, `.mdx`), Org-mode (`.org`), HTML (`.html`, `.htm`, rendered as a web page), PDF (`.pdf`), and plain text (`.txt`) — in a clean reading view, with inline editing for Markdown and Org-mode
- Offline PDF reader with text selection, multi-color highlights, inline/general comments with automatic re-anchoring across file updates, outline navigation, page jump, zoom/fit controls, password-protected PDF unlocking, and saved version snapshots
- Highlight text and leave inline or general comments that stay anchored to the content
- Generate comments from AI agents via the MCP server's `create_comment` tool (anchored inline comments, highlights, or document-level notes)
- Copy all comments with their surrounding snippets in one click
- Comment inbox to review, edit, and resolve comments as they get fixed
- Table of contents with quick navigation
- Markdown extras: tables and syntax highlighting
- Mermaid diagrams rendered as interactive SVG with zoom and pan, an expand button for a wide modal view, and a graceful fallback to the raw source on errors
- All-files page to browse, rename, delete, and revisit recently opened documents
- Open a document in your preferred editor directly from the app

## Usage scenarios

- **Plan & review with AI agents**: Integrate DocNotate into your planning workflow by simply telling your agent to open the final plan in DocNotate — the agent can use the DocNotate MCP server (`open_in_browser`) or fall back to opening the document URL so you can review it and leave inline feedback before writing code.
- **Write → agent reviews & comments**: Write your own draft (an essay, design doc, study notes, or blog post) and ask an AI agent to review it and post anchored inline comments directly in DocNotate via MCP.
- **Read and highlight**: Open local documents to read cleanly without clutter, highlight key passages, and attach inline notes or general comments for later reference.

## Keybindings

Keyboard shortcuts available across DocNotate:

| Keybinding | Description |
| --- | --- |
| ⌘; | Toggle file sidebar |
| ⌘K | Open quick-open file palette (Ctrl+K on non-Mac), search files by name, Enter opens the highlighted file |
| ⌘/ | With text selected: open comment input |
| ⌘↵ | In comment form: submit new comment |
| ⌘↵ | In comment popover: save edited comment |
| ⌥⌘K | In document view: jump to previous comment |
| ⌘J | In document view: jump to next comment |
| ⇧⌘Y | In document view: copy comments to clipboard |
| ⇧⌘" / ⇧⌘' / ⌘" | In document view: view previous comments |
| ⌥⌘S | In previous comments: toggle resolve all |
| ⇧⌘X | In markdown view: toggle wide view |
| ⌘+ / ⌘- | In PDF view: zoom in / zoom out |
| ⌘0 | In PDF view: fit page to width |
| ⇧⌘L | In document view: copy file path |
| ⌘E | In document view: open in editor |
| ⇧⌘U | Return to Home page |
| ⇧⌘D | In comment popover: delete comment |
| Esc | Close active sidebar, panel, or modal |
| Esc | In comment popover: cancel edit or close |
| Esc | When renaming: cancel document rename |

## Installation

### Run locally

Requires [Ruby](https://www.ruby-lang.org/) 4.0 (any version manager works — `.tool-versions` is included).

```bash
git clone https://github.com/tortoise10h/docnotate.git
cd docnotate
bin/setup
```

That's it — `bin/setup` installs dependencies, prepares the SQLite database, and starts the server. Open http://localhost:3535 and open a file by its path.

To start the server again later, run:

```bash
bin/dev
```

### Install as a PWA (Chromium)

Once it's running locally, DocNotate can be installed as a progressive web app in Chromium browsers (Chrome, Edge) via the install icon in the address bar. Firefox doesn't support PWA installation, so there DocNotate runs in a regular browser tab.

### Run with Docker

*A Docker image isn't finalized yet — we'll finalize the Dockerfile and update this section later.*

## Tech stack

DocNotate is deliberately lightweight:

- **Vanilla Rails 8** with ERB templates — no frontend framework
- **Hotwire** (Turbo + Stimulus) for the interactive bits
- **SQLite** as the only database, and the Solid suite (cache, queue, cable) running on it
- **No Node build step** — JavaScript is served via importmap
- Everything runs on your machine against your local files — no accounts, no external services

## MCP server

DocNotate ships a [Model Context Protocol](https://modelcontextprotocol.io) server at `http://localhost:3535/mcp`. Point your agent (pi, Claude Code, OpenCode, Cursor, etc.) at it and the agent can read your inline comments on any document you're reviewing, fix the plan file directly, mark comments resolved — or open a document, comment on it, and rename or remove it from history. Every conversation reads from the same live app you use.

```json
{
  "mcpServers": {
    "docnotate": {
      "url": "http://localhost:3535/mcp"
    }
  }
}
```

Set this up in the MCP config of your agent harness with the Dev server running (`bin/dev`). All tools operate on your own local files — there is no auth because everything stays on localhost.

| Tool | What it does |
| --- | --- |
| `app_status` | App connectivity check |
| `list_documents` | List documents in the library |
| `read_document` | Read (or re-sync) a file by path and get its metadata + outline |
| `open_in_browser` | Open a document in the desktop browser by path or id |
| `get_document_content` | Read a document's full current text |
| `get_document_comments` | Read inline comments, optionally filtered by status |
| `create_comment` | Add an inline comment, optionally anchored by `selected_text` |
| `update_comment` | Edit a comment's content |
| `delete_comment` | Remove a comment |
| `resolve_comment` | Mark a comment resolved (or reopen it) |
| `rename_document` | Change a document's display name |
| `delete_document` | Remove a document from history, without ever touching the file |

## Credits

DocNotate's product philosophy is inspired by [Basecamp](https://basecamp.com) and [Zed](https://zed.dev): simple and intuitive over complex and fancy — just make it work and be friendly. The UI style borrows a lot from Zed's documentation.

## License

DocNotate is licensed under the MIT License — see the [LICENSE](LICENSE) file for details.
