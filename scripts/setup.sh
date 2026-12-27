#!/usr/bin/env bash
# Set up pi with fabeee-code for the project in the current directory.
#
#   cd /path/to/your-project
#   /path/to/fabeee-code/scripts/setup.sh [--dry-run] [--lang=en|ja|ko]
#
# Asks for a display language first (English, Japanese or Korean; skip the question
# with --lang or FABEEE_CODE_LANG). Then installs pi if missing, configures a local server, a cloud
# provider or both, installs the kit (skills, global AGENTS.md, quality gate, MCP servers,
# packages you pick) and prepares the project (.pi/check, starter AGENTS.md, .gitignore).
# Every pi config file it changes is backed up first (<file>.backup-<timestamp>).
# --dry-run asks the same questions but writes nothing.
set -euo pipefail

KIT="$(cd "$(dirname "$0")/.." && pwd)"
PROJECT="$(pwd)"
PI_DIR="${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}"
PI_MIN_MINOR=12   # the kit is tested with pi 1.12
FABEEE_CODE_STAMP="$(date +%Y%m%d-%H%M%S)"
# shellcheck source=lib/i18n.sh
LANG_ARG="${FABEEE_CODE_LANG:-}"   # read before set_lang, which exports FABEEE_CODE_LANG
source "$KIT/scripts/lib/i18n.sh"
# shellcheck source=lib/packs.sh
source "$KIT/scripts/lib/packs.sh"
set_lang en

DRY_RUN=0
for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=1 ;;
    --lang=*) LANG_ARG=${arg#--lang=} ;;
    -h|--help) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) printf '%s\n' "$(t unknown_option "$arg")" >&2; exit 2 ;;
  esac
done
# Colors only on a terminal, and never when NO_COLOR is set (https://no-color.org).
if [[ -t 1 && -z ${NO_COLOR:-} ]]; then
  B=$'\033[1m' DIM=$'\033[2m' G=$'\033[32m' Y=$'\033[33m' R=$'\033[31m' C=$'\033[36m' N=$'\033[0m'
else B="" DIM="" G="" Y="" R="" C="" N=""; fi
RULE="──────────────────────────────────────────────────────────"
printf '\n %s┌──────────────────────────────────────────┐%s\n' "$C" "$N"
printf ' %s│%s  %sfabeee-code%s  %s·  pi coding agent setup%s  %s│%s\n' "$C" "$N" "$B" "$N" "$DIM" "$N" "$C" "$N"
printf ' %s└──────────────────────────────────────────┘%s\n' "$C" "$N"
if [[ -n $LANG_ARG ]] && valid_lang "$LANG_ARG"; then set_lang "$LANG_ARG"; else choose_language; fi
export DRY_RUN FABEEE_CODE_STAMP FABEEE_CODE_DRY_RUN="$DRY_RUN"

# ---------- ui ----------
# Steps read as:   1/7  Title        Questions:  ? Question        Results:  ✓ done  ! note  ✗ error
#                  ───────────                   1  option
#                                                › Choose 1-3:
step() {
  local title=$* num="•" re='^([0-9]+/[0-9]+) (.*)$'
  if [[ $title =~ $re ]]; then num=${BASH_REMATCH[1]}; title=${BASH_REMATCH[2]}; fi
  printf '\n %s%s%s  %s%s%s\n' "$C$B" "$num" "$N" "$B" "$title" "$N"
  printf ' %s%s%s\n' "$DIM" "$RULE" "$N"
}
info() { printf '  %s\n' "$*"; }
note() { printf '  %s%s%s\n' "$DIM" "$*" "$N"; }
ok()   { printf '  %s✓%s %s\n' "$G" "$N" "$*"; }
warn() { printf '  %s!%s %s\n' "$Y" "$N" "$(trim "$*")"; }
die()  { printf '\n  %s✗ %s%s\n' "$R" "$*" "$N" >&2; exit 1; }
run()  { if [[ $DRY_RUN == 1 ]]; then printf '  %s+ %s%s\n' "$DIM" "$*" "$N"; else "$@"; fi; }
Q="  $C?$N "                # question marker
trim() { printf '%s' "${1#"${1%%[! ]*}"}"; }   # some catalog messages start with spaces
P="  ${C}›${N} "                # input marker

ask() { # ask VAR "Prompt" [default]
  local __var=$1 __prompt __def=${3:-} __ans=""
  __prompt=$(trim "$2")
  if [[ -n $__def ]]; then read -r -p "$Q$__prompt $DIM[$__def]$N: " __ans || die "$(t no_input)"
  else read -r -p "$Q$__prompt: " __ans || die "$(t no_input)"; fi
  printf -v "$__var" '%s' "${__ans:-$__def}"
}

ask_secret() { # ask_secret VAR "Prompt"
  # Shows one * per character; Backspace deletes, Ctrl-U clears.
  local __var=$1 __ans="" __ch __tty
  if [[ ! -t 0 ]]; then
    read -r -s -p "$Q$2: " __ans || die "$(t no_input)"
    printf '\n'
    printf -v "$__var" '%s' "$__ans"
    return
  fi
  printf '%s%s: ' "$Q" "$2"
  # Echo stays off for the whole entry, so pasted text can't flash between reads.
  __tty=$(stty -g)
  trap 'stty "$__tty"; printf "\n"; exit 130' INT TERM
  stty -echo -icanon min 1 time 0
  while IFS= read -r -n 1 __ch && [[ -n $__ch ]]; do
    case $__ch in
      $'\177'|$'\b') if [[ -n $__ans ]]; then __ans=${__ans%?}; printf '\b \b'; fi ;;
      $'\025') while [[ -n $__ans ]]; do __ans=${__ans%?}; printf '\b \b'; done ;;
      [[:cntrl:]]) ;;
      *) __ans+=$__ch; printf '*' ;;
    esac
  done
  stty "$__tty"
  trap - INT TERM
  printf '\n'
  printf -v "$__var" '%s' "$__ans"
}

confirm() { # confirm "Question" [y|n]
  local def=${2:-y} hint="Y/n" ans=""
  [[ $def == n ]] && hint="y/N"
  read -r -p "$Q$(trim "$1") $DIM[$hint]$N " ans || die "$(t no_input)"
  case "${ans:-$def}" in [Yy]*) return 0 ;; *) return 1 ;; esac
}

