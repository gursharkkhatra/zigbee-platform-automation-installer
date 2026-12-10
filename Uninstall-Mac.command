#!/bin/bash
# Removes the Zigbee platform interop tests from this Mac: everything
# Install-Mac.command and the installer window put here. Double-click it in
# Finder (the first time, macOS may ask you to right-click it and choose
# Open).
#
# Always removed, after you confirm: the tests' folder (with its Python
# environment and zigbee_test_config.json, which holds the Home Assistant
# password), this Mac's deploy key, its entry in ~/.ssh/config, the
# "Zigbee Tests" desktop shortcut and the sniffer plugin copied into
# Wireshark. Then it asks about each shared tool the installer may have
# added (python.org's Python, Apple's developer tools, Wireshark, LibreOffice): other
# programs can use those, so the answer defaults to no. Python is offered
# only if the installer installed it (it records the version in
# ~/.config/zigbee-tests/installed_python); any other Python stays.
#
# Kept, moved to your home folder: your own lab inventory
# (lab_inventory.xlsx) always, and your test results unless you say
# to delete them.
#
#   --dry-run   list what would be removed; change nothing
#
# The tests' folder is the one the installer recorded in
# ~/.config/zigbee-tests/install_location (else ~/lab-tools/platform_test_automation),
# and it is only removed if it really is the tests (a Git copy with run_test.py).
# ZIGBEE_INSTALL_DIR and ZIGBEE_SSH_DIR are honoured, as in the installer;
# ZIGBEE_PY_FRAMEWORKS (where python.org Pythons are) only for testing.

set -u
say() { printf '%s\n' "$*"; }
detached() {
    # Runs "$@" in the background, detached from this Terminal window (its
    # own session, no terminal), so the window can close without asking
    # whether to stop it, and closing it doesn't stop it.
    # It forks first: setsid() refuses a process-group leader, and one left in
    # the window made Terminal ask "terminate running processes?" (2026-12-09).
    if [ -x /usr/bin/perl ]; then
        /usr/bin/perl -MPOSIX -e 'fork and exit; POSIX::setsid(); exec @ARGV or exit 1' "$@" </dev/null >/dev/null 2>&1 &
    else  # still runs; the window may then ask before closing
        nohup "$@" </dev/null >/dev/null 2>&1 &
    fi
}
# This Terminal window's id, read now while it's the front window, so it
# can be closed at the end. Terminal's "tty of selected tab" failed to
# compile on a Mac (-2740, 2026-12-03); "id of front window" works.
THIS_WINDOW=""
if [ "${TERM_PROGRAM:-}" = "Apple_Terminal" ]; then
    THIS_WINDOW=$(/usr/bin/osascript -e 'tell application "Terminal" to get id of front window' 2>/dev/null)
    case "$THIS_WINDOW" in ''|*[!0-9]*) THIS_WINDOW="" ;; esac
fi
close_this_window() {
    # Terminal keeps a finished script's window open ("[Process completed]").
    # This asks it to close this window (by the id read above, so no other
    # window is touched) a moment after the script has exited. The first
    # time, macOS may ask to let Terminal control Terminal; if that's
    # refused, or anything else fails, the window just stays open.
    [ -n "$THIS_WINDOW" ] || return 0
    detached /usr/bin/osascript -e 'delay 1' \
        -e "tell application \"Terminal\" to close (every window whose id is $THIS_WINDOW)"
}
finish() {
    [ -t 0 ] && read -rp "Press Enter to close this window. " _
    say "If this window doesn't close by itself, you can close it now."
    close_this_window
    exit "$1"
}
DRY_RUN=0
[ "${1:-}" = "--dry-run" ] && DRY_RUN=1

LOCATION_FILE="$HOME/.config/zigbee-tests/install_location"
remembered=""
[ -f "$LOCATION_FILE" ] && remembered=$(head -n 1 "$LOCATION_FILE" | tr -d '
')
INSTALL_DIR="${ZIGBEE_INSTALL_DIR:-${remembered:-$HOME/lab-tools/platform_test_automation}}"
SSH_DIR="${ZIGBEE_SSH_DIR:-$HOME/.ssh}"
KEY="$SSH_DIR/zigbee_tests_deploy"
SSH_CONFIG="$SSH_DIR/config"
ALIAS="github-zigbee-tests"
SHORTCUT="$HOME/Desktop/Zigbee Tests.command"
EXTCAP="$HOME/.local/lib/wireshark/extcap/nrf802154_sniffer.py"

as_admin() {
    # The Mac's own password dialog. $1 is a script file, run with bash.
    /usr/bin/osascript -e "do shell script \"/bin/bash '$1'\" with administrator privileges"
}
ask() {  # ask "question" -> 0 for y/yes
    local answer
    read -rp "$1 [y/N]: " answer
    answer="${answer%$'\r'}"  # a Windows line ending, if piped from there
    case "$answer" in [Yy]|[Yy][Ee][Ss]) return 0 ;; *) return 1 ;; esac
}
has_alias() { [ -f "$SSH_CONFIG" ] && grep -Eq "^[[:space:]]*Host[[:space:]]+$ALIAS[[:space:]]*$" "$SSH_CONFIG"; }

