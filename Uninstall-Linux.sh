#!/usr/bin/env bash
# Removes the Zigbee platform interop tests from this Linux PC (Raspberry Pi
# included): everything Install-Linux.sh and the installer window put here.
# Double-click it in the file manager and choose "Execute in Terminal" (or
# "Run in Terminal").
#
# Always removed, after you confirm: the tests' folder (with its Python
# environment and zigbee_test_config.json, which holds the Home Assistant
# password), this PC's deploy key, its entry in ~/.ssh/config, the desktop
# shortcut and the sniffer plugin copied into Wireshark. Then it asks about
# the apt packages the installer may have added that the system itself
# doesn't need (tshark, python3-tk, python3-venv, libreoffice-calc), and
# the 'exegin-usb' NetworkManager connection; the answer defaults to no.
# python3, git and ssh are never removed: Linux itself uses them. The list
# ends with what's kept on purpose (dialout, GitHub's known_hosts entry).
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
# ZIGBEE_INSTALL_DIR and ZIGBEE_SSH_DIR are honoured, as in the installer.

set -u
say() { printf '%s\n' "$*"; }
finish() {
    [ -t 0 ] && read -rp "Press Enter to close this window. " _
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
SHORTCUT="$HOME/Desktop/zigbee-tests.desktop"
EXTCAP="$HOME/.local/lib/wireshark/extcap/nrf802154_sniffer.py"
OPTIONAL_PACKAGES="tshark python3-tk python3-venv libreoffice-calc"

have() { command -v "$1" >/dev/null 2>&1; }
as_admin() {
    if [ "$(id -u)" = "0" ]; then
        "$@"
    elif [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] && have pkexec; then
        pkexec env DEBIAN_FRONTEND=noninteractive "$@"
    else
        sudo env DEBIAN_FRONTEND=noninteractive "$@"
    fi
}
ask() {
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
installed() { have dpkg-query && dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q "install ok installed"; }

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

present=""
for pkg in $OPTIONAL_PACKAGES; do installed "$pkg" && present="$present $pkg"; done
if [ -n "$present" ]; then
    say ""
    say "Packages found that the tests needed (each asked about separately):$present"
fi
# The Exegin unit's USB network setting, which Install-Linux.sh offers.
EXEGIN_CONNECTION="exegin-usb"
exegin_connection=0
have nmcli && nmcli -t -f NAME connection show 2>/dev/null | grep -qx "$EXEGIN_CONNECTION" && exegin_connection=1
if [ $exegin_connection = 1 ]; then
    say ""
    say "Network setting found for the Exegin unit over USB ('$EXEGIN_CONNECTION'): asked about separately."
fi
# What stays on purpose, so nothing looks forgotten (a Pi, 2026-12-15).
say ""
say "Kept (left on purpose):"
say "  your membership of the dialout group (serial ports): other tools may need it"
say "  GitHub's entry in $SSH_DIR/known_hosts: it only identifies github.com, which other tools use too"
say "  python3, git and ssh: Linux itself uses them"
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
    if has_key && ask "Keep this PC's access key, to reinstall later without asking the repo owner again? (No removes it)"; then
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

remove=""
for pkg in $present; do
    ask "Remove $pkg?" && remove="$remove $pkg"
done
if [ -n "$remove" ]; then
    say "Removing:$remove (enter your password if asked)..."
    # shellcheck disable=SC2086
    if as_admin apt-get remove -y -q $remove; then say "  Done."; else say "  Problem: see above."; fi
fi
if [ $exegin_connection = 1 ] && ask "Remove the '$EXEGIN_CONNECTION' network setting (for the Exegin unit over USB)?"; then
    if as_admin nmcli connection delete "$EXEGIN_CONNECTION"; then say "  Removed."; else say "  Problem: see above."; fi
fi

say ""
if [ $removing = 0 ]; then
    :  # nothing of the tests' removed: the key stays, nothing to tell the owner
elif [ $keep_key = 1 ]; then
    say "This PC's access key is kept ($KEY): installing again here uses it, with nothing to ask the"
    say "repo owner. It can still read the tests' repo. If this PC is leaving the lab, run the uninstaller"
    say "again and don't keep it."
elif [ -n "$fingerprint" ]; then
    # Only the repo's owner can delete a deploy key (tester, 2026-12-09):
    # whoever uninstalls sends them this line to find it by.
    say "Last step: ask the tests' repo owner to delete this PC's access key from GitHub (only they"
    say "can). Send them these lines, which identify it:"
    [ -n "$key_title" ] && say "  Title: $key_title"
    say "  Fingerprint: $fingerprint"
    say "(For the owner: platform_test_automation > Settings > Deploy keys, which lists it by that title"
    say "and SHA256 fingerprint.) Until it's deleted the key can still read the repo, though it's gone from this PC."
    email_owner xdg-open
fi
say "You stay in the dialout group (serial ports); other tools may need it."
if [ $removing = 1 ]; then
    say "Uninstall finished. To install again, run Install-Linux.sh."
else
    say "Done. The tests are still installed."
fi
finish 0