choose() { # choose VAR "Question" option... -> VAR is the 1-based index
  local __var=$1 __q=$2 i=1 o ans=""
  shift 2
  printf '%s%s%s%s\n' "$Q" "$B" "$__q" "$N"
  for o in "$@"; do printf '    %s%2d%s  %s\n' "$C" "$i" "$N" "$o"; i=$((i + 1)); done
  while true; do
    read -r -p "$P$(t choose_n $#) " ans || die "$(t no_input)"
    if [[ $ans =~ ^[0-9]+$ ]] && [ "$ans" -ge 1 ] && [ "$ans" -le $# ]; then break; fi
    warn "$(t enter_number $#)"
  done
  printf -v "$__var" '%s' "$ans"
}

upper_env() { printf '%s_API_KEY' "$(printf '%s' "$1" | tr '[:lower:].-' '[:upper:]__')"; }

find_node() {
  NODE=$(command -v node 2>/dev/null || true)
  local bundled="${XDG_DATA_HOME:-$HOME/.local/share}/pi-node/current/bin"
  if [[ -z $NODE && -x "$bundled/node" ]]; then NODE="$bundled/node"; PATH="$bundled:$PATH"; fi
  [[ -n $NODE ]]
}
cfg() { "$NODE" "$KIT/scripts/lib/pi-config.mjs" "$@"; }

# ---------- api keys ----------
# Keys never go into the project (it is committed and shared): .pi/models.json only holds a
# reference that each person's machine resolves, a Keychain lookup or an environment variable.
keychain_svc() { printf 'fabeee-code:%s' "$1"; }
keychain_ref() { printf '!security find-generic-password -a fabeee-code -s %s -w' "$(keychain_svc "$1")"; }

store_keychain_key() { # store_keychain_key ID: save the key for provider ID; sets KEY_VALUE
  local svc hex; svc=$(keychain_svc "$1")
  if [[ $DRY_RUN == 1 ]]; then ask_secret KEY_VALUE "$(t key_dry "$1")"; return; fi
  KEY_VALUE=""
  while [[ -z $KEY_VALUE ]]; do ask_secret KEY_VALUE "$(t key_enter "$1")"; done
  # Through stdin (security -i), hex-encoded: the key never shows up in the process list and
  # needs no quoting. Read it back, because security -i doesn't report failures reliably.
  hex=$(printf '%s' "$KEY_VALUE" | od -An -v -tx1 | tr -d ' \n')
  printf 'add-generic-password -U -a fabeee-code -s "%s" -X %s\n' "$svc" "$hex" | security -i >/dev/null 2>&1 || true
  [[ $(security find-generic-password -a fabeee-code -s "$svc" -w 2>/dev/null) == "$KEY_VALUE" ]] || die "$(t keychain_failed)"
  ok "$(t key_stored "$svc")"
}

# ask_env_name DEFAULT: sets ENV_NAME, the variable that holds the key ($NAME and ${NAME} are fine too).
ask_env_name() {
  while true; do
    ask ENV_NAME "$(t env_name_q)" "$1"
    ENV_NAME=${ENV_NAME#\$}; ENV_NAME=${ENV_NAME#\{}; ENV_NAME=${ENV_NAME%\}}
    [[ $ENV_NAME =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] && return
    warn "$(t env_name_bad)"
  done
}

# read_env_key: KEY_VALUE and KEY_REF from the variable ENV_NAME.
read_env_key() {
  KEY_VALUE=${!ENV_NAME:-} KEY_REF="\${$ENV_NAME}"
  if [[ -n $KEY_VALUE ]]; then ok "$(t env_set "$ENV_NAME")"
  else
    warn "$(t env_unset "$ENV_NAME" "$ENV_NAME")"
    ask_secret KEY_VALUE "$(t key_paste)"
  fi
}

# pick_key_storage ID ENV_VAR ALLOW_LOGIN
# ALLOW_LOGIN=1 is a provider built into pi, which only reads its own ENV_VAR; otherwise the
# variable can have any name and ENV_VAR is just the suggestion.
# Sets KEY_REF (models.json "apiKey" value, empty = leave pi's default lookup alone),
# KEY_VALUE (in memory only, used to list models during setup), KEY_KIND and NEED_LOGIN.
pick_key_storage() {
  local id=$1 envvar=$2 allow_login=$3 c
  local labels=() kinds=()
  if [[ $allow_login == 1 ]]; then labels+=("$(t key_login "$id")"); kinds+=(login); fi
  if [[ $(uname) == Darwin ]]; then labels+=("$(t key_keychain)"); kinds+=(keychain); fi
  if [[ $allow_login == 1 ]]; then labels+=("$(t key_env "$envvar")"); else labels+=("$(t key_env_any)"); fi
  kinds+=(env)
  choose c "$(t key_where "$id")" "${labels[@]}"
  KEY_REF="" KEY_VALUE="" NEED_LOGIN=0 KEY_KIND=${kinds[$((c - 1))]}
  case $KEY_KIND in
    login) NEED_LOGIN=1 ;;
    keychain) store_keychain_key "$id"; KEY_REF=$(keychain_ref "$id") ;;
    env)
      ENV_NAME=$envvar
      [[ $allow_login == 1 ]] || ask_env_name "$envvar"
      read_env_key ;;
  esac
}

# models_failed ID RETRY_LABEL [URL_VAR]: ask what to do after the model list failed.
# URL_VAR (own endpoints only) names the variable with the base URL, so it can be corrected.
# Returns 0 to try again (possibly with a new key), 1 to type the model ID instead.
models_failed() {
  local r old opts=("$2") acts=(retry)
  if [[ -n ${3:-} && $KEY_KIND == env ]]; then opts+=("$(t other_env)"); acts+=(env); fi
  if [[ -n ${3:-} && -z $KEY_KIND ]]; then opts+=("$(t key_env_any)"); acts+=(env); fi   # said "no key", but one is needed
  if [[ -n $KEY_KIND ]]; then opts+=("$(t reenter_key)"); acts+=(key); fi
  if [[ -n ${3:-} ]]; then opts+=("$(t change_url)"); acts+=(url); fi
  opts+=("$(t type_model)"); acts+=(type)
  choose r "$(t what_now)" "${opts[@]}"
  case ${acts[$((r - 1))]} in
    env) [[ -n $KEY_KIND ]] || ENV_NAME=$(upper_env "$1")
         KEY_KIND=env; ask_env_name "$ENV_NAME"; read_env_key ;;
    key) if [[ $KEY_KIND == keychain ]]; then store_keychain_key "$1"
         else ask_secret KEY_VALUE "$(t key_enter "$1")"; warn "$(t env_update "$ENV_NAME" "$ENV_NAME")"; fi ;;
    url) old=${!3}; ask "$3" "$(t base_url)" "$old" ;;
    type) return 1 ;;
  esac
  return 0
}

