#!/usr/bin/env bash
# Stage 1 of the Zigbee platform interop tests' installer: Linux, including
# Raspberry Pi OS. Double-click it in the file manager and choose "Execute"
# (or "Run in Terminal"). Installs what's missing with apt -- asking for
# the password through the desktop's own dialog -- adds you to the serial
# ports' group, offers the 'exegin-usb' NetworkManager connection (the
# Exegin unit over USB) and LibreOffice Calc (for the lab inventory) if
# there's no spreadsheet app, then opens the installer window
# (files/installer_window.py, next to this file). It refuses to run as root
# (sudo), stops early on an OS too old for Python 3.10, and gets past a
# broken third-party apt source, naming its file.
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

# Never as root: under sudo the serial-port permission, the access key and
# the tests would all go to root, not the tester (a Pi, 2026-12-15). It
# asks for the password itself when it needs it.
if [ "$(id -u)" = "0" ]; then
    say "Please don't run this as root or with sudo. Run it as yourself:"
    say "    bash Install-Linux.sh"
    say "It asks for your password when it needs it. Under sudo, the serial-port permission, this PC's"
    say "access key and the tests would all be set up for root instead of you."
    finish 1
fi

APT_PACKAGES="python3 python3-venv python3-tk git openssh-client tshark"
# The Exegin unit's USB network (RNDIS): the unit is 192.168.238.2 and
# expects this PC at 192.168.238.1. NetworkManager (Raspberry Pi OS,
# Ubuntu) leaves the link without an address, so a connection matched by
# driver sets it (a Pi, 2026-12-15). The uninstaller offers to remove it.
EXEGIN_CONNECTION="exegin-usb"

