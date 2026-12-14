#!/usr/bin/env bash
# Checks that scpm (bash) and ssh.ps1 (PowerShell) agree on the shared formats:
# the ~/.ssh/config export and the import from an OpenSSH config. The files in
# tests/expected are the agreed output; both versions must produce them.
# ssh.ps1 is checked too when PowerShell 7 (pwsh) is installed.
#   bash tests/run.sh
cd "$(dirname "$0")/.." || exit 1
REPO="$PWD"
FAILS=0
pass() { printf '  ok    %s\n' "$1"; }
fail() { printf '  FAIL  %s\n' "$1"; FAILS=$((FAILS + 1)); }
check() {   # name expected-file actual-text
    if diff -u "$2" <(printf '%s\n' "$3") > /tmp/scpm-test-diff.$$; then pass "$1"; else fail "$1"; sed 's/^/        /' /tmp/scpm-test-diff.$$; fi
    rm -f /tmp/scpm-test-diff.$$
}
eq() { if [ "$2" = "$3" ]; then pass "$1"; else fail "$1"; printf '        expected: %s\n        got:      %s\n' "$2" "$3"; fi; }

# Each test runs scpm's functions in a fresh home folder.
new_home() {
    T="$(mktemp -d)"; mkdir -p "$T/.ssh"
}
in_scpm() {   # runs "$@" with scpm sourced, HOME=$T
    HOME="$T" USER=tester bash -c 'source "$1/scpm"; shift; read_config; build_entries; "$@"' _ "$REPO" "$@"
}

echo "scpm"
new_home
cp tests/fixtures/menu "$T/ssh-config-menu"
out="$(HOME="$T" USER=tester bash -c 'source "$1/scpm"; read_config; build_entries; export_section; printf "%s\n" "${SECTION[@]}" | grep -v "^# Exported "' _ "$REPO")"
check "export matches tests/expected/menu.export" tests/expected/menu.export "$out"