# The tests' repo owner's address, from a file in the (private) tests' repo,
# read before the folder goes: the uninstaller offers to email them the key
# to delete (tester, 2026-12-09). Asked for if it isn't there.
OWNER_FILE="repo_owner_email.txt"
urlencode() {
    local s="$1" out="" c i
    for ((i = 0; i < ${#s}; i++)); do
        c=${s:i:1}
        case "$c" in [a-zA-Z0-9.~_-]) out+="$c" ;; *) out+=$(printf '%%%02X' "'$c") ;; esac
    done
    printf '%s' "$out"
}
email_owner() {  # email_owner OPENER: the email to the owner, asking them to delete this PC's key
    # Opened in the mail app, or shown here to copy into any mail app or
    # message (tester, 2026-12-09: not everyone wants their mail app opened).
    [ -t 0 ] || return 0
    local owner="$OWNER" answer host subject body
    read -rp "Email the owner these lines? [M] open it in your mail app, [S] show it here to copy, [N] skip (M/s/n): " answer
    answer="${answer%$'\r'}"
    case "$answer" in [Nn]|[Nn][Oo]) return 0 ;; esac
    if [ -z "$owner" ]; then
        read -rp "The tests' repo owner's email address (Enter to leave it out): " owner
        owner="${owner%$'\r'}"
        owner="${owner// /}"
    fi
    host="${key_title:-$(hostname -s 2>/dev/null || hostname)}"
    subject="Please delete the Zigbee tests' deploy key for $host"
    body="Hi,

I've uninstalled the Zigbee platform interop tests from $host. Please delete its deploy key from platform_test_automation (Settings > Deploy keys): the one${key_title:+ titled $key_title,} with this fingerprint.

$fingerprint

Thanks"
    case "$answer" in
        [Ss]*) ;;
        *)
            if "$1" "mailto:$owner?subject=$(urlencode "$subject")&body=$(urlencode "$body")" >/dev/null 2>&1; then
                say "  Your mail app has the email ready: press Send there."
                return 0
            fi
            say "  No mail app opened. Here's the email to copy:" ;;
    esac
    say ""
    say "  ---- copy from here ----"
    say "To: ${owner:-(the repo owner)}"
    say "Subject: $subject"
    say ""
    say "$body"
    say "  ---- to here ----"
}

say "Zigbee platform interop tests - uninstall"
say "========================================="
say ""
say "Will remove:"
found=0
is_tests_dir() { [ -d "$1/.git" ] && [ -f "$1/run_test.py" ]; }
if [ -e "$INSTALL_DIR" ] && ! is_tests_dir "$INSTALL_DIR"; then
    say "  (not $INSTALL_DIR: it doesn't look like the tests, so it stays)"
    INSTALL_DIR=""
fi
OWNER=""
[ -n "$INSTALL_DIR" ] && [ -f "$INSTALL_DIR/$OWNER_FILE" ] &&
    OWNER=$(head -n 1 "$INSTALL_DIR/$OWNER_FILE" | tr -d '\r[:space:]')
for item in "$INSTALL_DIR" "$SHORTCUT" "$EXTCAP" "$LOCATION_FILE"; do
    if [ -e "$item" ]; then say "  $item"; found=1; fi
done
# The access key is asked about (tester, 2026-12-10): kept, a reinstall on
# this computer needs nothing from the repo owner. Removed unless kept.
has_key() { [ -e "$KEY" ] || [ -e "$KEY.pub" ] || has_alias; }
if has_key; then
    say "  this computer's access key ($KEY, $KEY.pub, and the '$ALIAS' entry in $SSH_CONFIG):"
    say "    asked about, removed unless you choose to keep it"
    found=1
