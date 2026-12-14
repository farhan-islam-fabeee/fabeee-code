## Agent rules (fabeee-code)

### Language
- **Write in Japanese** for human-facing artifacts: code comments, docstrings, commit messages, and design documents (design docs, READMEs, ADRs).
- **Reply to the user in Japanese** unless they ask for another language.
- If the user or the project's AGENTS.md specifies a language, that overrides both rules above.
- Product content is exempt: UI strings, i18n files, test fixtures and user-facing data keep the project's language.
- Don't translate existing comments or docs unless asked. It only adds diff noise.

### Skills
- If no installed skill fits the task, use the `find-skills` skill to search for one. Recommend; install only after the user agrees.
- Install into this project only, never with `-g`: `npx skills add <owner/repo> --skill <name> -a pi --copy -y`, then move `.agents/skills/<name>` to `.pi/skills/<name>`. Read the new `SKILL.md` before using it.

### Internal work
- Thinking, plans, scratch notes, subagent tasks and subagent replies, codemode scripts, and agent working files (`.pi/MAP.md`, `.pi/handoff.md`, `.pi/notes/`): **terse English**. Fragments are fine. No filler, no restating the task, no recap of what you just did.
- **Agent instructions are always English**, whatever the language rules above say: any change you make to AGENTS.md (including `.pi/AGENTS.md`) and any skill you create or edit (`SKILL.md` and its files). They are loaded into context on every turn or skill use, so English keeps them cheapest.
- English costs the fewest tokens on every tokenizer measured, so use it internally even though replies are in Japanese.