# model_limits URL MODEL: context window and max output, as the server reports them.
# Sets CTX and MAXOUT to what goes into models.json: empty when the server reports the value (the
# project-models extension reads it live), otherwise what the user types.
model_limits() {
  local reported c o
  reported=$(FABEEE_CODE_KEY="$KEY_VALUE" cfg server-limits "$1" "$2" 2>/dev/null) || reported="- -"
  read -r c o <<< "$reported"
  CTX="" MAXOUT=""
  [[ $c != - ]] && ok "$(t limits_ctx "$c")"
  [[ $o != - ]] && ok "$(t limits_out "$o")"
  if [[ $c == - ]]; then
    warn "$(t limits_no_ctx)"
    while ! [[ $CTX =~ ^[1-9][0-9]*$ ]]; do ask CTX "$(t ctx_q)" ""; [[ $CTX =~ ^[1-9][0-9]*$ ]] || warn "$(t ctx_number)"; done
  fi
  if [[ $o == - ]]; then
    ask MAXOUT "$(t maxout_q)" ""
    [[ $MAXOUT =~ ^[1-9][0-9]*$ ]] || MAXOUT=""
  fi
  info "$(t limits_live)"
}

# pick_model VAR "candidates (newline separated)"
pick_model() {
  local __var=$1 list=$2 filter n
  n=$(printf '%s\n' "$list" | grep -c . || true)
  if [ "$n" -gt 30 ]; then
    ask filter "$(t models_filter "$n")" ""
    list=$(printf '%s\n' "$list" | grep -i -- "$filter" | head -n 30 || true)
    n=$(printf '%s\n' "$list" | grep -c . || true)
  fi
  if [ "$n" -eq 0 ]; then ask "$__var" "$(t model_id)" ""; return; fi
  local arr=() line idx
  while IFS= read -r line; do [[ -n $line ]] && arr+=("$line"); done <<< "$list"
  arr+=("$(t type_model_instead)")
  choose idx "$(t which_model)" "${arr[@]}"
  if [ "$idx" -eq "${#arr[@]}" ]; then ask "$__var" "$(t model_id)" ""; else printf -v "$__var" '%s' "${arr[$((idx - 1))]}"; fi
}

# ---------- state ----------
PI_PROJECT="$PROJECT/.pi"
MODELS="$PI_PROJECT/models.json"
SETTINGS="$PI_PROJECT/settings.json"
PERMS="$PI_PROJECT/extensions/pi-permission-system/config.json"
STATE="$PI_PROJECT/fabeee-code.json"   # written by setup: when it ran and which packs are installed
USE_LOCAL=0 USE_CLOUD=0
LOCAL_PROVIDER="" LOCAL_MODEL="" LOCAL_URL="" LOCAL_BACKEND="" STUDIO_SEARCH=0
CLOUD_PROVIDER="" CLOUD_MODEL="" CLOUD_LOGIN=0
INSTALLED_PKGS="" FAILED_TIERS=""

# ---------- 1. project ----------
step "$(t step_project)"
info "$(t project_folder "$PROJECT")"
[[ "$PROJECT" == "$HOME" || "$PROJECT" == "/" ]] && die "$(t not_in_home "$PROJECT")"
[[ "$PROJECT" == "$KIT" ]] && warn "$(t kit_folder)"
[[ $DRY_RUN == 1 ]] && warn "$(t dry_run_notice)"
confirm "$(t confirm_setup)" y || exit 0
command -v curl >/dev/null 2>&1 || die "$(t need_curl)"

# ---------- 2. pi ----------
step "$(t step_pi)"
# Keep the user's PATH while installing: pi's installer links pi into a folder that is already
# on PATH (for example /opt/homebrew/bin), and it can only do that if we haven't added ours.
if ! command -v pi >/dev/null 2>&1 && [[ ! -x $PI_DIR/bin/pi ]]; then
  warn "$(t pi_missing)"
  choose how "$(t pi_how)" "$(t pi_opt_official)" "$(t pi_opt_npm)" "$(t cancel)"
  case $how in
    1) run sh -c 'curl -fsSL https://pi.dev/install.sh | sh' ;;
    2) find_node || die "$(t node_missing_npm)"
       nv=$("$NODE" -p 'process.versions.node')
       "$NODE" -e 'const [a,b]=process.versions.node.split(".").map(Number);process.exit(a>22||(a===22&&b>=19)?0:1)' \
         || die "$(t node_too_old "$nv")"
       run npm install -g --ignore-scripts @earendil-works/pi-coding-agent ;;
    3) exit 0 ;;
  esac
  hash -r
fi
if command -v pi >/dev/null 2>&1; then
  ok "$(t pi_found "$(pi --version 2>/dev/null)" "$(command -v pi)")"
elif [[ -x $PI_DIR/bin/pi ]]; then
  # Installed, but the user's shell won't find it. Offer to fix the profile, then use it here.
  warn "$(t pi_off_path "$PI_DIR/bin/pi")"
  rc="$HOME/.bashrc"; [[ ${SHELL:-} == */zsh ]] && rc="$HOME/.zshrc"
  line="export PATH=\"$PI_DIR/bin:\$PATH\""
  if grep -qsF "$PI_DIR/bin" "$rc"; then
    info "$(t path_in_rc "$rc")"
  elif confirm "$(t path_add_q "$PI_DIR/bin" "$rc")" y; then
    if [[ $DRY_RUN == 1 ]]; then run "append to $rc: $line"
    else printf '\n# pi (added by fabeee-code setup)\n%s\n' "$line" >> "$rc"; ok "$(t path_added "$rc")"; fi
  else
    warn "$(t path_manual "$line")"
  fi
  PATH="$PI_DIR/bin:$PATH"
  ok "$(t pi_found "$(pi --version 2>/dev/null)" "$PI_DIR/bin/pi")"
elif [[ $DRY_RUN == 0 ]]; then
  die "$(t pi_not_on_path)"
fi
HAVE_PI=0; command -v pi >/dev/null 2>&1 && HAVE_PI=1
if [[ $HAVE_PI == 1 ]]; then
  IFS=. read -r major minor _ <<< "$(pi --version 2>/dev/null)"
  if [[ $major =~ ^[0-9]+$ && $minor =~ ^[0-9]+$ ]] && [ $((major * 1000 + minor)) -lt $((1000 + PI_MIN_MINOR)) ]; then
    warn "$(t pi_too_old "$major.$minor" "1.$PI_MIN_MINOR")"
    confirm "$(t pi_update_q)" y && run pi update self
  fi
fi
find_node || die "$(t node_missing)"

# ---------- rtk (used by pi-rtk-optimizer to rewrite commands) ----------
# Per-machine program, like probe. pi-rtk-optimizer calls `rtk rewrite` itself, so `rtk init`
# (hooks for other agents) is not needed.
ensure_rtk() {
  if command -v rtk >/dev/null 2>&1 && rtk --help 2>&1 | grep -q gain; then
    ok "$(t rtk_found "$(rtk --version 2>/dev/null | head -n 1)")"; return
  fi
  if ! confirm "$(t rtk_install_q)" y; then warn "$(t rtk_later)"; return; fi
  if command -v brew >/dev/null 2>&1; then run brew install rtk || warn "$(t rtk_failed)"
  else run sh -c 'curl -fsSL https://raw.githubusercontent.com/rtk-ai/rtk/refs/heads/master/install.sh | sh' || warn "$(t rtk_failed)"; fi
  hash -r
  [[ $DRY_RUN == 1 ]] && return
  # Another, unrelated "rtk" exists on crates.io; the right one has the `gain` subcommand.
  if ! command -v rtk >/dev/null 2>&1; then warn "$(t rtk_not_on_path)"
  elif rtk --help 2>&1 | grep -q gain; then ok "$(t rtk_found "$(rtk --version 2>/dev/null | head -n 1)")"
  else warn "$(t rtk_wrong)"; fi
}

