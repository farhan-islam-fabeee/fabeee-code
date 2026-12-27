# Extension packs, shared by setup.sh and install.sh (bash 3.2 compatible: no associative arrays).
# To change a pack, edit its array; to add one, also add its name to PACKS and a
# pack_desc_<name> message to every lang/*.txt.
PACKS="core auto classifier tokens web ondemand cloud tuning ab"

pack_core=(pi-lens cc-safety-net @ssk_dev/rpiv-todo-lean pi-rtk-optimizer)
pack_auto=(@gotgenes/pi-permission-system)
pack_classifier=(pi-permission-classifier)   # needs the auto pack
pack_tokens=(@sting8k/pi-vcc pi-prefix-stabilizer pi-caveman)
pack_web=(pi-web-access)
pack_ondemand=(@narumitw/pi-plan-mode pi-simplify @gotgenes/pi-subagents)
pack_cloud=(pi-cache-optimizer pi-context-diet)
pack_tuning=(pi-context-view)
pack_ab=(pi-hashline-edit-pro)

valid_pack() { [[ -n ${1:-} && " $PACKS " == *" $1 "* ]]; }

# pack_list PACK: its packages, space separated. PACK must be valid: it goes through eval.
pack_list() { valid_pack "$1" && eval "printf '%s' \"\${pack_$1[*]}\""; }

# has_pkg SETTINGS PACKAGE: is it declared there, as "npm:<name>" or "npm:<name>@<version>"?
has_pkg() { grep -q "\"npm:$2[\"@]" "$1" 2>/dev/null; }
