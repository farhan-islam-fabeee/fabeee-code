#!/usr/bin/env bash
# Install parts of fabeee-code into a project, so the whole setup is committed and shared.
# [project] defaults to the current folder. Nothing is written to ~/.pi/agent.
#
#   ./scripts/install.sh skills [project]           skills/* -> .pi/skills/, /skills-global command
#   ./scripts/install.sh context [project]          rules section in .pi/AGENTS.md, extension that makes pi read it
#   ./scripts/install.sh models [project]           extension that loads .pi/models.json (project model providers)
#   ./scripts/install.sh extension [project]        quality gate -> .pi/extensions/
#   ./scripts/install.sh agents [project]           agents/*.md -> .pi/agents/ (@gotgenes/pi-subagents: architect, frontend, ...)
#   ./scripts/install.sh mcp [project]              config/mcp.json -> .pi/mcp.json (only if absent)
#   ./scripts/install.sh permissions [project]      auto-mode policy -> .pi/extensions/pi-permission-system/config.json (only if absent)
#   ./scripts/install.sh classifier [project]       LLM review for auto mode -> .pi/extensions/pi-permission-classifier/config.json
#   ./scripts/install.sh packages <tier> [project]  pi install -l the packages in a tier (tiers: scripts/lib/packs.sh)
#   ./scripts/install.sh add <project> <pkg...>     pi install -l single packages
#   ./scripts/install.sh remove <project> <pkg...>  pi remove -l single packages
#   ./scripts/install.sh all [project]              skills + context + models + extension + agents + mcp (no packages)
#
# Set DRY_RUN=1 to print actions without doing them. Messages follow FABEEE_CODE_LANG (en, ja, ko).

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=lib/i18n.sh
source "$ROOT/scripts/lib/i18n.sh"
set_lang "${FABEEE_CODE_LANG:-en}"
# shellcheck source=lib/packs.sh
source "$ROOT/scripts/lib/packs.sh"

run() {
  if [[ "${DRY_RUN:-0}" == "1" ]]; then echo "+ $*"; else "$@"; fi
}

# say KEY [ARG...]: print a message indented two spaces, like setup.sh's output.
say() { local m; m=$(t "$@"); printf '  %s\n' "${m#"${m%%[! ]*}"}"; }

project_dir() { printf '%s' "${1:-${FABEEE_CODE_PROJECT:-$PWD}}"; }

add_extension() { # add_extension PROJECT FILE
  run mkdir -p "$1/.pi/extensions"
  run cp "$ROOT/extensions/$2" "$1/.pi/extensions/$2"
}

