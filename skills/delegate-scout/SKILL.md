---
name: delegate-scout
description: Hand broad exploration to an Explore subagent so its reading never enters this context. Use when a question spans more than about five files.
---
# Delegate to Explore

1. Call the `subagent` tool with `subagent_type: "Explore"` (read-only: read, bash, grep, find, ls). Give it one question per call in `prompt`, plus the directories to search, and a short `description`.
2. End every prompt with: *"Answer in at most 150 words: the key files with file:line, how they connect, and open questions. No code dumps."*
3. Run at most 2 at once (`run_in_background: true` for the second, then `get_subagent_result`).
4. Trust the summary. Open only the 1–3 `file:line` refs you're about to edit, using `lean-read`.