fi
[ $found = 0 ] && say "  (nothing: the tests aren't installed for this user)"
RESULTS="${INSTALL_DIR:+$INSTALL_DIR/Test_Results}"
has_results() { [ -d "$RESULTS" ] && [ -n "$(ls -A "$RESULTS" 2>/dev/null)" ]; }
has_results && say "  (your test results in $RESULTS are asked about separately: kept unless you say so)"
INVENTORY="${INSTALL_DIR:+$INSTALL_DIR/lab_inventory.xlsx}"
[ -f "$INVENTORY" ] && say "  (your lab inventory, $INVENTORY, is kept: moved to your home folder)"

fingerprint=""
[ -f "$KEY.pub" ] && fingerprint=$(ssh-keygen -lf "$KEY.pub" 2>/dev/null)
# Its title on GitHub: the PC's name when it was installed (the installer's
# email asks the owner to use that), which the key's own name carries:
# zigbee-tests-<name>.
key_title=""
[ -f "$KEY.pub" ] && key_title=$(awk '{print $3}' "$KEY.pub" 2>/dev/null)
key_title="${key_title#zigbee-tests-}"

# Only the Python the installer added (it records its version), never one
# the Mac already had: other programs and people use those (2026-12-10).
PY_RECORD="$HOME/.config/zigbee-tests/installed_python"
our_python=""
[ -f "$PY_RECORD" ] && our_python=$(head -n 1 "$PY_RECORD" | tr -d '\r[:space:]')
pythons=""
other_pythons=""
for p in $(ls -d "${ZIGBEE_PY_FRAMEWORKS:-/Library/Frameworks/Python.framework/Versions}"/3.1[0-9] 2>/dev/null); do
    if [ -n "$our_python" ] && [ "$(basename "$p")" = "$our_python" ]; then pythons="$p"
    else other_pythons="$other_pythons $(basename "$p")"; fi
done
tools=""
for p in $pythons; do tools="$tools
  python.org's Python $(basename "$p")"; done
xcode-select -p >/dev/null 2>&1 && [ -d /Library/Developer/CommandLineTools ] && tools="$tools
  Apple's developer tools (Git)"
[ -d /Applications/Wireshark.app ] && tools="$tools
  Wireshark"
[ -d /Applications/LibreOffice.app ] && tools="$tools
  LibreOffice"
if [ -n "$tools" ]; then
    say ""
    say "Shared tools found (each asked about separately; other programs may use them):$tools"
fi
[ -n "$other_pythons" ] &&
    say "python.org's Python$other_pythons: left alone (the installer didn't add it)."
say ""

if [ $DRY_RUN = 1 ]; then
    say "--dry-run: nothing removed."
    exit 0
fi

keep_key=0
# No here keeps the tests, but the shared tools are still asked about
# (tester, 2026-12-10: No used to end the uninstaller).
removing=0
if [ $found = 1 ]; then
    if ask "Remove the tests and their files listed above?"; then
        removing=1
    else
        say "The tests and their files stay. (The shared tools are still asked about.)"
    fi
fi
if [ $removing = 1 ]; then
    if has_results; then
        if ask "Also delete your test results? (No moves them to your home folder)"; then
            :
        else
            keep="$HOME/Zigbee Test Results"
            [ -e "$keep" ] && keep="$keep $(date +%Y-%m-%d_%H%M%S)"
            if ! mv "$RESULTS" "$keep"; then
                say "Problem: the test results couldn't be moved, so nothing was removed."
                finish 1
            fi
            say "  Your test results are now in $keep"
        fi
    fi
    if has_key && ask "Keep this Mac's access key, to reinstall later without asking the repo owner again? (No removes it)"; then
        keep_key=1
    fi
    if [ -f "$INVENTORY" ]; then
        keep="$HOME/Zigbee Lab Inventory.xlsx"
        [ -e "$keep" ] && keep="$HOME/Zigbee Lab Inventory $(date +%Y-%m-%d_%H%M%S).xlsx"
        if ! mv "$INVENTORY" "$keep"; then
            say "Problem: the lab inventory couldn't be moved, so nothing was removed."
            finish 1
        fi
        say "  Your lab inventory is now $keep"
    fi
    if [ -n "$INSTALL_DIR" ] && is_tests_dir "$INSTALL_DIR"; then
        rm -rf "$INSTALL_DIR"
        parent=$(dirname "$INSTALL_DIR")
        [ "$(basename "$parent")" = "lab-tools" ] && rmdir "$parent" 2>/dev/null  # if now empty
    fi
    rm -f "$SHORTCUT" "$EXTCAP" "$LOCATION_FILE"
    rmdir "$(dirname "$LOCATION_FILE")" 2>/dev/null
    if [ $keep_key = 0 ]; then
        rm -f "$KEY" "$KEY.pub"
    fi
    if [ $keep_key = 0 ] && has_alias; then
        cp "$SSH_CONFIG" "$SSH_CONFIG.before-zigbee-uninstall"
        # Drop the alias's block: its Host line up to the next Host/Match.
        awk -v alias="$ALIAS" '
            /^[[:space:]]*(Host|Match)[[:space:]]/ { skip = ($1 == "Host" && $2 == alias && NF == 2) }
            !skip' "$SSH_CONFIG.before-zigbee-uninstall" > "$SSH_CONFIG"
        say "  (the old SSH settings are kept as $SSH_CONFIG.before-zigbee-uninstall)"
    fi
    say "Removed the tests and their files."