install_skills() {
  local project target
  project=$(project_dir "${1:-}")
  target="$project/.pi/skills"
  run mkdir -p "$target"
  local names=()
  for dir in "$ROOT"/skills/*/; do
    local name; name="$(basename "$dir")"
    run rm -rf "$target/$name"
    run cp -R "$dir" "$target/$name"
    names+=("$name")
  done
  say inst_skill "$(printf '%s, ' "${names[@]}" | sed 's/, $//')"
  add_extension "$project" skills-global.ts
  say inst_skills_done "$target"
}

install_context() {
  local project target
  project=$(project_dir "${1:-}")
  target="$project/.pi/AGENTS.md"
  run mkdir -p "$project/.pi"
  local begin="<!-- fabeee-code:rules -->" end="<!-- /fabeee-code:rules -->" tmp
  tmp=$(mktemp)
  # Keep everything outside our marked section (dropping trailing blank lines), then append it fresh.
  if [[ -f $target ]]; then
    awk -v b="$begin" -v e="$end" '
      $0 == b { skip = 1; next }
      $0 == e { skip = 0; next }
      skip { next }
      /^$/ { blank++; next }
      { while (blank > 0) { print ""; blank-- } print }' "$target" > "$tmp"
  fi
  { [[ -s $tmp ]] && { cat "$tmp"; echo; }; echo "$begin"; cat "$ROOT/context/AGENTS.md"; echo "$end"; } > "$tmp.new"
  if [[ -f $target ]] && cmp -s "$tmp.new" "$target"; then
    say inst_agents_same "$target"
  else
    run cp "$tmp.new" "$target"
    say inst_agents_done "$target"
  fi
  rm -f "$tmp" "$tmp.new"
  # Makes pi read .pi/AGENTS.md instead of the root AGENTS.md/CLAUDE.md other harnesses use.
  add_extension "$project" pi-agents-md.ts
}

install_models() {
  add_extension "$(project_dir "${1:-}")" project-models.ts
}

install_agents() {
  local project target names=()
  project=$(project_dir "${1:-}")
  target="$project/.pi/agents"
  run mkdir -p "$target"
  for f in "$ROOT"/agents/*.md; do
    run cp "$f" "$target/"
    names+=("$(basename "$f" .md)")
  done
  say inst_agents_list "$(printf '%s, ' "${names[@]}" | sed 's/, $//')"
}

install_extension() {
  add_extension "$(project_dir "${1:-}")" quality-gate.ts
  say inst_ext_done
}

install_mcp() {
  local file
  file="$(project_dir "${1:-}")/.pi/mcp.json"
  if [[ -e $file ]]; then
    say inst_mcp_exists "$file"
  else
    run mkdir -p "$(dirname "$file")"
    run cp "$ROOT/config/mcp.json" "$file"
    say inst_mcp_done
  fi
  command -v probe >/dev/null || say inst_probe_missing
}

install_permissions() {
  # Read by pi-permission-system; a folder without index.ts, so pi doesn't load it as an extension.
  local file
  file="$(project_dir "${1:-}")/.pi/extensions/pi-permission-system/config.json"
  if [[ -e $file ]]; then say inst_perm_exists "$file"; return; fi
  run mkdir -p "$(dirname "$file")"
  run cp "$ROOT/config/permissions.json" "$file"
  say inst_perm_done "$file"
}

install_classifier() { # the LLM reviewer: its config, plus its entry in the auto-mode rules
  local project file
  project=$(project_dir "${1:-}")
  file="$project/.pi/extensions/pi-permission-classifier/config.json"
  if [[ -e $file ]]; then say inst_perm_exists "$file"
  else
    run mkdir -p "$(dirname "$file")"
    run cp "$ROOT/config/classifier.json" "$file"
    say inst_class_done "$file"
  fi
  file="$project/.pi/extensions/pi-permission-system/config.json"
  [[ "${DRY_RUN:-0}" == "1" ]] && { run node "$ROOT/scripts/lib/pi-config.mjs" classifier "$file" on; return; }
  node "$ROOT/scripts/lib/pi-config.mjs" classifier "$file" on || say inst_class_manual "$file" '"authorizerChain": ["permission-judge"]'
}

install_packages() {
  valid_pack "${1:-}" || { say inst_pkg_usage "$0" >&2; exit 2; }
  # shellcheck disable=SC2046  # package names have no spaces
  add_packages "$(project_dir "${2:-}")" $(pack_list "$1")
}

add_packages() { # add_packages PROJECT PACKAGE...
  local project=$1 pkg failed=()
  shift
  say inst_pkg_warn
  for pkg in "$@"; do
    # Replaced subagent package: both register a `subagent` tool, so drop the old one first.
    if [[ $pkg == @gotgenes/pi-subagents ]] && has_pkg "$project/.pi/settings.json" pi-subagents; then
      (cd "$project" && run pi remove -l --approve npm:pi-subagents) && say inst_pkg_replaced pi-subagents "$pkg"
    fi
    if has_pkg "$project/.pi/settings.json" "$pkg"; then
      say inst_pkg_skip "$pkg"
      continue
    fi
    # -l: declare in .pi/settings.json, download into .pi/npm/. --approve: trust the project for this
    # command only. One failing package (e.g. a native module that won't build) must not stop the rest.
    if ! (cd "$project" && run pi install -l --approve "npm:$pkg"); then
      failed+=("$pkg")
      say inst_pkg_failed "$pkg"
    fi
  done
  if [ "${#failed[@]}" -gt 0 ]; then
    say inst_pkg_failed_hint
    return 1
  fi
}

remove_packages() { # remove_packages PROJECT PACKAGE...
  local project=$1 pkg status=0
  shift
  for pkg in "$@"; do
    has_pkg "$project/.pi/settings.json" "$pkg" || continue
    if (cd "$project" && run pi remove -l --approve "npm:$pkg") &&
      { [[ "${DRY_RUN:-0}" == "1" ]] || ! has_pkg "$project/.pi/settings.json" "$pkg"; }; then
      say inst_pkg_removed "$pkg"
    else
      status=1
      say inst_pkg_failed "$pkg"
    fi
  done
  return $status
}

case "${1:-}" in
  skills) install_skills "${2:-}" ;;
  context) install_context "${2:-}" ;;
  models) install_models "${2:-}" ;;
  extension) install_extension "${2:-}" ;;
  agents) install_agents "${2:-}" ;;
  permissions) install_permissions "${2:-}" ;;
  classifier) install_classifier "${2:-}" ;;
  mcp) install_mcp "${2:-}" ;;
  packages) install_packages "${2:-}" "${3:-}" ;;
  add|remove)
    [ $# -ge 3 ] || { say inst_pkg_usage "$0" >&2; exit 2; }
    "$1_packages" "${@:2}" ;;
  all) install_skills "${2:-}"; install_context "${2:-}"; install_models "${2:-}"; install_extension "${2:-}"; install_agents "${2:-}"; install_mcp "${2:-}" ;;
  *) sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
