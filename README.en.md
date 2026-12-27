**English** | [日本語](README.md)

# fabeee-code

A setup kit for running the [pi](https://pi.dev) coding agent on a **local model** (oMLX on Apple Silicon), with an optional **cloud** route (OpenRouter or any OpenAI-compatible API). It's tuned for **code quality at minimal token cost**. Locally that cost is time; in the cloud it's money.

It is tested with pi 1.12.0 and was tuned for an M5 Pro with 24 GB, and oMLX serving `Qwen3.8-27B-4bit`. Adjust the model ID, context size and memory figures for your machine.

## Layout

```
bootstrap.sh                one-liner entry point: downloads/updates the kit in ~/.fabeee-code, then runs setup.sh here
docs/gameplan.md            the full plan: phases 0–7, rationale, rollout checklist
docs/research.md            package and MCP findings (adopted / A-B / rejected), cache pricing, open questions
skills/                     8 token- and compaction-saving skills (Agent Skills format)
context/AGENTS.md           agent rules added as a section of the project's AGENTS.md: Japanese for comments, docs and replies; terse English internally
skills-ja/                  Japanese translations, kept for reference (they cost 13–71% more tokens depending on the model; see docs/research.md)
config/models.local.example.json  template for a local OpenAI-compatible server (oMLX, Ollama, LM Studio, …)
config/settings.json        pi settings: low thinking, codemode, compaction sized for 32k
config/permissions.json     auto-mode policy for pi-permission-system (copied to .pi/extensions/pi-permission-system/config.json)
config/classifier.json      settings and instructions for the optional LLM review in auto mode
config/mcp.json             Probe (local code search), Context (local library docs), DeepWiki and Obscura (browser), both optional
config/models.cloud.example.json  template for any OpenAI-compatible cloud provider
agents/                     subagents copied to .pi/agents/ (@gotgenes/pi-subagents): architect, frontend, backend, unit-tester
extensions/quality-gate.ts  runs the project's fast check when the agent finishes and feeds failures back
extensions/skills-global.ts /skills-global pi command: copies chosen project skills to ~/.pi/agent/skills
extensions/pi-agents-md.ts  makes pi read .pi/AGENTS.md instead of the root AGENTS.md/CLAUDE.md other harnesses use
extensions/project-models.ts registers the providers in a project's .pi/models.json (pi only reads models.json globally)
scripts/setup.sh            guided setup, run from a project folder: writes the whole pi setup into the project
scripts/lib/pi-config.mjs   JSON/project helper used by setup.sh (backs up every file it changes)
scripts/lib/packs.sh        which extensions belong to which pack
scripts/lib/i18n.sh         message loader; catalogs in scripts/lib/lang/{en,ja,ko}.txt
scripts/lib/check-i18n.mjs  checks the catalogs have the same keys and placeholders (run after editing messages)
scripts/install.sh          installs skills, the extension, MCP config and package tiers
scripts/count_tokens.py     compares token counts of skills/ vs skills-ja/ across tokenizers (HF tokenizer.json, OpenAI o200k, Kimi)
```

## Quick start

Run this one-liner from inside the project you want to work on:

```bash
curl -fsSL https://raw.githubusercontent.com/farhan-islam-fabeee/fabeee-code/main/bootstrap.sh | bash
```

It downloads the kit to `~/.fabeee-code` (or updates it on later runs), then starts the guided setup in the current folder. Pass setup options after `bash -s --`, for example `curl -fsSL … | bash -s -- --lang=ja --dry-run`. `FABEEE_CODE_HOME` changes where the kit is kept, and `FABEEE_CODE_REF` pins a branch or tag.

To read the script before running it:

```bash
curl -fsSL https://raw.githubusercontent.com/farhan-islam-fabeee/fabeee-code/main/bootstrap.sh -o bootstrap.sh
```

```bash
less bootstrap.sh && bash bootstrap.sh
```

If you've cloned the repo, you can also run `scripts/setup.sh` from your project folder directly.

It first asks for a display language: English, 日本語 or 한국어. Your system locale sets the default, and `--lang=ja` (or `FABEEE_CODE_LANG=ja`) skips the question.

**Everything is written into the project**, so you commit it once and the whole team gets the same setup. Nothing goes into `~/.pi/agent` except what pi itself needs on each machine.

| In the project (commit it) | Per person (never committed) |
|---|---|
| `.pi/models.json`: model providers, loaded by `.pi/extensions/project-models.ts` | API keys: macOS Keychain, an environment variable, or pi's `/login`. `.pi/models.json` only holds a reference such as `${VAR}` or `!security …` |
| `.pi/settings.json`: default model, thinking level, codemode, compaction, packages | pi itself |
| `.pi/mcp.json`: Probe, Context, optional DeepWiki and Obscura | the `probe`, `context`, `obscura` and `rtk` programs (setup offers to install each one it needs) |
| `.pi/extensions/`: quality gate, `/skills-global`, `.pi/AGENTS.md` loader, provider loader | `.pi/npm/` (downloaded packages) and `.pi/handoff.md`, both added to `.gitignore` |
| `.pi/skills/`, `.pi/AGENTS.md`, `.pi/check` | |

pi loads `.pi/` only after you trust the project, so answer yes to its trust prompt on first start.

In a project that's already set up (for example after a teammate committed it), setup offers **"Use it"**: it only prepares your machine (pi, your own API keys, `probe`, `rtk`) and leaves the project as it is. pi installs the project's packages on first start.

**Changing extensions later.** Run setup again in the project and choose **"Add or remove extension packs"**. Switch packs on or off by number, review the changes, and confirm. Removing a pack also deletes the files the kit added for it (its agents, the auto-mode rules, the LLM review settings); files you edited are listed and only deleted if you say yes. The last row, **expert mode**, lets you pick single extensions; it warns you first, because some extensions rely on others in their pack. Setup records each run and the installed packs in `.pi/fabeee-code.json` (commit it). What's actually installed is always read from `.pi/settings.json`.

Otherwise it walks through 7 steps and asks before each change:

1. **Project:** confirms the folder.
2. **pi:** installs pi if it's missing (the official installer or npm), makes sure your shell can find it, and checks the version.
3. **Models:** choose local, cloud or both, saved to `.pi/models.json`.
   - **Local:** oMLX, Ollama, LM Studio, Unsloth Studio, a llama.cpp router, or any OpenAI-compatible server. The script lists the server's models and shows the context window and output limit the server reports. They aren't stored: `project-models.ts` asks the server at startup and whenever the model changes. Setup only asks you for a value the server doesn't report, and uses it as a fallback. For Unsloth Studio, setup can also turn on its built-in web search (off by default). It works only with Studio's models, and pi's permission rules don't apply to those searches.
   - **Cloud:** OpenRouter, DeepSeek, Z.ai, Moonshot, the other providers built into pi, or a custom OpenAI-compatible endpoint with prices and cache lifetime.
   - **API keys:** the macOS Keychain (pi runs `security` on each request), an environment variable (any name for your own endpoints), or pi's own `/login`. There's no plain-text option, because the file is shared.
4. **Settings:** writes `.pi/settings.json` (low thinking by default, codemode, compaction that leaves room on small local windows) with the project's default model.
5. **Kit:** installs the skills into `.pi/skills/`, the `/skills-global` command, the quality gate, and MCP servers in `.pi/mcp.json`: Probe, Context (free local library docs from [Neuledge Context](https://github.com/neuledge/context)), and optionally DeepWiki (free docs for public GitHub repos) and [Obscura](https://github.com/h4ckf0r0day/obscura) (a local headless browser for pages that need JavaScript, clicks or screenshots). MCP support is built into pi, so no extension is needed for it.
6. **Packages:** offers each package tier separately and installs with `pi install -l`, so they're declared in `.pi/settings.json`. Every package runs code, so each tier asks first. The `web` tier is [pi-web-access](https://github.com/nicobailon/pi-web-access): search (Exa by default, no key needed) and page, PDF and GitHub reading. Its own settings are per person, in `~/.pi/agent/web-search.json`.
7. **Project files:** sets up git, `.pi/check` (detected from package.json, Cargo, Go or Python), a starter `.pi/AGENTS.md` if there's none, the agent-rules section in `.pi/AGENTS.md` (replaced on re-runs, the rest of the file untouched), and `.gitignore`. pi reads `.pi/AGENTS.md` instead of the root `AGENTS.md`/`CLAUDE.md`, which other harnesses use; setup never edits those.

Every config file it changes is backed up first (`<file>.backup-<timestamp>`), and it's safe to re-run. `--dry-run` asks the same questions but writes nothing.

To install pieces by hand instead, `./scripts/install.sh all <project>` installs the skills, rules, extensions and MCP config into that project, and `./scripts/install.sh packages <tier> <project>` installs one tier (`core`, `auto`, `classifier`, `tokens`, `web`, `ondemand`, `tuning`, `cloud`, `ab`). `install.sh add|remove <project> <package…>` handles single extensions. [config/models.local.example.json](config/models.local.example.json) and [config/settings.json](config/settings.json) are examples you can copy into a project's `.pi/` (gameplan Phase 0–1).

## Skills

Skills are installed per project in `.pi/skills/`. To make one available everywhere, run `/skills-global` in pi and pick it (or all of them); it's copied to `~/.pi/agent/skills/`. `/skills-global handoff resume` copies those two directly.

| Skill | Saves tokens by |
|---|---|
| [lean-read](skills/lean-read/SKILL.md) | Searching (Probe, `rg`, `fd`) before reading, reading line ranges only, never re-reading |
| [quiet-shell](skills/quiet-shell/SKILL.md) | Using quiet flags, `--stat` before a full diff, and logging long output to a file then grepping it |
| [batch-tools](skills/batch-tools/SKILL.md) | Doing 3+ lookups in one codemode script that returns a short summary |
| [delegate-scout](skills/delegate-scout/SKILL.md) | Sending broad exploration to the read-only `Explore` subagent, which replies in 150 words or fewer |
| [project-map](skills/project-map/SKILL.md) | Keeping a `.pi/MAP.md` of 60 lines or fewer so new sessions skip re-exploring |
| [handoff](skills/handoff/SKILL.md) | Saving state to `.pi/handoff.md` and starting a fresh session instead of compacting |
| [resume](skills/resume/SKILL.md) | Starting a session from the handoff file and map (`/skill:resume`) |
| [find-skills](skills/find-skills/SKILL.md) | Not a token saver: when no installed skill fits the task, searches [skills.sh](https://skills.sh) for one and offers to install it into `.pi/skills/`. Vendored unchanged from [vercel-labs/skills](https://github.com/vercel-labs/skills) (MIT, [license](skills/find-skills/LICENSE)). |
| [web-search](skills/web-search/SKILL.md) | Not a token saver: searches the web with pi-web-access when local sources come up empty, reads at most 2–3 pages, treats page text as data, cites URLs, and saves reusable facts in `.pi/notes/` |
| [docs-lookup](skills/docs-lookup/SKILL.md) | Querying local docs (Context) for one narrow topic, DeepWiki as a fallback, and caching the answer in `.pi/notes/` |

## Auto mode

pi itself runs every command and edit without asking. Setup's **auto** tier adds [pi-permission-system](https://github.com/gotgenes/pi-packages/tree/main/packages/pi-permission-system) with the kit's policy ([config/permissions.json](config/permissions.json)), committed in `.pi/extensions/pi-permission-system/config.json` so the team shares it:

- **Runs without asking:** reading and editing inside the project; read-only shell commands; local git (status, diff, log, add, commit, branch); the project's build, test and lint commands; the kit's MCP servers and web search, skills and subagents.
- **Asks first:** everything else, for example clicking, typing, filling forms or running JavaScript in Obscura's browser (if installed), `git push`, rebase/merge/reset, installing packages, `curl`, deploy and release scripts, `sudo`, and anything outside the project.
- **Blocked:** `.env` files and SSH/AWS credentials. `cc-safety-net` (core tier) still blocks destructive commands.

Each part of a compound command (`a && b`, pipes, `$(...)`) is checked on its own, so an allowed command can't carry a risky one along. Rules are static, with no extra model calls unless you add the LLM review below. Put personal overrides in `config.local.json` next to it (gitignored). In pi, `/permission-system` shows the rules, and `/permission-system:auto-approve on` turns off all prompts for the current session.

**LLM review (optional, off by default).** The `classifier` pack adds [pi-permission-classifier](https://github.com/TacoTakumi/pi-permission-classifier). The rules above still decide first. Anything they would ask about goes to a model, which allows it, denies it with a reason, or leaves it to you. If the model fails or takes over 30 seconds, you get the normal prompt.

- **Always your decision:** access outside the project, and changes to the reviewer's own settings. The model's instructions also tell it to leave `git push`, deployments, destructive git commands and `sudo` to you, but that relies on the model following them. For a guarantee, use `deny` in the rules.
- **Cost:** one extra model call per reviewed action, sent to the session's model: the action, your messages in the session, and any global or root `AGENTS.md`/`CLAUDE.md` (not `.pi/AGENTS.md`). To use another model, set `provider` and `model` in `.pi/extensions/pi-permission-classifier/config.json`. It must support tool calls. `/permission-model` only changes your personal settings, which the project file overrides.
- **Instructions:** [config/classifier.json](config/classifier.json) is the package's default text (MIT) plus the kit's list of actions to leave to you.

## Agents

With the on-demand tier (which installs [`@gotgenes/pi-subagents`](https://www.npmjs.com/package/@gotgenes/pi-subagents)), setup copies four agents into the project's `.pi/agents/`, next to its built-ins (`general-purpose`, `Explore`, `Plan`). Ask for them by name, for example "use architect to design X, then frontend and backend to build it, then unit-tester".

| Agent | Does | Writes |
|---|---|---|
| [architect](agents/architect.md) | Designs a change as atomic, modular slices (one responsibility, small interface, mergeable and revertable on its own, in build order), plus approach, risks and a test plan per slice | only `design.md` |
| [frontend](agents/frontend.md) | Implements UI changes in the project's frontend style | frontend code |
| [backend](agents/backend.md) | Implements APIs, logic, data access and migrations | backend code |
| [unit-tester](agents/unit-tester.md) | Writes and runs unit tests with the project's framework; reports bugs instead of fixing code | test files |

**Access limits per agent.** Each agent has a `tools:` allowlist, and with auto mode (pi-permission-system) its `permission:` rules are enforced on top of the project's:

| Agent | Tools | Limits |
|---|---|---|
| architect | read, grep, find, ls, write | writes only `design.md`; no shell |
| frontend, backend | read, grep, find, ls, bash, edit, write | no git writes (status/diff/log only), nothing outside the project |
| unit-tester | same | writes only test files (`*.test.*`, `*.spec.*`, `*_test.*`, `test_*`, `tests/`, `test/`, `__tests__/`, `spec/`, snapshots); no git writes; nothing outside the project |

An agent that hits an "ask" rule shows the prompt in your session. To keep frontend and backend in their own folders, add a `path_write:` map to their files, for example `"*": deny` then `"src/web/*": allow`. Without auto mode, only the `tools:` allowlists apply.

They follow the project's `.pi/AGENTS.md` and use your session's model unless their `model:` field says otherwise. Edit or add agents in `.pi/agents/` (Markdown with a YAML header; the file name is the agent name).

## Status

`scripts/setup.sh` has been tested end to end in throwaway folders against a mock model server, in all four languages. The skills and the quality gate haven't been run inside pi yet, and several config details still need checking against pi's schemas. [docs/research.md](docs/research.md) lists them under "Not verified".