os_name() { (. /etc/os-release 2>/dev/null && printf '%s' "${PRETTY_NAME:-this Linux}") || printf 'this Linux'; }
# The python3 version apt would install, e.g. 3.9.2-3 (empty if unknown).
apt_python() { have apt-cache && apt-cache policy python3 2>/dev/null | awk '/Candidate:/ {print $2; exit}'; }
too_old() {  # too_old VERSION: true if VERSION is a Python 3 older than 3.10
    local minor
    case "$1" in 3.*) minor=$(printf '%s' "$1" | cut -d. -f2) ;; *) return 1 ;; esac
    [ -n "$minor" ] && [ "$minor" -lt 10 ] 2>/dev/null
}
os_too_old() {
    say ""
    say "Problem: $(os_name) is too old for the tests. Its Python is $1, and they need 3.10 or newer,"
    say "which this system's packages don't offer."
    say "On a Raspberry Pi, write a new card with the current Raspberry Pi OS (64-bit) (this installer's"
    say "README, \"Using a Raspberry Pi\"). On another Linux, upgrade it to a current release. Then run this again."
    finish 1
}
have_nm() { have nmcli && nmcli -t -f RUNNING general 2>/dev/null | grep -qx running; }
have_exegin_connection() { nmcli -t -f NAME connection show 2>/dev/null | grep -qx "$EXEGIN_CONNECTION"; }
exegin_status() {
    if ! have_nm; then echo "no NetworkManager here (set its address by hand: SETUP.md, Exegin)"
    elif have_exegin_connection; then echo "set up ('$EXEGIN_CONNECTION' connection)"
    else echo "not set up yet (offered)"; fi
}
APT_DIR="${ZIGBEE_APT_DIR:-/etc/apt}"  # ZIGBEE_APT_DIR: only for testing
# The apt sources named in apt-get update's errors (FILE lines), e.g. a
# dead third-party one left by an earlier project on a reused Pi card.
failed_sources() {
    grep -oE "(repository|fetch) '?[a-z]+://[^ ']+" "$1" | sed -E "s/^[a-z]+ '?//; s#/dists/.*##; s#/+\$##" | sort -u |
        while read -r url; do
            grep -lF "$url" "$APT_DIR/sources.list" "$APT_DIR"/sources.list.d/* 2>/dev/null
        done | sort -u
}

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
say "Exegin over USB      : $(exegin_status)"
say ""

if [ $CHECK_ONLY = 1 ]; then
    say "Would install :${missing:- nothing}"
    [ -z "$PYTHON" ] && too_old "$(apt_python)" && say "But          : $(os_name) offers only Python $(apt_python): too old (3.10+ needed)"
    [ $in_dialout = 0 ] && say "Would add $(id -un) to the dialout group"
    have_xlsx_app || say "Would offer   : LibreOffice Calc (on a desktop, if you agree)"
    have_nm && ! have_exegin_connection && say "Would offer   : the '$EXEGIN_CONNECTION' network connection (Exegin over USB)"
    say "Would open    : $(pwd)/files/installer_window.py"
    exit 0
fi

if [ -n "$missing" ]; then
    if ! have apt-get; then
        say "This installer uses apt (Debian, Ubuntu, Raspberry Pi OS). On this Linux, install"
        say "these yourself, then run it again: Python 3.10+ with tkinter and venv, git, ssh, tshark."
        finish 1
    fi
    # Before any install: an OS whose apt offers no Python 3.10+ (Raspbian
    # 11 has 3.9) can't run the tests, whatever is installed.
    if [ -z "$PYTHON" ] && too_old "$(apt_python)"; then
        os_too_old "$(apt_python | cut -d- -f1)"
    fi
    say "Installing:$missing (enter your password if asked)..."
    update_log=$(mktemp)
    as_admin apt-get update -q 2>&1 | tee "$update_log"
    update_status=${PIPESTATUS[0]}
    bad_sources=""
    if [ "$update_status" != 0 ]; then
        if grep -q "Could not get lock" "$update_log"; then
            rm -f "$update_log"
            say ""
            say "Problem: the system's own software update is running (\"Could not get lock\")."
            say "Wait for it to finish (or restart the computer), then run this again."
            finish 1
        fi
        bad_sources=$(failed_sources "$update_log")
        say ""
        say "Some package sources couldn't be read (see above). Carrying on with the ones that could."
        [ -n "$bad_sources" ] && say "The failing ones are listed in: $(echo $bad_sources)"
    fi
    rm -f "$update_log"
    # shellcheck disable=SC2086
    if ! as_admin apt-get install -y -q $APT_PACKAGES; then
        say ""
        say "Problem: the packages couldn't be installed (see above)."
        if [ -n "$bad_sources" ]; then
            say "A package source that no longer works may be the cause, often one left by an earlier"
            say "project. To set it aside (it can be moved back), then run this again:"
            for f in $bad_sources; do say "    sudo mv $f ~/"; done
        fi
        finish 1
    fi
    PYTHON=$(find_python)
    if [ -z "$PYTHON" ]; then
        found=$(python3 --version 2>/dev/null | cut -d' ' -f2)
        too_old "$found" && os_too_old "$found"
        say "Problem: no Python 3.10 or newer with Tk and venv is available from apt on $(os_name)."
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

if have_nm && ! have_exegin_connection; then
    # Changes this PC's network settings, so only with a yes (in a terminal).
    say ""
    say "Testing an Exegin unit over its USB cable? This PC must take the address 192.168.238.1 on the"
    say "unit's USB network, which NetworkManager doesn't do by itself. A network setting named"
    say "'$EXEGIN_CONNECTION' does it whenever the unit is plugged in. It never carries internet traffic, and"
    say "Ethernet and Wi-Fi are unaffected. (A phone sharing its internet over USB would get the same setting.)"
    answer=n
    if [ -t 0 ]; then
        read -rp "Add the '$EXEGIN_CONNECTION' setting? [Y/n]: " answer
        answer="${answer:-y}"
    else
        say "(Not asked: this isn't running in a terminal. Run it again in one to be asked.)"
    fi
    case "$answer" in
        [Yy]|[Yy][Ee][Ss])
            if as_admin nmcli connection add type ethernet con-name "$EXEGIN_CONNECTION" match.driver rndis_host \
                ipv4.method manual ipv4.addresses 192.168.238.1/24 ipv4.never-default yes ipv6.method disabled; then
                say "  Added. Plug in the unit, wait a minute, then: ping -c 3 192.168.238.2"
            else
                say "  It couldn't be added (see above). SETUP.md, Exegin, has the command to run yourself."
            fi ;;
        *) say "  Skipped. Running this installer again offers it again." ;;
    esac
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