# ---------- context (Neuledge Context, local library docs for the MCP server) ----------
# Per-machine program, like probe. MacTeX also ships a `context` (ConTeXt); the right one has `serve`.
ensure_context() {
  if command -v context >/dev/null 2>&1 && context --help 2>&1 | grep -qi serve; then return; fi
  command -v context >/dev/null 2>&1 && warn "$(t context_wrong)"
  if confirm "$(t context_install_q)" y; then run npm install -g @neuledge/context || warn "$(t context_later)"
  else warn "$(t context_later)"; fi
}

# ---------- obscura (optional headless browser for the MCP server) ----------
ensure_obscura() {
  command -v obscura >/dev/null 2>&1 && return
  if ! confirm "$(t obscura_install_q)" y; then warn "$(t obscura_later)"; return; fi
  if command -v brew >/dev/null 2>&1; then run brew install obscura || warn "$(t obscura_later)"
  else warn "$(t obscura_later)"; fi
}

# ---------- existing project setup: only prepare this machine ----------
# A teammate cloned a project that is already set up. Everything shared is in the repo; what each
# person still needs is pi (step 2), their own API keys and the probe binary.
machine_setup() {
  step "$(t step_machine)"
  local id ref var def
  # Read the list on fd 3 so the questions inside the loop still read from the terminal.
  while IFS=$'\t' read -r id ref <&3; do
    [[ -n $id ]] || continue
    case $ref in
      '!security '*)
        if security find-generic-password -a fabeee-code -s "$(keychain_svc "$id")" >/dev/null 2>&1; then ok "$(t key_present "$id")"
        elif confirm "$(t key_store_q "$id")" y; then store_keychain_key "$id"; fi ;;
      '$'*)
        var=${ref#\$}; var=${var#\{}; var=${var%\}}
        if [[ $var =~ ^[A-Za-z_][A-Za-z0-9_]*$ && -n ${!var:-} ]]; then ok "$(t env_set "$var")"
        else warn "$(t env_unset "$var" "$var")"; fi ;;
    esac
  done 3< <(cfg key-refs "$MODELS" 2>/dev/null || true)
  def=$(cfg json-get "$SETTINGS" defaultProvider 2>/dev/null || true)
  if [[ -n $def ]] && ! cfg has-provider "$MODELS" "$def" 2>/dev/null; then info "$(t builtin_key_hint "$def" "$def")"; fi
  grep -qs 'pi-rtk-optimizer' "$SETTINGS" && ensure_rtk
  grep -qs '"context"' "$PI_PROJECT/mcp.json" && ensure_context
  grep -qs '"obscura"' "$PI_PROJECT/mcp.json" && ensure_obscura
  if grep -qs '"probe"' "$PI_PROJECT/mcp.json" && ! command -v probe >/dev/null 2>&1; then
    confirm "$(t probe_install_q)" y && run npm install -g @probelabs/probe@latest
  fi
  step "$(t step_next)"
  info "1. $(t next_run "$PROJECT")"
  info ""
  [[ $DRY_RUN == 1 ]] && warn "$(t dry_done)"
  exit 0
}

# ---------- extension packs: add or remove later ----------
# record_state: note this run and what .pi/settings.json declares right now, per pack.
record_state() {
  local pack defs=""
  for pack in $PACKS; do defs+="$pack=$(pack_list "$pack")"$'\n'; done
  PK_PACKS=$defs cfg record-state "$STATE" "$SETTINGS"
}

pack_status() { # pack_status PACK: 0 not installed, 1 installed, 2 only some of its extensions
  local pkg have=0 total=0
  for pkg in $(pack_list "$1"); do
    total=$((total + 1))
    if has_pkg "$SETTINGS" "$pkg"; then have=$((have + 1)); fi
  done
  if [ "$have" -eq 0 ]; then echo 0; elif [ "$have" -eq "$total" ]; then echo 1; else echo 2; fi
}

installed_packs() { # comma-separated, for display
  local pack out=""
  for pack in $PACKS; do
    case $(pack_status "$pack") in
      1) out+=", $pack" ;;
      2) out+=", $pack ($(t packs_partly))" ;;
    esac
  done
  printf '%s' "${out#, }"
}

# checklist "Title" ["Last row"]: toggle CL_LABEL/CL_DETAIL rows. CL_NOW holds the current state
# (0 off, 1 on, 2 partly on) and CL_WANT the wanted one. Returns 1 if the last row was picked.
checklist() {
  local title=$1 extra=${2:-} i n=${#CL_LABEL[@]} mark change ans picks x max
  max=$n; [[ -n $extra ]] && max=$((n + 1))
  while true; do
    printf '\n%s%s%s%s\n' "$Q" "$B" "$title" "$N"
    for ((i = 0; i < n; i++)); do
      case ${CL_WANT[i]} in 1) mark="[x]" ;; 2) mark="[~]" ;; *) mark="[ ]" ;; esac
      change=""
      if [ "${CL_WANT[i]}" -ne "${CL_NOW[i]}" ]; then
        if [ "${CL_WANT[i]}" -eq 0 ]; then change="  $R- $(t packs_will_remove)$N"; else change="  $G+ $(t packs_will_add)$N"; fi
      fi
      printf '    %s%2d%s  %s %s%s\n' "$C" "$((i + 1))" "$N" "$mark" "${CL_LABEL[i]}" "$change"
      if [[ -n ${CL_DETAIL[i]} ]]; then printf '            %s%s%s\n' "$DIM" "${CL_DETAIL[i]}" "$N"; fi
    done
    [[ -n $extra ]] && printf '\n    %s%2d%s  %s\n' "$C" "$max" "$N" "$extra"
    read -r -p "$P$(t packs_prompt) " ans || die "$(t no_input)"
    [[ -z $ans ]] && return 0
    read -r -a picks <<< "${ans//,/ }"
    for x in ${picks[@]+"${picks[@]}"}; do
      if ! [[ $x =~ ^[0-9]{1,3}$ ]] || [ "$((10#$x))" -lt 1 ] || [ "$((10#$x))" -gt "$max" ]; then
        warn "$(t enter_number "$max")"; continue
      fi
      i=$((10#$x - 1))
      [ "$i" -eq "$n" ] && return 1
      # on <-> off; a partly installed pack cycles: complete it, remove it, leave it alone
      case ${CL_WANT[i]} in
        2) CL_WANT[i]=1 ;;
        1) CL_WANT[i]=0 ;;
        *) CL_WANT[i]=1; [ "${CL_NOW[i]}" -eq 2 ] && CL_WANT[i]=2 ;;
      esac
    done
  done
}

