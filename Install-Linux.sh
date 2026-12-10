#!/usr/bin/env bash
# Stage 1 of the Zigbee platform interop tests' installer: Linux, including
# Raspberry Pi OS. Double-click it in the file manager and choose "Execute"
# (or "Run in Terminal"). Installs what's missing with apt -- asking for
# the password through the desktop's own dialog -- adds you to the serial
# ports' group, offers LibreOffice Calc (for the lab inventory) if there's
# no spreadsheet app, then opens the installer window (files/installer_window.py,
# next to this file).
#
#   --check-only   report what's found and what would be installed;
#                  change nothing and open no window (for testing)

set -u
cd "$(dirname "$0")" || exit 1
say() { printf '%s\n' "$*"; }
finish() {  # keep the terminal open so the message can be read
    [ -t 0 ] && read -rp "Press Enter to close this window. " _
    exit "$1"
}
CHECK_ONLY=0
[ "${1:-}" = "--check-only" ] && CHECK_ONLY=1

APT_PACKAGES="python3 python3-venv python3-tk git openssh-client tshark"

python_versions() {
    # Every python3.N on the PATH, newest first. Not a fixed list, so a
    # release newer than this script (3.15, 2026-10) is found too.
    (IFS=:; for d in $PATH; do ls "$d" 2>/dev/null; done) | sed -n 's/^python\(3\.[0-9][0-9]*\)$/\1/p' |
        sort -u -t. -k2,2nr
}

find_python() {
    # The newest Python 3.10+ with Tk and venv (Debian splits those off).
    for p in $(for v in $(python_versions); do echo "python$v"; done) python3; do
        if command -v "$p" >/dev/null 2>&1 && "$p" -c \
            'import sys, tkinter, venv, ensurepip; sys.exit(0 if sys.version_info[:2] >= (3, 10) else 1)' \
            >/dev/null 2>&1; then
            command -v "$p"
            return 0
        fi
    done
    return 1
}

have() { command -v "$1" >/dev/null 2>&1; }
# An app that opens and saves .xlsx, for editing the lab inventory.
have_xlsx_app() { have localc || have libreoffice || have soffice; }

as_admin() {
    # root needs nothing; on a desktop, pkexec shows the password dialog;
    # otherwise sudo asks in this terminal.
    if [ "$(id -u)" = "0" ]; then
        "$@"
    elif [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] && have pkexec; then
        pkexec env DEBIAN_FRONTEND=noninteractive "$@"
    else
        sudo env DEBIAN_FRONTEND=noninteractive "$@"
    fi
}

say "Zigbee platform interop tests - installer"
say "========================================="
say ""
PYTHON=$(find_python)
missing=""
[ -z "$PYTHON" ] && missing="$missing Python(3.10+,Tk,venv)"
have git || missing="$missing Git"
have ssh || missing="$missing SSH"
have tshark || missing="$missing tshark"
say "Python 3.10+ with Tk : ${PYTHON:-missing}"
say "Git                  : $(have git && echo found || echo missing)"
say "SSH                  : $(have ssh && echo found || echo missing)"
say "tshark (Wireshark)   : $(have tshark && echo found || echo missing)"
in_dialout=1
if getent group dialout >/dev/null 2>&1 && ! id -nG "$(id -un)" | tr ' ' '\n' | grep -qx dialout; then
    in_dialout=0
fi
say "Serial ports (dialout): $([ $in_dialout = 1 ] && echo 'allowed' || echo 'not yet allowed')"
say "Spreadsheet (.xlsx)  : $(have_xlsx_app && echo 'LibreOffice' || echo 'missing (optional: LibreOffice Calc is offered)')"
say ""

if [ $CHECK_ONLY = 1 ]; then
    say "Would install :${missing:- nothing}"
    [ $in_dialout = 0 ] && say "Would add $(id -un) to the dialout group"
    have_xlsx_app || say "Would offer   : LibreOffice Calc (on a desktop, if you agree)"
    say "Would open    : $(pwd)/files/installer_window.py"
    exit 0
fi

if [ -n "$missing" ]; then
    if ! have apt-get; then
        say "This installer uses apt (Debian, Ubuntu, Raspberry Pi OS). On this Linux, install"
        say "these yourself, then run it again: Python 3.10+ with tkinter and venv, git, ssh, tshark."
        finish 1
    fi
    say "Installing:$missing (enter your password if asked)..."
    if ! as_admin apt-get update -q || ! as_admin apt-get install -y -q $APT_PACKAGES; then
        say ""
        say "Problem: the packages couldn't be installed (see above)."
        finish 1
    fi
    PYTHON=$(find_python)
    if [ -z "$PYTHON" ]; then
        say "Problem: no Python 3.10 or newer is available from apt on this system."
        say "Install one yourself (python.org), then run this again."
        finish 1
    fi
fi

NEED_RELOGIN=0
if [ $in_dialout = 0 ]; then
    say "Allowing $(id -un) to use serial ports (the dialout group)..."
    if as_admin usermod -aG dialout "$(id -un)"; then
        NEED_RELOGIN=1
    else
        say "  (couldn't: ask an administrator to add you to the dialout group)"
    fi
fi

if [ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
    say ""
    say "Everything is installed, but there's no desktop here for the installer window."
    say "Follow \"A Raspberry Pi with no screen\" in this installer's README.md (next to this"
    say "script, or on its GitHub page), from its step 2."
    finish 0
fi

if ! have_xlsx_app && have apt-get; then
    # Optional: only for editing the lab inventory by hand (2026-12-09).
    # Asked in a terminal only: never a large install nobody agreed to.
    say ""
    say "There's no LibreOffice here, to edit the lab inventory (an .xlsx file) with."
    say "The tests run without one, and Add device... still adds devices and fills in what Z2M reports;"
    say "but any other change (Active, Known Issues, reset steps, removing a device) needs one."
    answer=n
    if [ -t 0 ]; then
        read -rp "Install LibreOffice Calc (free, a few hundred MB)? [Y/n]: " answer
        answer="${answer:-y}"
    else
        say "(Not asked: this isn't running in a terminal. Run it again in one to be asked.)"
    fi
    case "$answer" in
        [Yy]|[Yy][Ee][Ss])
            say "Installing LibreOffice Calc (enter your password if asked)..."
            if as_admin apt-get install -y -q libreoffice-calc; then
                say "  LibreOffice Calc installed."
            else
                say "  LibreOffice Calc wasn't installed (see above). Carrying on."
            fi ;;
        *) say "  Skipped. To change the inventory later (Active, Known Issues, reset steps, removing a device),"
           say "  install LibreOffice then, or edit the file on a computer that has one and copy it back." ;;
    esac
fi

say "Opening the installer window..."
ZIGBEE_RELOGIN=$NEED_RELOGIN nohup "$PYTHON" files/installer_window.py >/dev/null 2>&1 &
sleep 2
say "You can close this terminal."
exit 0
