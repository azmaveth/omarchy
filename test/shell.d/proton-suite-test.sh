#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

TEST_TMP=$(mktemp -d)
trap 'rm -rf "$TEST_TMP"' EXIT

STUB_BIN="$TEST_TMP/bin"
CALL_LOG="$TEST_TMP/calls.log"
INSTALL="$ROOT/bin/omarchy-install-service-proton-suite"
REMOVE="$ROOT/bin/omarchy-remove-service-proton-suite"
INSTALLED="$ROOT/bin/omarchy-installed-service-proton-suite"
mkdir -p "$STUB_BIN"
: >"$CALL_LOG"

cat >"$STUB_BIN/omarchy-pkg-present" <<'SH'
#!/bin/bash
[[ " ${PREINSTALLED_PACKAGES:-} " == *" $1 "* ]]
SH

cat >"$STUB_BIN/omarchy-pkg-add" <<'SH'
#!/bin/bash
printf 'pkg-add %s\n' "$*" >>"$CALL_LOG"
SH

cat >"$STUB_BIN/omarchy-pkg-drop" <<'SH'
#!/bin/bash
printf 'pkg-drop %s\n' "$*" >>"$CALL_LOG"
SH

cat >"$STUB_BIN/omarchy-cmd-present" <<'SH'
#!/bin/bash
command -v "$1" >/dev/null 2>&1
SH

cat >"$STUB_BIN/omarchy-cmd-missing" <<'SH'
#!/bin/bash
if [[ $1 == "secret-tool" && ${SECRET_TOOL_MODE:-ok} == "missing" ]]; then
  exit 0
fi
! command -v "$1" >/dev/null 2>&1
SH

cat >"$STUB_BIN/proton" <<'SH'
#!/bin/bash
set -euo pipefail

case "${PROTON_HELP_MODE:-valid}:$*" in
valid:"vpn connections get --help")
  printf 'Usage:\n  proton vpn connections get [flags]\n'
  ;;
valid:"bridge service get --help")
  printf 'Usage:\n  proton bridge service get [flags]\n'
  ;;
valid:"vpn connections disconnect --yes")
  printf 'proton-disconnect\n' >>"$CALL_LOG"
  ;;
root:*)
  printf 'Usage:\n  proton [command]\n\nAvailable Commands:\n  bridge  Proton Bridge\n  vpn     Proton VPN\n'
  ;;
*)
  exit 1
  ;;
esac
SH

cat >"$STUB_BIN/systemctl" <<'SH'
#!/bin/bash
printf 'systemctl %s\n' "$*" >>"$CALL_LOG"

case "${SYSTEMCTL_MODE:-ok}:$*" in
fail-packaged:"--user disable --now protonmail-bridge.service") exit 1 ;;
fail-packaged:"--user show protonmail-bridge.service --no-pager --property=LoadState,ActiveState") exit 1 ;;
inactive-packaged:"--user disable --now protonmail-bridge.service") exit 1 ;;
inactive-packaged:"--user show protonmail-bridge.service --no-pager --property=LoadState,ActiveState")
  printf 'LoadState=loaded\nActiveState=inactive\n'
  ;;
esac
SH

cat >"$STUB_BIN/update-desktop-database" <<'SH'
#!/bin/bash
printf 'desktop-db %s\n' "$*" >>"$CALL_LOG"
SH

cat >"$STUB_BIN/nmcli" <<'SH'
#!/bin/bash
set -euo pipefail

if [[ $* == "-t --escape yes -f UUID,NAME connection show" ]]; then
  printf '%b' "${NM_CONNECTIONS:-}"
  exit "${NM_LIST_STATUS:-0}"
fi
printf 'nmcli %s\n' "$*" >>"$CALL_LOG"
SH

cat >"$STUB_BIN/secret-tool" <<'SH'
#!/bin/bash
set -euo pipefail

action=${1:-}
shift || true
printf 'secret-tool %s %s\n' "$action" "$*" >>"$CALL_LOG"
case "$action" in
store)
  IFS= read -r _ || true
  [[ ${SECRET_TOOL_MODE:-ok} != "locked" ]]
  ;;
search)
  printf 'SEARCH-SECRET-MUST-NOT-LEAK\n'
  [[ ${SECRET_MATCHES:-0} == "1" ]]
  ;;
clear)
  [[ ${SECRET_TOOL_MODE:-ok} != "clear-failure" ]]
  ;;
*) exit 2 ;;
esac
SH