want_pkg() { # want_pkg PACKAGE 0|1|2: queue it if that differs from what is installed (2 = leave)
  if has_pkg "$SETTINGS" "$1"; then [ "$2" -eq 0 ] && TO_REMOVE+=("$1")
  elif [ "$2" -eq 1 ]; then TO_ADD+=("$1"); fi
  return 0
}

# find_leftovers: files the kit added for the packages in TO_REMOVE, relative to the project.
# FILES_KIT: identical to the kit's copy. FILES_EDITED: changed since, or personal.
find_leftovers() {
  local pkg f src
  FILES_KIT=() FILES_EDITED=()
  for pkg in "${TO_REMOVE[@]}"; do
    case $pkg in
      @gotgenes/pi-subagents)
        for src in "$KIT"/agents/*.md; do add_leftover ".pi/agents/$(basename "$src")" "$src"; done ;;
      @gotgenes/pi-permission-system)
        f=.pi/extensions/pi-permission-system
        add_leftover "$f/config.json" "$KIT/config/permissions.json"
        add_leftover "$f/config.local.json" /dev/null ;;
      pi-permission-classifier) add_leftover .pi/extensions/pi-permission-classifier/config.json "$KIT/config/classifier.json" ;;
    esac
  done
}
add_leftover() { # add_leftover FILE KIT_COPY
  [[ -f $PROJECT/$1 ]] || return 0
  # Ignore the lines install.sh added to the auto-mode rules for the classifier.
  if grep -vE 'permission-judge|pi-permission-classifier' "$PROJECT/$1" | cmp -s - <(grep -vE 'permission-judge|pi-permission-classifier' "$2"); then FILES_KIT+=("$1"); else FILES_EDITED+=("$1"); fi
}

remove_leftovers() { # delete FILES_KIT, for packages that are really gone, then empty folders
  local f owner dir
  [ "${#FILES_KIT[@]}" -gt 0 ] || return 0
  for f in "${FILES_KIT[@]}"; do
    case $f in .pi/agents/*) owner=@gotgenes/pi-subagents ;; *pi-permission-classifier/*) owner=pi-permission-classifier ;; *) owner=@gotgenes/pi-permission-system ;; esac
    if [[ $DRY_RUN == 0 ]] && has_pkg "$SETTINGS" "$owner"; then continue; fi
    run rm -f "$PROJECT/$f"
    ok "$(t file_removed "$f")"
  done
  for dir in .pi/agents .pi/extensions/pi-permission-system .pi/extensions/pi-permission-classifier; do
    [[ $DRY_RUN == 1 ]] || rmdir "$PROJECT/$dir" 2>/dev/null || true
  done
}

apply_changes() { # install TO_ADD, remove TO_REMOVE, record the result, exit
  local pkg f i failed=0
  FILES_KIT=() FILES_EDITED=()
  # The classifier only works through pi-permission-system: they come together and go together.
  case " ${TO_REMOVE[*]-} " in *" @gotgenes/pi-permission-system "*)
    case " ${TO_REMOVE[*]} " in *" pi-permission-classifier "*) ;; *) if has_pkg "$SETTINGS" pi-permission-classifier; then TO_REMOVE+=(pi-permission-classifier); fi ;; esac
    for i in ${TO_ADD[@]+"${!TO_ADD[@]}"}; do if [[ ${TO_ADD[i]} == pi-permission-classifier ]]; then unset "TO_ADD[i]"; fi; done ;;
  *)
    case " ${TO_ADD[*]-} " in
      *" @gotgenes/pi-permission-system "*) ;;
      *" pi-permission-classifier "*) if ! has_pkg "$SETTINGS" @gotgenes/pi-permission-system; then TO_ADD=(@gotgenes/pi-permission-system "${TO_ADD[@]}"); fi ;;
    esac ;;
  esac
  if [ "$((${#TO_ADD[@]} + ${#TO_REMOVE[@]}))" -eq 0 ]; then ok "$(t packs_no_change)"; printf '\n'; exit 0; fi
  step "$(t step_changes)"
  if [ "${#TO_ADD[@]}" -gt 0 ]; then for pkg in "${TO_ADD[@]}"; do info "$G+$N $pkg"; done; fi
  if [ "${#TO_REMOVE[@]}" -gt 0 ]; then
    for pkg in "${TO_REMOVE[@]}"; do info "$R-$N $pkg"; done
    find_leftovers
    if [ "${#FILES_KIT[@]}" -gt 0 ]; then for f in "${FILES_KIT[@]}"; do info "$R-$N $f"; done; fi
    case " ${TO_REMOVE[*]} " in *" cc-safety-net "*|*" @gotgenes/pi-permission-system "*) warn "$(t packs_guard_warn)" ;; esac
  fi
  if [ "${#FILES_EDITED[@]}" -gt 0 ]; then
    warn "$(t files_edited)"
    for f in "${FILES_EDITED[@]}"; do info "    $f"; done
    if confirm "$(t files_edited_q)" n; then FILES_KIT+=("${FILES_EDITED[@]}"); fi
  fi
  confirm "$(t packs_apply_q)" y || { warn "$(t packs_cancelled)"; printf '\n'; exit 0; }
  if [ "${#TO_REMOVE[@]}" -gt 0 ]; then "$KIT/scripts/install.sh" remove "$PROJECT" "${TO_REMOVE[@]}" || failed=1
    if [[ $DRY_RUN == 0 && -f $PERMS ]] && ! has_pkg "$SETTINGS" pi-permission-classifier; then cfg classifier "$PERMS" off || true; fi
    remove_leftovers
  fi
  if [ "${#TO_ADD[@]}" -gt 0 ]; then
    "$KIT/scripts/install.sh" add "$PROJECT" "${TO_ADD[@]}" || failed=1
    for pkg in "${TO_ADD[@]}"; do   # what the packages need besides themselves
      [[ $DRY_RUN == 1 ]] || has_pkg "$SETTINGS" "$pkg" || continue
      case $pkg in
        pi-rtk-optimizer) ensure_rtk ;;
        @gotgenes/pi-permission-system) "$KIT/scripts/install.sh" permissions "$PROJECT" ;;
        pi-permission-classifier) "$KIT/scripts/install.sh" classifier "$PROJECT" ;;
        @gotgenes/pi-subagents) "$KIT/scripts/install.sh" agents "$PROJECT" ;;
      esac
    done
  fi
  record_state
  printf '\n'
  if [[ $DRY_RUN == 1 ]]; then warn "$(t dry_done)"
  elif [ "$failed" -eq 1 ]; then warn "$(t packs_some_failed)"
  else ok "$B$(t packs_done)$N"; fi
  [[ $DRY_RUN == 1 ]] || info "$(t packs_next)"
  printf '\n'
  exit "$failed"
}

expert_mode() { # pick single extensions; starts from the choices made in the pack list (PACK_WANT)
  local pack pkg want i k=0
  CL_LABEL=() CL_DETAIL=() CL_NOW=() CL_WANT=()
  for pack in $PACKS; do
    for pkg in $(pack_list "$pack"); do
      if has_pkg "$SETTINGS" "$pkg"; then i=1; else i=0; fi
      want=${PACK_WANT[k]}; [ "$want" -eq 2 ] && want=$i
      CL_LABEL+=("$pkg  $DIM($pack)$N") CL_DETAIL+=("") CL_NOW+=("$i") CL_WANT+=("$want")
    done
    k=$((k + 1))
  done
  checklist "$(t expert_title)"
  i=0
  for pack in $PACKS; do
    for pkg in $(pack_list "$pack"); do want_pkg "$pkg" "${CL_WANT[i]}"; i=$((i + 1)); done
  done
  apply_changes
}

manage_packs() {
  local pack pkg i
  TO_ADD=() TO_REMOVE=()
  step "$(t step_manage)"
  note "$(t packs_legend)"
  CL_LABEL=() CL_DETAIL=() CL_NOW=()
  for pack in $PACKS; do
    CL_LABEL+=("$pack: $(t "pack_desc_$pack")") CL_DETAIL+=("$(pack_list "$pack" | sed 's/ /, /g')") CL_NOW+=("$(pack_status "$pack")")
  done
  CL_WANT=("${CL_NOW[@]}")
  while ! checklist "$(t packs_title)" "$(t expert_row)"; do
    printf '\n'
    warn "$(t expert_warn1)"
    info "  $(t expert_warn2)"
    if confirm "$(t expert_q)" n; then PACK_WANT=("${CL_WANT[@]}"); expert_mode; fi
  done
  i=0
  for pack in $PACKS; do
    for pkg in $(pack_list "$pack"); do want_pkg "$pkg" "${CL_WANT[i]}"; done
    i=$((i + 1))
  done
  apply_changes
}

if [[ -f $STATE || -f $MODELS || -f $SETTINGS ]]; then
  info ""
  info "$(t existing_setup "$PI_PROJECT")"
  if last=$(cfg json-get "$STATE" lastRun 2>/dev/null); then info "$(t state_last "$last")"; fi
  packs=$(installed_packs)
  info "$(t packs_now "${packs:-$(t packs_none)}")"
  choose reuse "$(t existing_q)" "$(t existing_use)" "$(t existing_packs)" "$(t existing_redo)"
  case $reuse in 1) machine_setup ;; 2) manage_packs ;; esac
fi

# ---------- 3. models ----------
step "$(t step_models)"
choose mode "$(t mode_q)" "$(t mode_local)" "$(t mode_cloud)" "$(t mode_both)"
case $mode in 1) USE_LOCAL=1 ;; 2) USE_CLOUD=1 ;; 3) USE_LOCAL=1; USE_CLOUD=1 ;; esac

setup_local() {
  local b url needs_key="n" ids="" reasoning images model sampling=""
  info ""
  choose b "$(t local_server_q)" "oMLX" "Ollama" "LM Studio" "Unsloth Studio" "$(t llama_router)" "$(t other_server)"
  case $b in
    1) LOCAL_PROVIDER=omlx url=http://127.0.0.1:8000/v1 needs_key=y LOCAL_BACKEND=omlx ;;
    2) LOCAL_PROVIDER=ollama url=http://127.0.0.1:11434/v1 LOCAL_BACKEND=ollama ;;
    3) LOCAL_PROVIDER=lmstudio url=http://127.0.0.1:1234/v1 LOCAL_BACKEND=lmstudio ;;
    4) LOCAL_PROVIDER=unsloth url=http://127.0.0.1:8888/v1 needs_key=y LOCAL_BACKEND=unsloth
       info "$(t unsloth_key)" ;;
    5) LOCAL_BACKEND=llamacpp
       info "$(t llama_builtin)"
       info "  llama-server --models-dir ~/models --no-models-autoload --jinja --host 127.0.0.1 --port 9931 -ngl 999 -c 32768"
       ask LOCAL_URL "$(t router_url)" "http://127.0.0.1:9931"
       if curl -fsS -m 3 "$LOCAL_URL/health" >/dev/null 2>&1; then ok "$(t router_ok)"; else warn "$(t router_no "$LOCAL_URL")"; fi
       [[ $LOCAL_URL != "http://127.0.0.1:9931" ]] && warn "$(t llama_env "$LOCAL_URL")"
       info "$(t llama_next)"
       LOCAL_PROVIDER=llama.cpp
       return ;;
    6) ask LOCAL_PROVIDER "$(t provider_id)" "local"
       url=http://127.0.0.1:8080/v1 LOCAL_BACKEND=other ;;
  esac
  ask LOCAL_URL "$(t base_url)" "$url"

  if cfg has-provider "$MODELS" "$LOCAL_PROVIDER" 2>/dev/null; then
    warn "$(t provider_exists "$LOCAL_PROVIDER")"
  fi
  if confirm "$(t needs_key_q)" "$needs_key"; then
    pick_key_storage "$LOCAL_PROVIDER" "$(upper_env "$LOCAL_PROVIDER")" 0
  else
    KEY_REF=$LOCAL_PROVIDER KEY_VALUE="" KEY_KIND=""   # dummy key: makes the provider available, the server ignores it
  fi

  while true; do
    info "$(t asking_models "$LOCAL_URL")"
    if ids=$(FABEEE_CODE_KEY="$KEY_VALUE" cfg list-models "$LOCAL_URL" 2>/dev/null); then pick_model model "$ids"; break; fi
    warn "$(t list_failed)"; info "  $ids"
    models_failed "$LOCAL_PROVIDER" "$(t retry)" LOCAL_URL || { ask model "$(t model_id_server)" ""; break; }
  done
  [[ -n $model ]] || die "$(t model_required)"
  LOCAL_MODEL="$LOCAL_PROVIDER/$model"

  model_limits "$LOCAL_URL" "$model"
  reasoning=false; confirm "$(t thinking_q)" y && reasoning=true
  images=0; confirm "$(t images_q)" n && images=1
  if [[ $LOCAL_BACKEND == unsloth ]]; then
    info "$(t unsloth_search_note)"
    # Only web_search: without the list Studio also runs its own terminal and Python, outside pi's permission rules.
    # "off": pi can't answer Studio's approval prompts, and Studio refuses the request otherwise.
    if confirm "$(t unsloth_search_q)" n; then
      sampling='{"enable_tools":true,"enabled_tools":["web_search"],"permission_mode":"off"}' STUDIO_SEARCH=1
    fi
  fi

  PK_ID=$LOCAL_PROVIDER PK_BASE_URL=$LOCAL_URL PK_API_KEY=$KEY_REF PK_MODEL_ID=$model \
  PK_MODEL_NAME="$model (local)" PK_CONTEXT=$CTX PK_MAX_TOKENS=$MAXOUT PK_REASONING=$reasoning \
  PK_IMAGES=$images PK_CACHE_TTL=3600 PK_SAMPLING=$sampling cfg upsert-provider "$MODELS"
  ok "$(t local_model "$LOCAL_MODEL")"
}

setup_cloud() {
  local c sub envvar ids="" model custom=0 url reasoning ttl
  info ""
  warn "$(t cloud_warn)"
  choose c "$(t cloud_q)" \
    "$(t openrouter_opt)" "DeepSeek" "Z.ai (GLM)" "Moonshot (Kimi)" \
    "$(t other_builtin)" "$(t custom_endpoint)"
  case $c in
    1) CLOUD_PROVIDER=openrouter envvar=OPENROUTER_API_KEY ;;
    2) CLOUD_PROVIDER=deepseek envvar=DEEPSEEK_API_KEY ;;
    3) CLOUD_PROVIDER=zai envvar=ZAI_API_KEY ;;
    4) CLOUD_PROVIDER=moonshotai envvar=MOONSHOT_API_KEY ;;
    5) choose sub "$(t which_one)" "OpenAI" "Anthropic" "Google Gemini" "Groq" "Fireworks" "Together AI" "Mistral" "xAI" \
         "Cerebras" "Vercel AI Gateway" "Kimi For Coding $(t subscription)" "Qwen Token Plan $(t subscription)"
       local pids=(openai anthropic google groq fireworks together mistral xai cerebras vercel-ai-gateway kimi-coding qwen-token-plan)
       local envs=(OPENAI_API_KEY ANTHROPIC_API_KEY GEMINI_API_KEY GROQ_API_KEY FIREWORKS_API_KEY TOGETHER_API_KEY MISTRAL_API_KEY XAI_API_KEY CEREBRAS_API_KEY AI_GATEWAY_API_KEY KIMI_API_KEY QWEN_TOKEN_PLAN_API_KEY)
       CLOUD_PROVIDER=${pids[$((sub - 1))]} envvar=${envs[$((sub - 1))]} ;;
    6) custom=1
       ask CLOUD_PROVIDER "$(t provider_id)" "mycloud"
       envvar=$(upper_env "$CLOUD_PROVIDER") ;;
  esac

  if [[ $custom == 0 ]]; then
    pick_key_storage "$CLOUD_PROVIDER" "$envvar" 1
    CLOUD_LOGIN=$NEED_LOGIN
    # Keychain needs an apiKey override; env var / login use pi's built-in lookup.
    if [[ $KEY_REF == "!security"* ]]; then
      PK_ID=$CLOUD_PROVIDER PK_API_KEY=$KEY_REF cfg upsert-provider "$MODELS"
    fi
    while [[ $HAVE_PI == 1 && -n $KEY_VALUE ]]; do
      info "$(t asking_pi_models "$CLOUD_PROVIDER")"
      ids=$(env "$envvar=$KEY_VALUE" pi --no-approve --list-models "$CLOUD_PROVIDER" 2>/dev/null | awk -v p="$CLOUD_PROVIDER" 'NR > 1 && $1 == p { print $2 }' || true)
      [[ -n $ids ]] && break
      warn "$(t list_failed_url "$CLOUD_PROVIDER")"
      models_failed "$CLOUD_PROVIDER" "$(t retry_plain)" || break
    done
    if [[ -n $ids ]]; then pick_model model "$ids"
    else
      [[ -z $KEY_VALUE ]] && info "$(t cant_list "$CLOUD_PROVIDER")"
      ask model "$(t model_id_later)" ""
    fi
  else
    ask url "$(t base_url_v1)" "https://api.example.com/v1"
    pick_key_storage "$CLOUD_PROVIDER" "$envvar" 0
    while true; do
      info "$(t asking_models "$url")"
      if ids=$(FABEEE_CODE_KEY="$KEY_VALUE" cfg list-models "$url" 2>/dev/null); then pick_model model "$ids"; break; fi
      warn "$(t list_failed_url "$url")"; info "  $ids"
      models_failed "$CLOUD_PROVIDER" "$(t retry_plain)" url || { ask model "$(t model_id)" ""; break; }
    done
    [[ -n $model ]] || die "$(t model_required_custom)"
    model_limits "$url" "$model"
    reasoning=false; confirm "$(t thinking_q)" y && reasoning=true
    info "$(t prices)"
    local pin pout pcr pcw
    ask pin "$(t price_input)" "0"; ask pout "$(t price_output)" "0"
    ask pcr "$(t price_cache_read)" "0"; ask pcw "$(t price_cache_write)" "0"
    ask ttl "$(t cache_ttl_q)" "300"
    PK_ID=$CLOUD_PROVIDER PK_BASE_URL=$url PK_API_KEY=$KEY_REF PK_MODEL_ID=$model PK_CONTEXT=$CTX \
    PK_MAX_TOKENS=$MAXOUT PK_REASONING=$reasoning PK_COST="$pin,$pout,$pcr,$pcw" PK_CACHE_TTL=$ttl \
    cfg upsert-provider "$MODELS"
  fi
  if [[ -n $model ]]; then
    CLOUD_MODEL="$CLOUD_PROVIDER/$model"
    ok "$(t cloud_provider_model "$CLOUD_PROVIDER" "$CLOUD_MODEL")"
  else
    ok "$(t cloud_provider "$CLOUD_PROVIDER")"
  fi
}

[[ $USE_LOCAL == 1 ]] && setup_local
[[ $USE_CLOUD == 1 ]] && setup_cloud
# pi reads models.json only from ~/.pi/agent; this project extension loads .pi/models.json.
[[ -f $MODELS || $DRY_RUN == 1 ]] && "$KIT/scripts/install.sh" models "$PROJECT"

# ---------- 4. settings ----------
step "$(t step_settings)"
DEFAULT_MODEL=$LOCAL_MODEL
[[ -z $DEFAULT_MODEL ]] && DEFAULT_MODEL=$CLOUD_MODEL
if [[ -n $LOCAL_MODEL && -n $CLOUD_MODEL ]]; then
  choose d "$(t default_q)" "$(t default_local "$LOCAL_MODEL")" "$(t default_cloud "$CLOUD_MODEL")"
  [ "$d" -eq 2 ] && DEFAULT_MODEL=$CLOUD_MODEL
fi
ENABLED=""
[[ -n $LOCAL_MODEL && -n $CLOUD_MODEL ]] && ENABLED="$LOCAL_MODEL,$CLOUD_MODEL"

export PK_DEFAULT=$DEFAULT_MODEL PK_LOCAL_MODEL=$LOCAL_MODEL PK_ENABLED_MODELS=$ENABLED
info "$(t settings_changes "$SETTINGS")"
cfg apply-settings "$SETTINGS" preview
note "$(t settings_note)"
if confirm "$(t apply_q)" y; then cfg apply-settings "$SETTINGS" write; else warn "$(t settings_skipped)"; fi

# ---------- 5. kit ----------
step "$(t step_kit)"
"$KIT/scripts/install.sh" skills "$PROJECT"
if confirm "$(t gate_q)" y; then
  "$KIT/scripts/install.sh" extension "$PROJECT"
fi

info ""
info "$(t mcp_title)"
servers=()
if confirm "$(t probe_q)" y; then
  servers+=(probe)
  if ! command -v probe >/dev/null 2>&1; then
    if confirm "$(t probe_install_q)" y; then run npm install -g @probelabs/probe@latest
    else warn "$(t probe_later)"; fi
  fi
fi
if confirm "$(t context_q)" y; then servers+=(context); ensure_context; fi
confirm "$(t deepwiki_q)" n && servers+=(deepwiki)
if confirm "$(t obscura_q)" n; then servers+=(obscura); ensure_obscura; fi
if [ "${#servers[@]}" -gt 0 ]; then cfg merge-mcp "$PI_PROJECT/mcp.json" "$KIT/config/mcp.json" "${servers[@]}"; fi

# ---------- 6. packages ----------
step "$(t step_packages)"
warn "$(t packages_warn)"
offer_tier() { # offer_tier TIER DEFAULT "question"
  if [[ $HAVE_PI == 0 ]]; then warn "$(t tier_skip "$1")"; return; fi
  if confirm "$3" "$2"; then
    if "$KIT/scripts/install.sh" packages "$1" "$PROJECT"; then INSTALLED_PKGS+=" $1"
    else INSTALLED_PKGS+=" $1"; FAILED_TIERS+=" $1"; warn "$(t tier_failed "$1")"; fi
  fi
}
offer_tier core y "$(t tier_core)"
[[ $INSTALLED_PKGS == *core* ]] && ensure_rtk
offer_tier auto y "$(t tier_auto)"
if [[ $INSTALLED_PKGS == *auto* ]]; then
  "$KIT/scripts/install.sh" permissions "$PROJECT"
  offer_tier classifier n "$(t tier_classifier)"
  if [[ $INSTALLED_PKGS == *classifier* ]] && { [[ $DRY_RUN == 1 ]] || has_pkg "$SETTINGS" pi-permission-classifier; }; then
    "$KIT/scripts/install.sh" classifier "$PROJECT"
  fi
fi
offer_tier tokens y "$(t tier_tokens)"
if [[ $STUDIO_SEARCH == 1 ]]; then note "$(t unsloth_web_note)"; offer_tier web n "$(t tier_web)"
else offer_tier web y "$(t tier_web)"; fi
offer_tier ondemand y "$(t tier_ondemand)"
# The kit's agents (architect, frontend, backend, unit-tester) run on @gotgenes/pi-subagents from this tier.
[[ $INSTALLED_PKGS == *ondemand* ]] && "$KIT/scripts/install.sh" agents "$PROJECT"
if [[ $USE_CLOUD == 1 ]]; then
  [[ $USE_LOCAL == 1 ]] && note "$(t context_diet_note)"
  offer_tier cloud y "$(t tier_cloud)"
fi
offer_tier tuning n "$(t tier_tuning)"

# ---------- 7. project ----------
step "$(t step_project_files)"
cd "$PROJECT"
if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  confirm "$(t git_init_q)" y && run git init -q
fi
run mkdir -p .pi

suggest=$(cfg detect-check "$PROJECT")
if [[ -s .pi/check ]] && ! confirm "$(t check_replace_q "$(head -n 1 .pi/check)")" n; then
  check=$(head -n 1 .pi/check)
else
  ask check "$(t check_q)" "$suggest"
  if [[ -n $check ]]; then
    if [[ $DRY_RUN == 1 ]]; then run "$(t check_dry "$check")"; else printf '%s\n' "$check" > .pi/check; ok "$(t check_written "$check")"; fi
  fi
fi

if [[ ! -e .pi/AGENTS.md ]]; then
  if confirm "$(t agents_q)" y; then
    if [[ $DRY_RUN == 1 ]]; then run "$(t agents_dry)"; cfg agents-template "$PROJECT" "${check:-}"
    else cfg agents-template "$PROJECT" "${check:-}" > .pi/AGENTS.md; ok "$(t agents_created)"; fi
  fi
else
  ok "$(t agents_exists)"
fi
"$KIT/scripts/install.sh" context "$PROJECT"

# Per-person files stay out of git: the handoff note and the downloaded packages.
for entry in .pi/handoff.md .pi/npm/ .pi/git/ .pi/extensions/pi-permission-system/config.local.json; do
  if ! grep -qxF "$entry" .gitignore 2>/dev/null; then
    if [[ $DRY_RUN == 1 ]]; then run "$(t gitignore_dry "$entry")"
    else printf '%s\n' "$entry" >> .gitignore; ok "$(t gitignore_added "$entry")"; fi
  fi
done

record_state

# ---------- summary ----------
step "$(t step_checks)"
[[ -n $FAILED_TIERS ]] && warn "$(t tiers_failed_summary "${FAILED_TIERS# }")"
if [[ $DRY_RUN == 0 && -n $LOCAL_URL && $LOCAL_BACKEND != llamacpp ]]; then
  if curl -s -m 3 -o /dev/null "$LOCAL_URL/models"; then ok "$(t local_ok "$LOCAL_URL")"; else warn "$(t local_no "$LOCAL_URL")"; fi
fi

step "$(t step_next)"
n=1
next() { info "$n. $*"; n=$((n + 1)); }
next "$(t next_run "$PROJECT")"
[[ $CLOUD_LOGIN == 1 ]] && next "$(t next_login "$CLOUD_PROVIDER")"
[[ -z $DEFAULT_MODEL ]] && next "$(t next_model)"
next "$(t next_map)"
next "$(t next_mcp)"
[[ $INSTALLED_PKGS == *core* ]] && next "$(t next_rtk)"
[[ $INSTALLED_PKGS == *tokens* ]] && next "$(t next_caveman)"
[[ $INSTALLED_PKGS == *auto* ]] && next "$(t next_auto)"
[[ $INSTALLED_PKGS == *classifier* ]] && next "$(t next_classifier)"
next "$(t next_commit)"
info "   $(t next_team)"
if [[ $LOCAL_BACKEND == omlx ]]; then
  info ""
  info "$(t omlx_tip1)"
  info "$(t omlx_tip2)"
fi
info ""
note "$(t measure)"
printf '\n'
if [[ $DRY_RUN == 1 ]]; then warn "$(t dry_done)"; else ok "$B$(t setup_done)$N"; fi
printf '\n'
exit 0