out="$(HOME="$T" USER=tester bash -c '
    source "$1/scpm"; read_config; build_entries
    read_ssh_config_file "$1/tests/fixtures/linux-config"; convert_ssh_config_blocks
    for ((i = 0; i < ${#I_LINE[@]}; i++)); do [ -n "${I_SEP[$i]}" ] && echo "${I_SEP[$i]}#-#-#-"; echo "${I_LINE[$i]}"; done
    echo "keys: ${KEYS_COMMENT[*]}"
    for s in "${SKIPPED[@]}"; do echo "skipped: $s"; done' _ "$REPO")"
check "import matches tests/expected/linux-config.import" tests/expected/linux-config.import "$out"

# Export, then import that export back: the same entries come back.
out="$(HOME="$T" USER=tester bash -c '
    source "$1/scpm"; read_config; build_entries
    write_export_section >/dev/null
    read_ssh_config_file "$HOME/.ssh/config"; convert_ssh_config_blocks
    for ((i = 0; i < ${#I_LINE[@]}; i++)); do [ -n "${I_SEP[$i]}" ] && echo "${I_SEP[$i]}#-#-#-"; echo "${I_LINE[$i]}"; done
    echo "keys: ${KEYS_COMMENT[*]}"' _ "$REPO")"
expected="$(sed 's/\r$//; 1s/^\xef\xbb\xbf//' tests/fixtures/menu | grep '#' | sed 's/#PORT=22$//; s/#port=99999$//; s/#jump=nowhere$//')"
expected+=$'\n'"keys: id_ecdsa_2024-04-17 2013_id_rsa"
# A plain "-----" separator comes back as nothing (it only ends a tag); an
# invalid port and a jump to a missing alias aren't exported, so they don't
# come back; Port 22 is the default. Compared sorted.
eq "export then import gives the same entries" \
   "$(printf '%s\n' "$expected" | grep -v '^-----#' | grep -v '^----- Production' | sort)" \
   "$(printf '%s\n' "$out" | grep -v '^-----' | sort)"

# Export twice: the section is replaced in place, the rest of the file kept,
# and config.bak.1 / .bak.2 are made.
new_home
cp tests/fixtures/menu "$T/ssh-config-menu"
printf 'Host other\n    HostName other.example.com\n' > "$T/.ssh/config"
in_scpm write_export_section
in_scpm write_export_section
eq "export keeps the rest of ~/.ssh/config" "1" "$(grep -c '^Host other$' "$T/.ssh/config")"
eq "export section appears once" "1" "$(grep -c '^# >>> windows-ssh' "$T/.ssh/config")"
eq "export makes rotating backups" "yes yes" "$([ -f "$T/.ssh/config.bak.1" ] && echo yes) $([ -f "$T/.ssh/config.bak.2" ] && echo yes)"
eq "export file has no BOM" "#" "$(head -c 1 "$T/.ssh/config")"
if command -v ssh >/dev/null 2>&1; then
    eq "ssh reads the export (ssh -G app-server)" "app01 2222 JumpBox" \
       "$(HOME="$T" ssh -F "$T/.ssh/config" -G app-server 2>/dev/null | awk '/^hostname /{h=$2} /^port /{p=$2} /^proxyjump /{j=$2} END{print h, p, j}')"
fi

# Writing ssh-config-menu keeps its BOM and CRLF line endings, and backs it up.
HOME="$T" bash -c 'source "$1/scpm"; read_config; build_entries; lines=("${CFG_LINES[@]}" "extra#host#user#key"); write_config "${lines[@]}"' _ "$REPO"
eq "ssh-config-menu keeps its BOM" "efbbbf" "$(head -c 3 "$T/ssh-config-menu" | od -An -tx1 | tr -d ' \n')"
eq "ssh-config-menu keeps CRLF" "$(grep -c '' "$T/ssh-config-menu")" "$(grep -c $'\r$' "$T/ssh-config-menu")"
eq "ssh-config-menu backup made" "yes" "$([ -f "$T/ssh-config-menu.bak.1" ] && echo yes)"
eq "the .ssh line means ~/.ssh" "$T/.ssh" "$(HOME="$T" bash -c 'source "$1/scpm"; read_config; echo "$SSH_DIR"' _ "$REPO")"

# scp history: shared server lines, ssh.ps1's *local* line kept, paths with
# # | % and spaces survive.
new_home
printf '%s\r\n' 'cane@mdp#/home/cane/*.log###/home/cane/bin/' '*local*#Downloads\wire#Downloads\x.txt' > "$T/ssh-config-menu.scp"
out="$(HOME="$T" bash -c '
    source "$1/scpm"
    get_scp_history cane@mdp
    echo "src=${H_SOURCE[*]} pushdest=${H_PUSHDEST[*]} dest=${#H_DEST[@]}"
    add_recent "/tmp/a #1|b%2 c" "${H_SOURCE[@]}"; H_SOURCE=("${LIST[@]}")
    H_DEST=("Downloads/" "~/x"); save_scp_history cane@mdp
    get_scp_history cane@mdp
    printf "%s\n" "${H_SOURCE[@]}"' _ "$REPO")"
eq "history reads ssh.ps1's server paths" "src=/home/cane/*.log pushdest=/home/cane/bin/ dest=0" "$(head -n1 <<< "$out")"
eq "history round-trips # | % and spaces" "/tmp/a #1|b%2 c" "$(sed -n 2p <<< "$out")"
eq "history keeps ssh.ps1's *local* line" "1" "$(grep -c '^\*local\*#Downloads' "$T/ssh-config-menu.scp")"
eq "history writes its own 4-field local line" "*unix-local*#Downloads/|~/x##" "$(grep '^\*unix-local\*' "$T/ssh-config-menu.scp" | tr -d '\r')"
eq "history keeps CRLF" "3" "$(grep -c $'\r$' "$T/ssh-config-menu.scp")"

# Paths
eq "remote path escaping" '/srv/my\ file\#1\(x\)/*.log' "$(in_scpm scp_remote_path '/srv/my file#1(x)/*.log')"
eq "local path: relative to home" "$T/a/b" "$(in_scpm resolve_local_path 'a/b/')"
eq "local path: ~" "$T/x" "$(in_scpm resolve_local_path '~/x')"
eq "local path: Downloads" "$T/Downloads/w" "$(HOME="$T" bash -c 'source "$1/scpm"; downloads_folder() { printf "%s" "$HOME/Downloads"; }; resolve_local_path Downloads/w/.' _ "$REPO")"
eq "local path: absolute" "/var/tmp" "$(in_scpm resolve_local_path '/var/tmp/')"

# First run: create ~/ssh-config-menu from ~/.ssh/config (answers on stdin)
new_home
cp tests/fixtures/linux-config "$T/.ssh/config"
printf 'i\n\ny\nx\n' | HOME="$T" USER=tester bash "$REPO/scpm" > /dev/null 2>&1
eq "first run creates ssh-config-menu" ".ssh = \"\$env:USERPROFILE\\.ssh\\\"" "$(head -n1 "$T/ssh-config-menu")"
eq "first run imports the hosts" "4" "$(grep -c '#' "$T/ssh-config-menu" | awk '{print $1 - 2}')"
eq "first run leaves ~/.ssh/config alone" "" "$(diff "$T/.ssh/config" tests/fixtures/linux-config)"

if command -v pwsh >/dev/null 2>&1; then
    echo "ssh.ps1 (pwsh, Constrained Language Mode)"
    new_home
    check "export matches tests/expected/menu.export" tests/expected/menu.export \
        "$(pwsh -NoProfile -File tests/ps-harness.ps1 ssh.ps1 export tests/fixtures/menu "$T")"
    check "import matches tests/expected/linux-config.import" tests/expected/linux-config.import \
        "$(pwsh -NoProfile -File tests/ps-harness.ps1 ssh.ps1 import tests/fixtures/linux-config "$T")"
else
    echo "ssh.ps1: skipped (pwsh isn't installed)"
fi

echo
if [ $FAILS -eq 0 ]; then echo "All tests passed."; else echo "$FAILS test(s) failed."; exit 1; fi