fi

# --- Shared tools: each only if asked ---------------------------------------
admin_script=$(mktemp /tmp/zigbee-uninstall.XXXXXX)
: > "$admin_script"
for p in $pythons; do
    v=$(basename "$p")
    if ask "Remove python.org's Python $v?"; then
        cat >> "$admin_script" <<EOF
rm -rf "/Library/Frameworks/Python.framework/Versions/$v" "/Applications/Python $v"
for f in /usr/local/bin/*; do
    [ -L "\$f" ] && readlink "\$f" | grep -q "Python.framework/Versions/$v/" && rm -f "\$f"
done
[ "\$(readlink /Library/Frameworks/Python.framework/Versions/Current)" = "$v" ] &&
    rm -f /Library/Frameworks/Python.framework/Versions/Current
pkgutil --pkgs | grep -E "^org\.python\.Python\..*-$v\$" | while read -r pkg; do pkgutil --forget "\$pkg" >/dev/null; done
EOF
        remove_py_record=1
    fi
done
if [ -d /Library/Developer/CommandLineTools ] &&
    ask "Remove Apple's developer tools (Git; Homebrew and other tools need them too)?"; then
    cat >> "$admin_script" <<'EOF'
rm -rf /Library/Developer/CommandLineTools
xcode-select --reset 2>/dev/null
EOF
fi
if [ -d /Applications/Wireshark.app ] && ask "Remove Wireshark?"; then
    rm -rf /Applications/Wireshark.app 2>/dev/null ||
        echo 'rm -rf /Applications/Wireshark.app' >> "$admin_script"
fi
if [ -d /Applications/LibreOffice.app ] && ask "Remove LibreOffice?"; then
    rm -rf /Applications/LibreOffice.app 2>/dev/null ||
        echo 'rm -rf /Applications/LibreOffice.app' >> "$admin_script"
fi
cat >> "$admin_script" <<'EOF'
# The framework folder, once no version is left in it.
[ -d /Library/Frameworks/Python.framework/Versions ] &&
    [ -z "$(ls -A /Library/Frameworks/Python.framework/Versions 2>/dev/null)" ] &&
    rm -rf /Library/Frameworks/Python.framework
EOF
if grep -q 'rm -rf "/Library/Frameworks\|CommandLineTools\|Wireshark.app\|LibreOffice.app' "$admin_script"; then
    say "Removing the chosen tools (approve with your Mac password)..."
    if as_admin "$admin_script"; then
        say "  Done."
        if [ "${remove_py_record:-0}" = 1 ]; then
            rm -f "$PY_RECORD"
            rmdir "$(dirname "$PY_RECORD")" 2>/dev/null
        fi
    else
        say "  Problem: they couldn't all be removed."
    fi
fi
rm -f "$admin_script"

say ""
if [ $removing = 0 ]; then
    :  # nothing of the tests' removed: the key stays, nothing to tell the owner
elif [ $keep_key = 1 ]; then
    say "This Mac's access key is kept ($KEY): installing again here uses it, with nothing to ask the"
    say "repo owner. It can still read the tests' repo. If this Mac is leaving the lab, run the uninstaller"
    say "again and don't keep it."
elif [ -n "$fingerprint" ]; then
    # Only the repo's owner can delete a deploy key (tester, 2026-12-09):
    # whoever uninstalls sends them this line to find it by.
    say "Last step: ask the tests' repo owner to delete this Mac's access key from GitHub (only they"
    say "can). Send them these lines, which identify it:"
    [ -n "$key_title" ] && say "  Title: $key_title"
    say "  Fingerprint: $fingerprint"
    say "(For the owner: platform_test_automation > Settings > Deploy keys, which lists it by that title"
    say "and SHA256 fingerprint.) Until it's deleted the key can still read the repo, though it's gone from this Mac."
    email_owner open
fi
if [ $removing = 1 ]; then
    say "Uninstall finished. To install again, double-click Install-Mac.command."
else
    say "Done. The tests are still installed."
fi
finish 0
