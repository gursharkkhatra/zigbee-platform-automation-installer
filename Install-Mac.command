#!/bin/bash
# Stage 1 of the Zigbee platform interop tests' installer: macOS.
# Double-click it in Finder (it opens in Terminal; the first time, macOS may
# ask you to right-click it and choose Open). Installs what's missing --
# python.org's Python, Apple's developer tools (for Git), Wireshark -- using
# the Mac's own dialogs for approval, then opens the installer window
# (installer_window.py, next to this file).
#
#   --check-only   report what's found and what would be installed;
#                  change nothing and open no window (for testing)

set -u
cd "$(dirname "$0")" || exit 1
say() { printf '%s\n' "$*"; }
detached() {
    # Runs "$@" in the background, detached from this Terminal window (its
    # own session, no terminal), so the window can close without asking
    # whether to stop it, and closing it doesn't stop it.
    if [ -x /usr/bin/perl ]; then
        /usr/bin/perl -MPOSIX -e 'POSIX::setsid(); exec @ARGV or exit 1' "$@" </dev/null >/dev/null 2>&1 &
    else  # still runs; the window may then ask before closing
        nohup "$@" </dev/null >/dev/null 2>&1 &
    fi
}
close_this_window() {
    # Terminal keeps a finished script's window open ("[Process completed]").
    # This asks it to close this window (found by its terminal device, so no
    # other window is touched) a moment after the script has exited. The
    # first time, macOS may ask to let Terminal control Terminal; if that's
    # refused, or anything else fails, the window just stays open.
    [ "${TERM_PROGRAM:-}" = "Apple_Terminal" ] || return 0
    local me
    me=$(tty 2>/dev/null) || return 0
    detached /usr/bin/osascript -e 'on run argv' -e 'delay 1' -e 'tell application "Terminal"' \
        -e 'repeat with w in windows' -e 'if tty of selected tab of w is item 1 of argv then' \
        -e 'close w' -e 'exit repeat' -e 'end if' -e 'end repeat' -e 'end tell' -e 'end run' "$me"
}
finish() {
    read -rp "Press Enter to close this window. " _
    close_this_window
    exit "$1"
}
CHECK_ONLY=0
[ "${1:-}" = "--check-only" ] && CHECK_ONLY=1

# python.org's macOS installer; update along with Windows' winget choice.
PY_VERSION="3.14.10"
PY_PKG_URL="https://www.python.org/ftp/python/${PY_VERSION}/python-${PY_VERSION}-macos11.pkg"
WIRESHARK_PAGE="https://www.wireshark.org/download.html"
# One universal disk image for Intel and Apple Silicon since Wireshark 4.6 (the
# separate "Latest Arm 64"/"Latest Intel 64" images it replaced are gone: 404).
WIRESHARK_DMG_URL="https://www.wireshark.org/download/osx/Wireshark%20Latest.dmg"

find_python() {
    # The newest Python 3.10+ with a working Tk (Apple's own python3 is too old).
    for p in /Library/Frameworks/Python.framework/Versions/3.{14,13,12,11,10}/bin/python3 \
             python3.14 python3.13 python3.12 python3.11 python3.10 python3; do
        if command -v "$p" >/dev/null 2>&1 && "$p" -c \
            'import sys, tkinter; tkinter.Tcl(); sys.exit(0 if sys.version_info[:2] >= (3, 10) else 1)' \
            >/dev/null 2>&1; then
            command -v "$p"
            return 0
        fi
    done
    return 1
}

as_admin() {
    # The Mac's own password dialog (no typing in Terminal).
    /usr/bin/osascript -e "do shell script \"$1\" with administrator privileges"
}

have_dev_tools() { xcode-select -p >/dev/null 2>&1; }
have_wireshark() { [ -d /Applications/Wireshark.app ] || command -v tshark >/dev/null 2>&1; }

say "Zigbee platform interop tests - installer"
say "========================================="
say ""
PYTHON=$(find_python)
say "Python 3.10+ with Tk          : ${PYTHON:-missing}"
say "Developer tools (Git)         : $(have_dev_tools && echo found || echo missing)"
say "Wireshark                     : $(have_wireshark && echo found || echo missing)"
say ""

if [ $CHECK_ONLY = 1 ]; then
    todo=""
    [ -z "$PYTHON" ] && todo="$todo Python"
    have_dev_tools || todo="$todo developer-tools(Git)"
    have_wireshark || todo="$todo Wireshark"
    say "Would install :${todo:- nothing}"
    say "Would open    : $(pwd)/installer_window.py"
    exit 0
fi

if [ -z "$PYTHON" ]; then
    say "Installing Python ${PY_VERSION} from python.org (approve it in the dialog that appears)..."
    if curl -fL --progress-bar -o /tmp/zigbee-python.pkg "$PY_PKG_URL" &&
        as_admin "/usr/sbin/installer -pkg /tmp/zigbee-python.pkg -target /"; then
        rm -f /tmp/zigbee-python.pkg
        PYTHON=$(find_python)
    fi
    if [ -z "$PYTHON" ]; then
        say "Problem: Python couldn't be installed. Install it from https://www.python.org/downloads/macos/"
        say "then double-click Install-Mac.command again."
        open "https://www.python.org/downloads/macos/"
        finish 1
    fi
fi

if ! have_dev_tools; then
    say "Git comes with Apple's developer tools. In the window that appears, click Install and wait"
    say "for it to finish (a few minutes)..."
    xcode-select --install >/dev/null 2>&1
    for _ in $(seq 1 270); do  # up to 45 minutes
        have_dev_tools && break
        sleep 10
    done
    if ! have_dev_tools; then
        say "Problem: the developer tools didn't finish installing. Double-click Install-Mac.command again once they have."
        finish 1
    fi
fi

if ! have_wireshark; then
    say "Installing Wireshark..."
    mount=/tmp/zigbee-wireshark
    if curl -fL --progress-bar -o /tmp/zigbee-wireshark.dmg \
            "$WIRESHARK_DMG_URL" &&
        hdiutil attach -nobrowse -quiet -mountpoint "$mount" /tmp/zigbee-wireshark.dmg &&
        app=$(ls -d "$mount"/Wireshark*.app 2>/dev/null | head -n 1) && [ -n "$app" ] &&
        { cp -R "$app" /Applications/Wireshark.app 2>/dev/null ||
          as_admin "cp -R '$app' /Applications/Wireshark.app"; }; then
        say "  Wireshark installed."
    else
        say "  Wireshark couldn't be installed automatically: its download page is opening. Install it"
        say "  (drag it to Applications); the tests need it for packet captures. Carrying on meanwhile."
        open "$WIRESHARK_PAGE"
    fi
    hdiutil detach -quiet "$mount" 2>/dev/null
    rm -f /tmp/zigbee-wireshark.dmg
fi

say "Opening the installer window..."
detached "$PYTHON" installer_window.py
sleep 2
say "The installer window is open; this Terminal window closes now."
close_this_window
exit 0
