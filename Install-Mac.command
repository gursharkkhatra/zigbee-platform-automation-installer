#!/bin/bash
# Stage 1 of the Zigbee platform interop tests' installer: macOS.
# Double-click it in Finder (it opens in Terminal; the first time, macOS may
# ask you to right-click it and choose Open). Installs what's missing --
# python.org's Python, Apple's developer tools (for Git), Wireshark, and
# (if you agree, when there's no Excel) LibreOffice for the lab inventory --
# using the Mac's own dialogs for approval, then opens the installer window
# (files/installer_window.py, next to this file).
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
    read -rp "Press Enter to close this window. " _
    say "If this window doesn't close by itself, you can close it now."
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
# LibreOffice has no lasting "latest" link: the newest version is read from
# this folder's listing (it holds the two current releases).
LIBREOFFICE_STABLE_URL="https://download.documentfoundation.org/libreoffice/stable/"
LIBREOFFICE_PAGE="https://www.libreoffice.org/download/download-libreoffice/"

python_versions() {
    # Every Python 3.x here, newest first: python.org's, and python3.N on
    # the PATH (Homebrew's, say). Not a fixed list, so a release newer than
    # this script (3.15, 2026-10) is found too.
    {
        ls -d /Library/Frameworks/Python.framework/Versions/3.* 2>/dev/null | sed 's|.*/||'
        (IFS=:; for d in $PATH; do ls "$d" 2>/dev/null; done) | sed -n 's/^python\(3\.[0-9][0-9]*\)$/\1/p'
    } | grep -E '^3\.[0-9]+$' | sort -u -t. -k2,2nr
}

find_python() {
    # The newest Python 3.10+ with a working Tk (Apple's own python3 is too old).
    for p in $(for v in $(python_versions); do
                   echo "/Library/Frameworks/Python.framework/Versions/$v/bin/python3"; echo "python$v"
               done) python3; do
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
# An app that opens and saves .xlsx, for editing the lab inventory. Numbers
# doesn't count: its Save writes a separate .numbers file (2026-12-09).
xlsx_app() {
    for a in "Microsoft Excel" LibreOffice; do
        for d in /Applications "$HOME/Applications"; do
            [ -d "$d/$a.app" ] && { echo "$a"; return 0; }
        done
    done
    return 1
}
ask_yes() {  # [Y/n]: Enter means yes
    local answer
    read -rp "$1 [Y/n]: " answer
    case "$answer" in [Nn]|[Nn][Oo]) return 1 ;; *) return 0 ;; esac
}

say "Zigbee platform interop tests - installer"
say "========================================="
say ""
PYTHON=$(find_python)
say "Python 3.10+ with Tk          : ${PYTHON:-missing}"
say "Developer tools (Git)         : $(have_dev_tools && echo found || echo missing)"
say "Wireshark                     : $(have_wireshark && echo found || echo missing)"
say "Spreadsheet app (.xlsx)       : $(xlsx_app || echo 'missing (optional: LibreOffice is offered)')"
say ""

if [ $CHECK_ONLY = 1 ]; then
    todo=""
    [ -z "$PYTHON" ] && todo="$todo Python"
    have_dev_tools || todo="$todo developer-tools(Git)"
    have_wireshark || todo="$todo Wireshark"
    xlsx_app >/dev/null || todo="$todo LibreOffice(if-you-agree)"
    say "Would install :${todo:- nothing}"
    say "Would open    : $(pwd)/files/installer_window.py"
    exit 0
fi

if [ -z "$PYTHON" ]; then
    say "Installing Python ${PY_VERSION} from python.org (approve it in the dialog that appears)..."
    if curl -fL --progress-bar -o /tmp/zigbee-python.pkg "$PY_PKG_URL" &&
        as_admin "/usr/sbin/installer -pkg /tmp/zigbee-python.pkg -target /"; then
        rm -f /tmp/zigbee-python.pkg
        PYTHON=$(find_python)
        # Which Python this installed, so the uninstaller offers to remove
        # only that one, never one the Mac had already (2026-12-10).
        if [ -n "$PYTHON" ]; then
            mkdir -p "$HOME/.config/zigbee-tests"
            echo "${PY_VERSION%.*}" > "$HOME/.config/zigbee-tests/installed_python"
        fi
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

if ! xlsx_app >/dev/null; then
    say ""
    say "There's no Excel or LibreOffice on this Mac, to edit the lab inventory (an .xlsx file) with."
    say "The tests run without one, and Add device... still adds devices and fills in what Z2M reports;"
    say "but any other change (Active, Known Issues, reset steps, removing a device) needs one."
    say "Numbers isn't enough: it saves a separate .numbers file."
    if ask_yes "Install LibreOffice (free, about 300 MB)?"; then
        say "Installing LibreOffice..."
        case "$(uname -m)" in arm64) lo_arch=aarch64 lo_name=aarch64 ;; *) lo_arch=x86_64 lo_name=x86-64 ;; esac
        lo_version=$(curl -fsL "$LIBREOFFICE_STABLE_URL" | grep -oE 'href="[0-9]+\.[0-9]+\.[0-9]+/"' |
                     grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | sort -t. -k1,1n -k2,2n -k3,3n | tail -n 1)
        lo_url="${LIBREOFFICE_STABLE_URL}${lo_version}/mac/${lo_arch}/LibreOffice_${lo_version}_MacOS_${lo_name}.dmg"
        mount=/tmp/zigbee-libreoffice
        if [ -n "$lo_version" ] &&
            curl -fL --progress-bar -o /tmp/zigbee-libreoffice.dmg "$lo_url" &&
            yes | hdiutil attach -nobrowse -noautoopen -quiet -mountpoint "$mount" /tmp/zigbee-libreoffice.dmg >/dev/null &&
            [ -d "$mount/LibreOffice.app" ] &&
            { cp -R "$mount/LibreOffice.app" /Applications/LibreOffice.app 2>/dev/null ||
              as_admin "cp -R '$mount/LibreOffice.app' /Applications/LibreOffice.app"; }; then
            say "  LibreOffice $lo_version installed."
        else
            say "  LibreOffice couldn't be installed automatically: its download page is opening. Install it"
            say "  (drag it to Applications) when you like. Carrying on meanwhile."
            open "$LIBREOFFICE_PAGE"
        fi
        hdiutil detach -quiet "$mount" 2>/dev/null
        rm -f /tmp/zigbee-libreoffice.dmg
    else
        say "  Skipped. To change the inventory later (Active, Known Issues, reset steps, removing a device),"
        say "  install Excel or LibreOffice then, or edit the file on a computer that has one and copy it back."
    fi
fi

say "Opening the installer window..."
detached "$PYTHON" files/installer_window.py
sleep 2
say "The installer window is open. If this Terminal window doesn't close by itself, you can close it now."
close_this_window
exit 0