cat >"$STUB_BIN/gum" <<'SH'
#!/bin/bash
printf 'gum %s\n' "$*" >>"$CALL_LOG"
case "${GUM_CONFIRM:-no}" in
yes) exit 0 ;;
first-only)
  (( $(grep -c '^gum ' "$CALL_LOG") == 1 ))
  ;;
*) exit 1 ;;
esac
SH

chmod +x "$STUB_BIN"/*

test_path="$STUB_BIN:$ROOT/bin:/usr/bin:/bin"

new_home() {
  local name=$1 home="$TEST_TMP/$1"

  mkdir -p "$home/config" "$home/cache" "$home/data" "$home/state"
  printf '%s\n' "$home"
}

run_install() {
  local home=$1

  HOME="$home" XDG_CONFIG_HOME="$home/config" XDG_CACHE_HOME="$home/cache" \
    XDG_DATA_HOME="$home/data" XDG_STATE_HOME="$home/state" \
    PATH="$test_path" CALL_LOG="$CALL_LOG" PREINSTALLED_PACKAGES="${PREINSTALLED_PACKAGES:-}" \
    PROTON_HELP_MODE="${PROTON_HELP_MODE:-valid}" SYSTEMCTL_MODE="${SYSTEMCTL_MODE:-ok}" "$INSTALL"
}

run_remove() {
  local home=$1
  shift

  HOME="$home" XDG_CONFIG_HOME="$home/config" XDG_CACHE_HOME="$home/cache" \
    XDG_DATA_HOME="$home/data" XDG_STATE_HOME="$home/state" \
    PATH="$test_path" CALL_LOG="$CALL_LOG" PROTON_HELP_MODE="${PROTON_HELP_MODE:-valid}" \
    NM_CONNECTIONS="${NM_CONNECTIONS:-}" NM_LIST_STATUS="${NM_LIST_STATUS:-0}" \
    SECRET_TOOL_MODE="${SECRET_TOOL_MODE:-ok}" SECRET_MATCHES="${SECRET_MATCHES:-0}" \
    SYSTEMCTL_MODE="${SYSTEMCTL_MODE:-ok}" GUM_CONFIRM="${GUM_CONFIRM:-no}" "$REMOVE" "$@"
}

run_remove_interactive() {
  local home=$1 command
  shift

  printf -v command ' %q' "$REMOVE" "$@"
  HOME="$home" XDG_CONFIG_HOME="$home/config" XDG_CACHE_HOME="$home/cache" \
    XDG_DATA_HOME="$home/data" XDG_STATE_HOME="$home/state" \
    PATH="$test_path" CALL_LOG="$CALL_LOG" PROTON_HELP_MODE="${PROTON_HELP_MODE:-valid}" \
    NM_CONNECTIONS="${NM_CONNECTIONS:-}" NM_LIST_STATUS="${NM_LIST_STATUS:-0}" \
    SECRET_TOOL_MODE="${SECRET_TOOL_MODE:-ok}" SECRET_MATCHES="${SECRET_MATCHES:-0}" \
    SYSTEMCTL_MODE="${SYSTEMCTL_MODE:-ok}" GUM_CONFIRM="${GUM_CONFIRM:-no}" \
    script --quiet --return --command "${command:1}" /dev/null
}

is_installed() {
  local home=$1

  HOME="$home" XDG_STATE_HOME="$home/state" PATH="$test_path" "$INSTALLED"
}

manifest_for() {
  printf '%s\n' "$1/state/omarchy/proton-suite/manifest"
}

reset_modes() {
  PREINSTALLED_PACKAGES=
  PROTON_HELP_MODE=valid
  NM_CONNECTIONS=
  NM_LIST_STATUS=0
  SECRET_TOOL_MODE=ok
  SECRET_MATCHES=0
  SYSTEMCTL_MODE=ok
  GUM_CONFIRM=no
  : >"$CALL_LOG"
}

write_legacy_install() {
  local home=$1 unit launcher manifest unit_hash launcher_hash

  unit="$home/config/systemd/user/proton-cli-bridge.service"
  launcher="$home/data/applications/omarchy-proton-bridge.desktop"
  manifest=$(manifest_for "$home")
  mkdir -p "$(dirname "$unit")" "$(dirname "$launcher")" "$(dirname "$manifest")"
  printf '[Service]\nExecStart=/usr/bin/protonmail-bridge-core --noninteractive\n' >"$unit"
  printf '[Desktop Entry]\nExec=omarchy-launch-proton-bridge\n' >"$launcher"
  unit_hash=$(sha256sum "$unit" | cut -d' ' -f1)
  launcher_hash=$(sha256sum "$launcher" | cut -d' ' -f1)
  {
    printf 'version\t1\n'
    printf 'status\tinstalled\n'
    printf 'artifact\tbridge-unit\t%s\n' "$unit_hash"
    printf 'artifact\tbridge-launcher\t%s\n' "$launcher_hash"
    printf 'package\tproton-cli-bin\n'
    printf 'package\tproton-vpn-cli\n'
    printf 'package\tprotonmail-bridge\n'
  } >"$manifest"
}

reset_modes
home=$(new_home install)
run_install "$home" >/dev/null
manifest=$(manifest_for "$home")
[[ -f $home/data/applications/omarchy-proton-mail.desktop &&
  -f $home/data/applications/omarchy-proton-calendar.desktop &&
  -f $home/data/applications/omarchy-proton-pass.desktop &&
  -f $home/data/applications/omarchy-proton-drive.desktop &&
  -f $home/data/applications/omarchy-proton-vpn.desktop ]] || fail "Proton Suite install creates its web and VPN launchers"
[[ ! -e $home/config/systemd/user/proton-cli-bridge.service ]] || fail "install does not duplicate the packaged Bridge user unit"
[[ ! -e $home/data/applications/omarchy-proton-bridge.desktop ]] || fail "install does not duplicate the packaged Bridge desktop launcher"
grep -Fx 'Exec=omarchy-launch-proton-vpn' "$home/data/applications/omarchy-proton-vpn.desktop" >/dev/null ||
  fail "VPN launcher uses the unified Proton VPN helper"
grep -Fx 'pkg-add proton-cli-bin proton-vpn-cli protonmail-bridge' "$CALL_LOG" >/dev/null ||
  fail "install leaves shared keyring libraries to package dependencies"
grep -F $'status\tinstalled' "$manifest" >/dev/null || fail "successful install finalizes its ownership manifest"
grep -F $'package\tproton-cli-bin' "$manifest" >/dev/null || fail "install records newly installed proton-cli"
grep -F $'package\tproton-vpn-cli' "$manifest" >/dev/null || fail "install records newly installed Proton VPN"
grep -F $'package\tprotonmail-bridge' "$manifest" >/dev/null || fail "install records newly installed Proton Mail Bridge"
if grep -Eq $'package\t(gnome-keyring|libsecret)' "$manifest"; then
  fail "install never claims shared keyring packages"
fi
if grep -F 'systemctl ' "$CALL_LOG" >/dev/null; then
  fail "Proton Suite install leaves the packaged Bridge service disabled"
fi
is_installed "$home" || fail "installed service check accepts a finalized managed suite"
pass "Proton Suite install relies on packaged Bridge integration without starting it"

PREINSTALLED_PACKAGES='proton-cli-bin proton-vpn-cli protonmail-bridge gnome-keyring libsecret'
run_install "$home" >/dev/null
if [[ -n $(sort "$manifest" | uniq -d) ]]; then
  fail "idempotent install keeps one ownership record per item" "$(sort "$manifest" | uniq -d)"
fi
(( $(grep -c -F $'package\tproton-cli-bin' "$manifest") == 1 )) || fail "idempotent install keeps original proton-cli ownership"
(( $(grep -c -F $'artifact\tmail-launcher\t' "$manifest") == 1 )) || fail "idempotent install keeps one Mail launcher record"
if grep -Eq $'artifact\tbridge-(unit|launcher)\t' "$manifest"; then
  fail "idempotent install never claims packaged Bridge artifacts"
fi
is_installed "$home" || fail "idempotent install remains finalized"
pass "Proton Suite install is idempotent without expanding package ownership"

reset_modes
home=$(new_home legacy-upgrade)
write_legacy_install "$home"
is_installed "$home" || fail "installed service check recognizes the first Proton Suite manifest format"
PREINSTALLED_PACKAGES='proton-cli-bin proton-vpn-cli protonmail-bridge'
run_install "$home" >/dev/null
manifest=$(manifest_for "$home")
[[ ! -e $home/config/systemd/user/proton-cli-bridge.service ]] || fail "upgrade removes its unmodified legacy Bridge unit"
[[ ! -e $home/data/applications/omarchy-proton-bridge.desktop ]] || fail "upgrade removes its unmodified legacy Bridge launcher"
if grep -Eq $'artifact\tbridge-(unit|launcher)\t' "$manifest"; then
  fail "upgrade drops legacy Bridge artifact ownership records"
fi
grep -Fx 'systemctl --user disable --now proton-cli-bridge.service' "$CALL_LOG" >/dev/null ||
  fail "upgrade stops and disables its legacy Bridge unit"
grep -Fx 'systemctl --user daemon-reload' "$CALL_LOG" >/dev/null ||
  fail "upgrade reloads the user manager after removing its legacy unit"
is_installed "$home" || fail "upgraded Proton Suite manifest remains installed"
pass "Proton Suite install migrates its first manifest and Bridge artifacts"

reset_modes
home=$(new_home modified-legacy-upgrade)
write_legacy_install "$home"
printf '# user customization\n' >>"$home/config/systemd/user/proton-cli-bridge.service"
PREINSTALLED_PACKAGES='proton-cli-bin proton-vpn-cli protonmail-bridge'
run_install "$home" >"$TEST_TMP/modified-legacy-upgrade.out" 2>&1
[[ -f $home/config/systemd/user/proton-cli-bridge.service ]] || fail "upgrade preserves a modified legacy Bridge unit"
grep -F "Keeping modified legacy Proton Suite artifact: $home/config/systemd/user/proton-cli-bridge.service" "$TEST_TMP/modified-legacy-upgrade.out" >/dev/null ||
  fail "upgrade reports a preserved modified legacy artifact"
if grep -Eq $'artifact\tbridge-(unit|launcher)\t' "$(manifest_for "$home")"; then
  fail "upgrade relinquishes ownership of preserved legacy artifacts"
fi
grep -Fx 'systemctl --user disable --now proton-cli-bridge.service' "$CALL_LOG" >/dev/null ||
  fail "upgrade stops a modified legacy Bridge unit before relinquishing it"
pass "Proton Suite upgrade preserves modified legacy artifacts"

home="$TEST_TMP/install"
manifest=$(manifest_for "$home")
reset_modes
if run_remove "$home" >"$TEST_TMP/cancelled-remove.out" 2>&1; then
  fail "noninteractive removal requires --yes"
fi
[[ -f $home/data/applications/omarchy-proton-mail.desktop && -f $manifest ]] ||
  fail "noninteractive removal preserves managed files and state"
grep -F 'Run it in an interactive terminal or pass --yes.' "$TEST_TMP/cancelled-remove.out" >/dev/null ||
  fail "noninteractive removal gives corrective --yes guidance"
[[ ! -s $CALL_LOG ]] || fail "noninteractive removal fails before prompting or mutating external state"
pass "noninteractive Proton Suite removal never prompts"

if run_remove_interactive "$home" >"$TEST_TMP/cancelled-interactive-remove.out" 2>&1; then
  fail "interactive normal removal requires confirmation"
fi
[[ -f $home/data/applications/omarchy-proton-mail.desktop && -f $manifest ]] ||
  fail "cancelled interactive removal preserves managed files and state"
grep -F 'gum confirm --default=false Remove Omarchy-managed Proton Suite packages and disconnect Proton VPN?' "$CALL_LOG" >/dev/null ||
  fail "normal removal asks a default-No network and package confirmation"
if grep -Ev '^gum ' "$CALL_LOG" >/dev/null; then
  fail "cancelled normal removal changes no external state beyond confirmation"
fi
pass "normal Proton Suite removal is conservatively confirmed"

mkdir -p "$home/config/proton-cli" "$home/cache/proton-cli" "$home/config/protonmail/bridge-v3"
touch "$home/config/proton-cli/session" "$home/cache/proton-cli/cache" "$home/config/protonmail/bridge-v3/vault.enc"
reset_modes
NM_CONNECTIONS=$'11111111-1111-1111-1111-111111111111:pvpn-killswitch\n22222222-2222-2222-2222-222222222222:home\n'
run_remove "$home" --yes >/dev/null
[[ ! -e $home/data/applications/omarchy-proton-mail.desktop ]] || fail "normal removal deletes its launchers"
[[ -f $home/config/proton-cli/session && -f $home/cache/proton-cli/cache && -f $home/config/protonmail/bridge-v3/vault.enc ]] ||
  fail "normal removal preserves Proton accounts, sessions, and caches"
grep -Fx 'pkg-drop proton-cli-bin proton-vpn-cli protonmail-bridge' "$CALL_LOG" >/dev/null ||
  fail "normal removal drops only proton packages installed by the integration"
grep -Fx 'proton-disconnect' "$CALL_LOG" >/dev/null || fail "normal removal disconnects through the unified Proton CLI"
grep -Fx 'systemctl --user disable --now protonmail-bridge.service' "$CALL_LOG" >/dev/null ||
  fail "normal removal stops the packaged Bridge service before removing its package"
grep -Fx 'nmcli connection delete uuid 11111111-1111-1111-1111-111111111111' "$CALL_LOG" >/dev/null ||
  fail "normal removal deletes a validated pvpn NetworkManager connection by UUID"
if grep -F '22222222-2222-2222-2222-222222222222' "$CALL_LOG" >/dev/null; then
  fail "normal removal leaves unrelated NetworkManager connections alone"
fi
if grep -F 'secret-tool ' "$CALL_LOG" >/dev/null; then
  fail "normal removal leaves every keyring entry alone"
fi
if is_installed "$home"; then
  fail "installed service check rejects a removed suite"
fi
pass "normal Proton Suite removal preserves data and targets only pvpn connections"

reset_modes
home=$(new_home preinstalled-package)
PREINSTALLED_PACKAGES='protonmail-bridge gnome-keyring libsecret'
run_install "$home" >/dev/null
if grep -F $'package\tprotonmail-bridge' "$(manifest_for "$home")" >/dev/null; then
  fail "install does not claim a pre-existing Proton Mail Bridge package"
fi
: >"$CALL_LOG"
run_remove "$home" --yes >/dev/null
grep -Fx 'pkg-drop proton-cli-bin proton-vpn-cli' "$CALL_LOG" >/dev/null ||
  fail "removal preserves proton packages that predated the integration"
if grep -F 'protonmail-bridge.service' "$CALL_LOG" >/dev/null; then
  fail "removal leaves a pre-existing Bridge package and service alone"
fi
pass "Proton Suite package ownership survives install and removal"

reset_modes
home=$(new_home legacy-removal)
write_legacy_install "$home"
run_remove "$home" --yes >/dev/null
[[ ! -e $home/config/systemd/user/proton-cli-bridge.service ]] || fail "removal deletes its unmodified legacy Bridge unit"
[[ ! -e $home/data/applications/omarchy-proton-bridge.desktop ]] || fail "removal deletes its unmodified legacy Bridge launcher"
[[ ! -e $(manifest_for "$home") ]] || fail "removal deletes the first Proton Suite ownership manifest"
grep -Fx 'systemctl --user disable --now proton-cli-bridge.service' "$CALL_LOG" >/dev/null ||
  fail "removal stops its legacy Bridge service"
grep -Fx 'systemctl --user disable --now protonmail-bridge.service' "$CALL_LOG" >/dev/null ||
  fail "removal also stops the packaged service owned by the first manifest"
grep -Fx 'systemctl --user daemon-reload' "$CALL_LOG" >/dev/null ||
  fail "removal reloads the user manager after deleting its legacy unit"
pass "Proton Suite removal accepts and cleans its first manifest format"

reset_modes
home=$(new_home preinstalled-vpn)
PREINSTALLED_PACKAGES='proton-vpn-cli'
run_install "$home" >/dev/null
if grep -F $'package\tproton-vpn-cli' "$(manifest_for "$home")" >/dev/null; then
  fail "install does not claim a pre-existing Proton VPN package"
fi
: >"$CALL_LOG"
NM_LIST_STATUS=7
NM_CONNECTIONS=$'44444444-4444-4444-4444-444444444444:pvpn-killswitch\n'
run_remove "$home" --yes >/dev/null
grep -Fx 'pkg-drop proton-cli-bin protonmail-bridge' "$CALL_LOG" >/dev/null ||
  fail "removal preserves a Proton VPN package that predated the integration"
if grep -Eq '^proton-disconnect$|^nmcli ' "$CALL_LOG"; then
  fail "removal leaves pre-existing VPN connections and NetworkManager profiles alone"
fi
pass "Proton Suite removal preserves pre-existing VPN runtime state"

reset_modes
home=$(new_home preexisting-launcher)
mkdir -p "$home/data/applications"
printf 'user launcher\n' >"$home/data/applications/omarchy-proton-mail.desktop"
PREINSTALLED_PACKAGES='proton-cli-bin proton-vpn-cli protonmail-bridge'
run_install "$home" >/dev/null
[[ $(cat "$home/data/applications/omarchy-proton-mail.desktop") == "user launcher" ]] ||
  fail "install keeps a pre-existing launcher byte-for-byte"
if grep -F $'artifact\tmail-launcher\t' "$(manifest_for "$home")" >/dev/null; then
  fail "install does not claim pre-existing launchers"
fi
pass "Proton Suite install never overwrites or claims pre-existing launchers"

reset_modes
home=$(new_home old-cli)
PROTON_HELP_MODE=root
if run_install "$home" >"$TEST_TMP/old-cli.out" 2>&1; then
  fail "install rejects root-help fallback from an old proton-cli"
fi
grep -F 'provides both VPN and Bridge command trees' "$TEST_TMP/old-cli.out" >/dev/null ||
  fail "old CLI rejection gives corrective upgrade guidance"
[[ ! -e $home/data/applications/omarchy-proton-mail.desktop ]] || fail "old CLI rejection happens before artifact install"
if is_installed "$home"; then
  fail "incomplete old-CLI install is not reported as installed"
fi
grep -F $'status\tinstalling' "$(manifest_for "$home")" >/dev/null ||
  fail "failed capability check leaves recoverable package provenance"
pass "exact leaf help markers reject old proton-cli false positives"

PROTON_HELP_MODE=valid
PREINSTALLED_PACKAGES='proton-cli-bin proton-vpn-cli protonmail-bridge gnome-keyring libsecret'
run_install "$home" >/dev/null
manifest=$(manifest_for "$home")
is_installed "$home" || fail "valid capabilities complete a prior interrupted install"
if [[ -n $(sort "$manifest" | uniq -d) ]]; then
  fail "resumed install keeps one ownership record per item" "$(sort "$manifest" | uniq -d)"
fi
(( $(grep -c -F $'package\tproton-cli-bin' "$manifest") == 1 )) || fail "resumed install keeps original package ownership"
pass "Proton Suite install recovers a prior installing state"

reset_modes
home=$(new_home modified)
PREINSTALLED_PACKAGES='proton-cli-bin proton-vpn-cli protonmail-bridge'
run_install "$home" >/dev/null
printf '\nuser customization\n' >>"$home/data/applications/omarchy-proton-mail.desktop"
: >"$CALL_LOG"
run_remove "$home" --yes >"$TEST_TMP/modified-remove.out" 2>&1
[[ -f $home/data/applications/omarchy-proton-mail.desktop ]] || fail "normal removal keeps a modified managed launcher"
grep -F "Keeping modified Proton Suite artifact: $home/data/applications/omarchy-proton-mail.desktop" "$TEST_TMP/modified-remove.out" >/dev/null ||
  fail "normal removal reports a preserved modified launcher"
if grep -F 'protonmail-bridge.service' "$CALL_LOG" >/dev/null; then
  fail "normal removal leaves a pre-existing Bridge service alone"
fi
pass "Proton Suite removal preserves modified managed launchers"

reset_modes
home=$(new_home bridge-stop-failure)
run_install "$home" >/dev/null
mkdir -p "$home/config/proton-cli"
touch "$home/config/proton-cli/session"
: >"$CALL_LOG"
SYSTEMCTL_MODE=fail-packaged
SECRET_MATCHES=1
if run_remove "$home" --purge --yes >"$TEST_TMP/bridge-stop-failure.out" 2>&1; then
  fail "purge aborts when the packaged Bridge service cannot be stopped"
fi
grep -F 'Could not stop the packaged Proton Mail Bridge user service' "$TEST_TMP/bridge-stop-failure.out" >/dev/null ||
  fail "Bridge stop failure explains why removal was refused"
[[ -f $home/config/proton-cli/session && -f $home/data/applications/omarchy-proton-mail.desktop && -f $(manifest_for "$home") ]] ||
  fail "Bridge stop failure preserves Proton data, launchers, and ownership state"
if grep -Eq '^pkg-drop |^proton-disconnect$|^nmcli connection (down|delete)|^secret-tool clear -- (application proton-cli|label Proton Mail Bridge Credentials|service Proton)' "$CALL_LOG"; then
  fail "Bridge stop failure precedes package, credential, and network removal"
fi
pass "Proton Suite removal fails closed when Bridge cannot stop"

: >"$CALL_LOG"
SYSTEMCTL_MODE=inactive-packaged
run_remove "$home" --yes >/dev/null
grep -Fx 'systemctl --user show protonmail-bridge.service --no-pager --property=LoadState,ActiveState' "$CALL_LOG" >/dev/null ||
  fail "removal verifies service state after a failed disable command"
grep -Fx 'pkg-drop proton-cli-bin proton-vpn-cli protonmail-bridge' "$CALL_LOG" >/dev/null ||
  fail "removal can continue after proving the packaged Bridge service is inactive"
pass "Proton Suite removal tolerates only a demonstrably inactive Bridge service"

reset_modes
home=$(new_home invalid-manifest)
mkdir -p "$home/state/omarchy/proton-suite" "$home/config/proton-cli"
touch "$home/config/proton-cli/keep"
cat >"$(manifest_for "$home")" <<'EOF'
version	1
status	installed
artifact	../../escape	0000000000000000000000000000000000000000000000000000000000000000
EOF
if run_remove "$home" >"$TEST_TMP/invalid-manifest.out" 2>&1; then
  fail "removal rejects a manifest entry outside its allowlist"
fi
[[ -f $home/config/proton-cli/keep && ! -s $CALL_LOG ]] || fail "invalid manifest fails before any removal mutation"
pass "Proton Suite removal validates the full ownership manifest before acting"

reset_modes
home=$(new_home cancelled-purge)
PREINSTALLED_PACKAGES='proton-cli-bin proton-vpn-cli protonmail-bridge'
run_install "$home" >/dev/null
mkdir -p "$home/config/proton-cli"
touch "$home/config/proton-cli/session"
: >"$CALL_LOG"
GUM_CONFIRM=first-only
if run_remove_interactive "$home" --purge >"$TEST_TMP/cancelled-purge.out" 2>&1; then
  fail "purge requires a second separate default-No confirmation"
fi
[[ -f $home/config/proton-cli/session && -f $(manifest_for "$home") ]] || fail "cancelled purge changes no disk state"
grep -F 'gum confirm --default=false Remove Omarchy-managed Proton Suite packages and disconnect Proton VPN?' "$CALL_LOG" >/dev/null ||
  fail "purge first confirms normal network and package removal"
grep -F 'gum confirm --default=false Purge every proton-cli session' "$CALL_LOG" >/dev/null ||
  fail "purge uses a second default-No data and keyring confirmation"
if grep -Ev '^gum ' "$CALL_LOG" >/dev/null; then
  fail "cancelled purge changes no external state beyond confirmation"
fi
pass "Proton Suite purge requires two distinct confirmations"

reset_modes
home=$(new_home pass-keychain)
PREINSTALLED_PACKAGES='proton-cli-bin proton-vpn-cli protonmail-bridge'
run_install "$home" >/dev/null
mkdir -p "$home/config/protonmail/bridge-v3"
printf '{"Helper":"pass-app"}\n' >"$home/config/protonmail/bridge-v3/keychain.json"
touch "$home/config/protonmail/bridge-v3/vault.enc"
: >"$CALL_LOG"
if run_remove "$home" --purge --yes >"$TEST_TMP/pass-keychain.out" 2>&1; then
  fail "purge fails closed for Bridge pass-app storage"
fi
grep -F 'remove its Bridge vault entry manually' "$TEST_TMP/pass-keychain.out" >/dev/null ||
  fail "pass-app purge refusal gives corrective guidance"
[[ -f $home/config/protonmail/bridge-v3/vault.enc && -f $(manifest_for "$home") ]] ||
  fail "pass-app refusal happens before disk deletion"
[[ ! -s $CALL_LOG ]] || fail "pass-app refusal happens before external mutation"
pass "Proton Suite purge refuses an unhandled Bridge pass keychain"

reset_modes
home=$(new_home locked-purge)
PREINSTALLED_PACKAGES='proton-cli-bin proton-vpn-cli protonmail-bridge'
run_install "$home" >/dev/null
mkdir -p "$home/config/proton-cli"
touch "$home/config/proton-cli/session"
: >"$CALL_LOG"
SECRET_TOOL_MODE=locked
if run_remove "$home" --purge --yes >"$TEST_TMP/locked-purge.out" 2>&1; then
  fail "purge fails when Secret Service cannot unlock"
fi
[[ -f $home/config/proton-cli/session && -f $(manifest_for "$home") ]] ||
  fail "locked keyring refusal happens before disk deletion"
if grep -E '^(nmcli|systemctl|pkg-drop)' "$CALL_LOG" >/dev/null; then
  fail "locked keyring refusal happens before service, network, or package mutation"
fi
pass "Proton Suite purge preflights a writable unlocked keyring"

reset_modes
home=$(new_home nm-preflight)
PREINSTALLED_PACKAGES='proton-cli-bin proton-vpn-cli protonmail-bridge'
run_install "$home" >/dev/null
mkdir -p "$home/config/proton-cli"
touch "$home/config/proton-cli/session"
: >"$CALL_LOG"
SECRET_MATCHES=1
NM_LIST_STATUS=7
if run_remove "$home" --purge --yes >"$TEST_TMP/nm-preflight.out" 2>&1; then
  fail "purge rejects an unreadable NetworkManager connection set"
fi
[[ -f $home/config/proton-cli/session && -f $(manifest_for "$home") ]] ||
  fail "NetworkManager preflight failure happens before disk deletion"
if grep -E '^secret-tool clear .*proton-cli|^secret-tool clear .*Proton Mail Bridge|^secret-tool clear .*service Proton' "$CALL_LOG" >/dev/null; then
  fail "NetworkManager preflight failure happens before credential deletion"
fi
pass "Proton Suite purge captures safe VPN targets before clearing credentials"

reset_modes
home=$(new_home symlink-purge)
PREINSTALLED_PACKAGES='proton-cli-bin proton-vpn-cli protonmail-bridge'
run_install "$home" >/dev/null
outside="$TEST_TMP/outside-proton-data"
mkdir -p "$outside/bridge-v3"
touch "$outside/bridge-v3/keep"
ln -s "$outside" "$home/config/protonmail"
: >"$CALL_LOG"
if run_remove "$home" --purge --yes >"$TEST_TMP/symlink-purge.out" 2>&1; then
  fail "purge rejects an intermediate symlink outside its canonical root"
fi
[[ -f $outside/bridge-v3/keep && -f $(manifest_for "$home") ]] ||
  fail "symlink escape refusal preserves external and managed disk state"
grep -F "Refusing unsafe Proton purge target: $home/config/protonmail/bridge-v3" "$TEST_TMP/symlink-purge.out" >/dev/null ||
  fail "symlink escape refusal names the unsafe target"
[[ ! -s $CALL_LOG ]] || fail "symlink escape is rejected before external mutation"
pass "Proton Suite purge cannot escape through an intermediate symlink"

reset_modes
home=$(new_home successful-purge)
PREINSTALLED_PACKAGES='proton-cli-bin proton-vpn-cli protonmail-bridge'
run_install "$home" >/dev/null
for path in \
  "$home/config/proton-cli" \
  "$home/cache/proton-cli" \
  "$home/config/protonmail/bridge-v3" \
  "$home/cache/protonmail/bridge-v3" \
  "$home/data/protonmail/bridge-v3" \
  "$home/config/Proton/VPN" \
  "$home/cache/Proton/VPN"; do
  mkdir -p "$path"
  touch "$path/sentinel"
done
printf '{"Helper":"secret-service-dbus"}\n' >"$home/config/protonmail/bridge-v3/keychain.json"
: >"$CALL_LOG"
SECRET_MATCHES=1
NM_CONNECTIONS=$'33333333-3333-3333-3333-333333333333:pvpn-ipv6leak-protection\n'
output=$(run_remove "$home" --purge --yes 2>&1)
if [[ $output == *"SEARCH-SECRET-MUST-NOT-LEAK"* ]]; then
  fail "purge never exposes Secret Service search output"
fi
for path in \
  "$home/config/proton-cli" \
  "$home/cache/proton-cli" \
  "$home/config/protonmail/bridge-v3" \
  "$home/cache/protonmail/bridge-v3" \
  "$home/data/protonmail/bridge-v3" \
  "$home/config/Proton/VPN" \
  "$home/cache/Proton/VPN"; do
  [[ ! -e $path ]] || fail "purge removes only its exact Proton data roots: $path"
done
grep -F 'secret-tool clear -- application proton-cli credential bridge-mail' "$CALL_LOG" >/dev/null ||
  fail "purge clears all profile-scoped proton-cli Bridge credentials"
grep -F "secret-tool clear -- label Proton Mail Bridge Credentials server protonmail/bridge-v3/users/bridge-vault-key username bridge-vault-key" "$CALL_LOG" >/dev/null ||
  fail "purge clears the exact official Bridge vault credential"
grep -F 'secret-tool clear -- service Proton' "$CALL_LOG" >/dev/null ||
  fail "purge intentionally clears the complete official Proton SSO service scope"
[[ ! -e $(manifest_for "$home") ]] || fail "successful purge removes the ownership manifest"
pass "Proton Suite purge removes exact data roots and all known keyring scopes"

if HOME="$TEST_TMP/root-home" XDG_CONFIG_HOME=/ XDG_CACHE_HOME="$TEST_TMP/cache-root" \
  XDG_DATA_HOME="$TEST_TMP/data-root" XDG_STATE_HOME="$TEST_TMP/state-root" PATH="$test_path" \
  CALL_LOG="$CALL_LOG" "$REMOVE" --purge --yes >"$TEST_TMP/unsafe-root.out" 2>&1; then
  fail "purge rejects a root XDG target"
fi
grep -F 'Refusing unsafe Proton data root: /' "$TEST_TMP/unsafe-root.out" >/dev/null ||
  fail "unsafe XDG root refusal is explicit"
pass "Proton Suite purge canonicalizes and validates every destructive root"
