#!/usr/bin/env python3
"""
installer_window.py -- the Zigbee platform interop tests' installer window.

Stage 2 of the installer. Double-clicking "Install" (Install-Windows.cmd on Windows)
first makes sure Python, Git and Wireshark are on this PC, then opens this
window, which takes the user through:

  1. This PC      what was found (Python, Git, SSH, Wireshark)
  2. Access       this PC's deploy key (read-only access to the private
                  repo): shown to send to the repo's owner, then checked
  3. Download     the repo, and its own Python environment (.venv) with
                  the project's packages
  4. Lab settings the Home Assistant login and the sniffer's port, written
                  to zigbee_test_config.json
  5. Checks       doctor's checks, and its fixes
  6. Finish       a "Zigbee Tests" shortcut on the desktop; the setup window

Standard library only: it runs before the project's packages are installed.
Running it again is safe: each step checks what's already done.

For testing, these environment variables change where it works:
  ZIGBEE_INSTALL_DIR  the repo folder (default ~/lab-tools/platform_test_automation)
  ZIGBEE_SSH_DIR      the key, SSH settings and known_hosts (default ~/.ssh)
  ZIGBEE_REPO_URL     what to clone (default the private repo, via the deploy key)
  ZIGBEE_PREVIEW      if set, a look-around mode: Next works on the Access
                      page without access, and the shortcut goes into the
                      install folder's parent, not the desktop
"""
import json
import os
import queue
import re
import shutil
import socket
import subprocess
import sys
import threading

MIN_PYTHON = (3, 10)
REPO_ALIAS = "github-zigbee-tests"
REPO_PATH = "gursharkkhatra/platform_test_automation.git"
KEY_NAME = "zigbee_tests_deploy"
# GitHub's published SSH host key (docs.github.com, "GitHub's SSH key
# fingerprints"), so the first connection needs no "trust this host?" answer.
GITHUB_HOST_KEY = "github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl"
SNIFFER_HINT = re.compile(r"nrf|sniffer|802\.15\.4|J-?Link", re.I)
DOCTOR_LINE = re.compile(r"^\s*\[(PASS|WARN|FAIL|SKIP|FIXED)\]\s+(.*)$")


def windows():
    return sys.platform == "win32"


def install_script():
    """This OS's installer script, as people see it named."""
    if windows():
        return "Install-Windows.cmd"
    return "Install-Mac.command" if sys.platform == "darwin" else "Install-Linux.sh"


def preview():
    return bool(os.environ.get("ZIGBEE_PREVIEW"))


# --------------------------------------------------------------------------
# Where things go
# --------------------------------------------------------------------------

REPO_FOLDER = "platform_test_automation"
_chosen_install_dir = None  # set on the Download page


def default_install_dir():
    return os.path.join(os.path.expanduser("~"), "lab-tools", REPO_FOLDER)


def location_file():
    """Where the installer records the folder the tests went into, for its
    next run and for the uninstallers (which read the same file)."""
    if windows():
        base = os.environ.get("APPDATA") or os.path.expanduser("~")
        return os.path.join(base, "ZigbeeTests", "install_location.txt")
    return os.path.join(os.path.expanduser("~"), ".config", "zigbee-tests", "install_location")


def remembered_install_dir():
    try:
        with open(location_file(), encoding="utf-8") as f:
            return f.read().strip() or None
    except OSError:
        return None


def remember_install_dir(path):
    if os.environ.get("ZIGBEE_INSTALL_DIR"):
        return  # a preview or test run: never touch this PC's real record
    os.makedirs(os.path.dirname(location_file()), exist_ok=True)
    with open(location_file(), "w", encoding="utf-8") as f:
        f.write(path + "\n")


def install_dir():
    """The tests' folder: the one chosen on the Download page, else
    ZIGBEE_INSTALL_DIR, else the one remembered from an earlier install,
    else ~/lab-tools/platform_test_automation."""
    return (_chosen_install_dir or os.environ.get("ZIGBEE_INSTALL_DIR") or remembered_install_dir()
            or default_install_dir())


def set_install_dir(path):
    global _chosen_install_dir
    _chosen_install_dir = path


# A folder a cloud service syncs: its thousands of small files (.venv, .git)
# slow syncing and can be locked mid-update (SETUP Step 2).
_SYNCED = re.compile(r"onedrive|icloud|mobile documents|dropbox|google ?drive", re.I)


def location_problems(path):
    """(problem, warning) for installing the tests at `path`: a problem
    stops it (None if fine); a warning asks first (None if none)."""
    if not path or not os.path.isabs(path):
        return "Give a full path (or use Browse...).", None
    if os.path.isfile(path):
        return "That's a file, not a folder.", None
    if os.path.isdir(path) and not os.path.isdir(os.path.join(path, ".git")) and os.listdir(path):
        return ("That folder already has other files in it. Pick an empty or new folder (Browse... adds "
                f"\"{REPO_FOLDER}\" to the folder you pick)."), None
    home = os.path.expanduser("~")
    synced_home = [os.path.join(home, "Documents"), os.path.join(home, "Desktop")]
    if _SYNCED.search(path) or any(os.path.normcase(path).startswith(os.path.normcase(d) + os.sep)
                                   for d in synced_home):
        return None, ("That folder may be synced by a cloud service (OneDrive, iCloud, Dropbox...). Syncing "
                      "the tests' many small files is slow and can block updates. Use it anyway?")
    return None, None


def ssh_dir():
    return os.environ.get("ZIGBEE_SSH_DIR") or os.path.join(os.path.expanduser("~"), ".ssh")


def repo_url():
    return os.environ.get("ZIGBEE_REPO_URL") or f"git@{REPO_ALIAS}:{REPO_PATH}"


def key_path():
    return os.path.join(ssh_dir(), KEY_NAME)


def ssh_config_path():
    return os.path.join(ssh_dir(), "config")


def known_hosts_path():
    return os.path.join(ssh_dir(), "known_hosts")


def venv_python(gui=False):
    """The repo's own Python (pythonw on Windows for a window with no console)."""
    if windows():
        return os.path.join(install_dir(), ".venv", "Scripts", "pythonw.exe" if gui else "python.exe")
    return os.path.join(install_dir(), ".venv", "bin", "python")


def _fwd(path):
    return path.replace("\\", "/")


def _read(path):
    """A text file's contents, or "" if it doesn't exist."""
    if not os.path.exists(path):
        return ""
    with open(path, encoding="utf-8") as f:
        return f.read()


# --------------------------------------------------------------------------
# 1. This PC
# --------------------------------------------------------------------------

def _version_of(cmd):
    try:
        out = subprocess.run(cmd, capture_output=True, text=True, timeout=20)
        return (out.stdout or out.stderr).strip().splitlines()[0]
    except (OSError, subprocess.SubprocessError, IndexError):
        return None


def find_tshark():
    found = shutil.which("tshark")
    if found:
        return found
    if windows():
        candidates = [os.path.join(os.environ.get(v, ""), "Wireshark", "tshark.exe")
                      for v in ("ProgramFiles", "ProgramFiles(x86)")]
    elif sys.platform == "darwin":
        candidates = ["/Applications/Wireshark.app/Contents/MacOS/tshark"]
    else:
        candidates = ["/usr/bin/tshark", "/usr/local/bin/tshark"]
    return next((c for c in candidates if os.path.exists(c)), None)


def find_tools():
    """What this PC has: {name: (found, detail)}. Python, Git and SSH are needed."""
    v = sys.version_info
    git, ssh, tshark = shutil.which("git"), shutil.which("ssh"), find_tshark()
    return {
        "Python": (v[:2] >= MIN_PYTHON, f"{v.major}.{v.minor}.{v.micro} ({sys.executable})"),
        "Git": (bool(git), _version_of([git, "--version"]) if git else "not found"),
        "SSH": (bool(ssh), ssh or "not found"),
        "Wireshark (tshark)": (bool(tshark), tshark or "not found: captures and the channel scan need it"),
    }


# --------------------------------------------------------------------------
# 2. Access: the deploy key
# --------------------------------------------------------------------------

def ensure_key():
    """Makes this PC's key pair if it doesn't exist yet; returns the public key line."""
    os.makedirs(ssh_dir(), exist_ok=True)
    if not os.path.exists(key_path()):
        subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-C",
                        f"zigbee-tests-{socket.gethostname()}", "-f", key_path()],
                       check=True, capture_output=True, text=True)
    with open(key_path() + ".pub", encoding="utf-8") as f:
        return f.read().strip()


# The tests' repo owner's address, kept in the (private) tests' repo, not in
# this public installer (tester, 2026-12-09). Before the download it isn't
# here yet, so the Access page asks for it.
OWNER_FILE = "repo_owner_email.txt"


def known_owner_email():
    """The owner's address from a copy of the tests already on this PC, or ''."""
    try:
        with open(os.path.join(install_dir(), OWNER_FILE), encoding="utf-8") as f:
            return f.readline().strip()
    except OSError:
        return ""


def key_email(public_key):
    """(subject, body): an email asking the owner to add this PC's key."""
    host = socket.gethostname()
    subject = f"Please add the Zigbee tests' deploy key for {host}"
    body = (f"Hi,\n\nPlease add this PC's key to {expected_repo()} (Settings > Deploy keys > Add deploy key), "
            f"with the title {host} and \"Allow write access\" left unticked:\n\n{public_key}\n\nThanks")
    return subject, body


def key_email_text(owner, public_key):
    """The whole email as text, to copy into any mail app or message."""
    subject, body = key_email(public_key)
    return f"To: {owner.strip() or '(the tests repo owner)'}\nSubject: {subject}\n\n{body}\n"


def key_email_url(owner, public_key):
    """A mailto: link: the same email, opened in this computer's mail app."""
    from urllib.parse import quote
    subject, body = key_email(public_key)
    return f"mailto:{owner.strip()}?subject={quote(subject, safe='')}&body={quote(body, safe='')}"


def open_url(url):
    """Opens a link (mailto: too) with this computer's own app; False if none would."""
    try:
        if windows():
            os.startfile(url)
            return True
        opener = "open" if sys.platform == "darwin" else shutil.which("xdg-open")
        return bool(opener) and subprocess.run([opener, url], capture_output=True, timeout=30).returncode == 0
    except (OSError, subprocess.TimeoutExpired):
        return False


def ensure_ssh_settings():
    """Adds this repo's entry to the SSH settings, and GitHub's host key to
    known_hosts, unless they're there already. Returns what it changed."""
    changed = []
    config = _read(ssh_config_path())
    if not re.search(rf"^\s*Host\s+{REPO_ALIAS}\s*$", config, re.M):
        block = (f"\nHost {REPO_ALIAS}\n  HostName github.com\n  User git\n"
                 f"  IdentityFile \"{_fwd(key_path())}\"\n  IdentitiesOnly yes\n")
        with open(ssh_config_path(), "a", encoding="utf-8") as f:
            f.write(("" if config.endswith("\n") or not config else "\n") + block)
        changed.append("SSH settings")
    hosts = _read(known_hosts_path())
    if GITHUB_HOST_KEY.split(" ", 1)[1] not in hosts:
        with open(known_hosts_path(), "a", encoding="utf-8") as f:
            f.write(("" if hosts.endswith("\n") or not hosts else "\n") + GITHUB_HOST_KEY + "\n")
        changed.append("GitHub's host key")
    return changed


def ssh_args():
    """SSH with this installer's settings files, never stopping to ask."""
    return [shutil.which("ssh") or "ssh", "-F", ssh_config_path(), "-o", f"UserKnownHostsFile={known_hosts_path()}",
            "-o", "BatchMode=yes", "-o", "ConnectTimeout=15"]


def git_ssh_command():
    """The same SSH, as Git wants it (one line, run by Git's shell)."""
    args = ssh_args()
    return " ".join(f'"{_fwd(a)}"' if (" " in a or "\\" in a) else a for a in args)


def expected_repo():
    """'owner/name' of the repo being installed, from repo_url()."""
    path = "/".join(re.split(r"[:/]", repo_url().rstrip("/"))[-2:])
    return path[:-len(".git")] if path.endswith(".git") else path


def access_message(output, returncode, expected=None):
    """(ok, what to tell the user) from `ssh -T git@github-zigbee-tests`.

    A deploy key works for one repo only, and GitHub greets it by that
    repo's name ("Hi owner/name!"). Any repo's deploy key passes `ssh -T`,
    so the name is checked too (2026-12-02: a Mac's key was added to the
    installer's repo, Check access said OK, and the download failed)."""
    expected = expected or expected_repo()
    if "successfully authenticated" in output:
        greeted = re.search(r"Hi ([^!\s]+)!", output)
        name = greeted.group(1) if greeted else ""
        if "/" in name and name.lower() != expected.lower():
            return False, (f"GitHub knows this PC's key, but it was added to the {name} repo, not to "
                           f"{expected}. Ask the repo's owner to delete it from {name} (Settings > Deploy keys) "
                           f"and add it to {expected} the same way, then press Check access again.")
        return True, "Access works: this PC can download the repo."
    if "Permission denied" in output:
        return False, ("GitHub doesn't recognise this PC's key yet. Check the repo's owner has added it "
                       "(Settings > Deploy keys), then try again.")
    if "Host key verification failed" in output or "REMOTE HOST IDENTIFICATION" in output:
        return False, ("GitHub's host key didn't match the one expected. Don't continue: tell the repo's "
                       "owner, as this can mean the connection isn't really to GitHub.")
    if "Could not resolve" in output or "timed out" in output or "Connection refused" in output:
        return False, "Couldn't reach GitHub. Check this PC is on a network with internet access."
    return False, f"Unexpected answer (exit {returncode}): {output.strip()[:300]}"


def check_access():
    proc = subprocess.run(ssh_args() + ["-T", f"git@{REPO_ALIAS}"], capture_output=True, text=True, timeout=60)
    return access_message(proc.stdout + proc.stderr, proc.returncode)


# --------------------------------------------------------------------------
# 3. Download and set up
# --------------------------------------------------------------------------

def _stream(cmd, log, cwd=None, env=None):
    """Runs cmd, sending each output line to log(); raises if it fails."""
    log("> " + " ".join(os.path.basename(cmd[0]) if i == 0 else c for i, c in enumerate(cmd)))
    proc = subprocess.Popen(cmd, cwd=cwd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            stdin=subprocess.DEVNULL, text=True, encoding="utf-8", errors="replace")
    for line in proc.stdout:
        if line.strip():
            log("  " + line.rstrip())
    if proc.wait() != 0:
        raise RuntimeError(f"'{os.path.basename(cmd[0])}' failed (exit {proc.returncode}); see above.")


# The Download page shows these as "Step n of 3" with a bar that fills a
# third at a time: an endless busy bar looked stuck at 5% on a Pi
# (tester, 2026-12-15), even after it had finished.
INSTALL_STEPS = ("Downloading the tests", "Setting up their Python environment", "Installing their Python packages")


def install(log, step=lambda n, text: None):
    """Downloads (or updates) the repo, then sets up its .venv and packages.
    step(n, text) is called as each of INSTALL_STEPS starts (n from 1)."""
    target = install_dir()
    env = dict(os.environ, GIT_SSH_COMMAND=git_ssh_command())
    git = shutil.which("git") or "git"
    step(1, INSTALL_STEPS[0])
    if os.path.isdir(os.path.join(target, ".git")):
        log(f"The repo is already in {target}: updating it.")
        _stream([git, "-C", target, "pull", "--ff-only"], log, env=env)
    else:
        log(f"Downloading the repo into {target}.")
        os.makedirs(os.path.dirname(target), exist_ok=True)
        _stream([git, "clone", repo_url(), target], log, env=env)
    # Later pulls (the setup window's Update button) use the same SSH.
    subprocess.run([git, "-C", target, "config", "core.sshCommand", git_ssh_command()], check=True)
    remember_install_dir(target)  # for the next install and the uninstaller
    step(2, INSTALL_STEPS[1])
    if not os.path.exists(venv_python()):
        log("Setting up the repo's own Python environment (.venv).")
        _stream([sys.executable, "-m", "venv", os.path.join(target, ".venv")], log)
    step(3, INSTALL_STEPS[2])
    log("Installing the project's Python packages.")
    # --prefer-binary: an older ready-built package rather than a source
    # build of a newer one (bcrypt 5.1.0 had no Intel-Mac build, 2026-12-01).
    _stream([venv_python(), "-m", "pip", "install", "--disable-pip-version-check", "--prefer-binary", "-r",
             os.path.join(target, "requirements.txt")], log)
    log("Done.")


# --------------------------------------------------------------------------
# 4. Lab settings
# --------------------------------------------------------------------------

SETTINGS = (  # (key in the form, config section, config key, default)
    ("host", "home_assistant", "host", ""),
    ("ssh_port", "home_assistant", "ssh_port", "22222"),
    ("ssh_username", "home_assistant", "ssh_username", "root"),
    ("ssh_password", "home_assistant", "ssh_password", ""),
    ("sniffer_port", "sniffer", "interface", ""),
    ("inventory", "inventory", "path", ""),
)


def config_path():
    return os.path.join(install_dir(), "zigbee_test_config.json")


def _load_config():
    path = config_path() if os.path.exists(config_path()) else os.path.join(
        install_dir(), "zigbee_test_config.example.json")
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def read_settings():
    """The form's starting values: the config file's, else the defaults
    (a template's REPLACE_ME counts as empty)."""
    config = _load_config()
    values = {}
    for key, section, name, default in SETTINGS:
        value = (config.get(section) or {}).get(name)
        values[key] = default if value in (None, "") or "REPLACE_ME" in str(value) else str(value)
    return values


# Under each Lab settings field: where its value comes from (tester,
# 2026-12-10). SETUP.md, Step 3, says more.
SETTINGS_HINTS = {
    "host": "The Home Assistant host's IP address, e.g. 192.168.1.5. On the host's screen: type network info "
            "at the ha > prompt; or in Home Assistant: Settings > System > Network.",
    "ssh_port": "The Terminal & SSH add-on's port: its Configuration tab > Network (the lab uses 22222).",
    "ssh_username": "root, the Terminal & SSH add-on's user.",
    "ssh_password": "The one set on the Terminal & SSH add-on's Configuration tab. Ask the lab for it in person "
                    "or by direct message.",
}


def settings_problems(values):
    problems = []
    if not values["host"].strip():
        problems.append("the Home Assistant address")
    if not values["ssh_port"].strip().isdigit():
        problems.append("the SSH port (a number)")
    if not values["ssh_username"].strip():
        problems.append("the SSH user name")
    if not values["ssh_password"]:
        problems.append("the SSH password")
    return problems


def write_settings(values):
    """Writes the form into zigbee_test_config.json (made from the template
    the first time), keeping every other setting as it is."""
    config = _load_config()
    for key, section, name, _ in SETTINGS:
        value = values.get(key, "")
        if key in ("inventory", "sniffer_port") and not value.strip():
            continue  # optional: left as it was (doctor asks for the port later)
        if key == "ssh_port":
            value = int(value.strip())
        elif key != "ssh_password":  # a password is kept exactly as typed
            value = value.strip()
        config.setdefault(section, {})[name] = value
    sniffer = config.setdefault("sniffer", {})
    if "REPLACE_ME" in str(sniffer.get("channel", "")):
        sniffer["channel"] = 15  # any channel: doctor sets Z2M's later
    with open(config_path(), "w", encoding="utf-8") as f:
        json.dump(config, f, indent=2)
        f.write("\n")


NORDIC_USB_VENDOR = 0x1915  # the nRF52840 dongle's USB vendor ID


def serial_ports():
    """[(port, description, USB vendor ID or None)] from the repo's Python
    (pyserial is installed there)."""
    code = ("from serial.tools import list_ports\n"
            "for p in sorted(list_ports.comports()):\n"
            "    print(p.device + '\\t' + (p.description or '') + '\\t' + str(p.vid or ''))")
    try:
        out = subprocess.run([venv_python(), "-c", code], capture_output=True, text=True, timeout=30).stdout
    except (OSError, subprocess.SubprocessError):
        return []
    ports = []
    for line in out.splitlines():
        if line.strip():
            device, desc, vid = (line.split("\t") + ["", ""])[:3]
            ports.append((device, desc, int(vid) if vid.isdigit() else None))
    return ports


def likely_sniffer(ports):
    """The sniffer's port if exactly one port looks like it: Nordic's USB
    vendor ID (its name is often just "USB Serial Device"), else a name
    such as "nRF Sniffer". The J-Link of a Silicon Labs board never counts."""
    nordic = [p[0] for p in ports if len(p) > 2 and p[2] == NORDIC_USB_VENDOR]
    if len(nordic) == 1:
        return nordic[0]
    named = [p[0] for p in ports if SNIFFER_HINT.search(p[1]) and "jlink" not in p[1].lower().replace("-", "")]
    return named[0] if len(named) == 1 else None


# --------------------------------------------------------------------------
# 5. Checks
# --------------------------------------------------------------------------

def parse_doctor_line(line):
    """('PASS'|'WARN'|..., text) for a doctor result line, else None."""
    m = DOCTOR_LINE.match(line)
    return (m.group(1), m.group(2)) if m else None


def run_doctor(log, fix=False):
    """Runs doctor in the repo with its own Python; returns {status: count}.
    With fix, doctor makes every fix it can; one that would need typing
    simply reports that it couldn't."""
    counts = {}

    def collect(line):
        parsed = parse_doctor_line(line)
        if parsed:
            counts[parsed[0]] = counts.get(parsed[0], 0) + 1
        log(line)
    cmd = [venv_python(), "doctor.py", "--no-color"] + (["--fix-all"] if fix else [])
    try:
        _stream(cmd, collect, cwd=install_dir())
    except RuntimeError:
        pass  # doctor exits 1 when there are FAILs: the lines say which
    return counts


# --------------------------------------------------------------------------
# 6. Finish
# --------------------------------------------------------------------------

def desktop_dir():
    if preview():
        return os.path.join(os.path.dirname(install_dir()), "Desktop (preview)")
    if windows():
        out = subprocess.run(["powershell", "-NoProfile", "-Command", "[Environment]::GetFolderPath('Desktop')"],
                             capture_output=True, text=True)
        if out.stdout.strip():
            return out.stdout.strip()
    return os.path.join(os.path.expanduser("~"), "Desktop")


def mac_launcher_text(repo, python):
    """The desktop "Zigbee Tests.command" on a Mac. test_setup_gui.py writes
    the same text over an older launcher (refresh_mac_launcher), so keep the
    two in step."""
    return (f"#!/bin/bash\ncd \"{repo}\" && exec /bin/bash ./run_in_terminal.sh --no-wait "
            f"\"{python}\" test_setup_gui.py\n")


def shortcut_plan():
    """(file to create, how) for the "Zigbee Tests" desktop shortcut on this OS."""
    repo, gui = install_dir(), os.path.join(install_dir(), "test_setup_gui.py")
    if windows():
        return os.path.join(desktop_dir(), "Zigbee Tests.lnk"), {"target": venv_python(gui=True), "args": gui,
                                                                 "cwd": repo}
    if sys.platform == "darwin":
        # Through run_in_terminal.sh, which closes this Terminal window once
        # the setup window is closed (it stayed at "[Process completed]").
        return os.path.join(desktop_dir(), "Zigbee Tests.command"), {
            "text": mac_launcher_text(repo, venv_python())}
    return os.path.join(desktop_dir(), "zigbee-tests.desktop"), {
        "text": ("[Desktop Entry]\nType=Application\nName=Zigbee Tests\nComment=Zigbee platform interop tests\n"
                 f"Exec=\"{venv_python()}\" \"{gui}\"\nPath={repo}\nTerminal=false\n")}


def make_shortcut():
    path, how = shortcut_plan()
    os.makedirs(os.path.dirname(path), exist_ok=True)
    if windows():
        ps = ("$s = (New-Object -ComObject WScript.Shell).CreateShortcut($env:ZT_LNK); "
              "$s.TargetPath = $env:ZT_TARGET; $s.Arguments = '\"' + $env:ZT_ARGS + '\"'; "
              "$s.WorkingDirectory = $env:ZT_CWD; $s.Description = 'Zigbee platform interop tests'; $s.Save()")
        env = dict(os.environ, ZT_LNK=path, ZT_TARGET=how["target"], ZT_ARGS=how["args"], ZT_CWD=how["cwd"])
        subprocess.run(["powershell", "-NoProfile", "-Command", ps], env=env, check=True, capture_output=True)
    else:
        with open(path, "w", encoding="utf-8") as f:
            f.write(how["text"])
        os.chmod(path, 0o755)
    return path


def open_folder(path):
    """Shows a folder in the OS's file manager."""
    if windows():
        os.startfile(path)
    else:
        subprocess.Popen(["open" if sys.platform == "darwin" else "xdg-open", path])


def open_setup_window():
    kwargs = {"creationflags": subprocess.DETACHED_PROCESS} if windows() else {"start_new_session": True}
    subprocess.Popen([venv_python(gui=True), "test_setup_gui.py"], cwd=install_dir(), **kwargs)


# --------------------------------------------------------------------------
# The window
# --------------------------------------------------------------------------

STEPS = ("This PC", "Access", "Download", "Lab settings", "Checks", "Finish")


class InstallerWindow:
    def __init__(self, root):
        import tkinter as tk
        from tkinter import ttk
        self.tk, self.ttk = tk, ttk
        self.root = root
        root.title("Zigbee Platform Interop Tests - Installer" + (" (PREVIEW)" if preview() else ""))
        root.minsize(760, 560)
        self.events = queue.Queue()  # work threads -> the window
        self.done = [False] * len(STEPS)
        self.page = 0

        outer = ttk.Frame(root, padding=12)
        outer.pack(fill="both", expand=True)
        outer.columnconfigure(1, weight=1)
        outer.rowconfigure(0, weight=1)
        side = ttk.Frame(outer, padding=(0, 0, 12, 0))
        side.grid(row=0, column=0, sticky="ns")
        self.step_labels = []
        for i, name in enumerate(STEPS):
            label = ttk.Label(side, text=f"   {i + 1}. {name}", font=("TkDefaultFont", 10))
            label.pack(anchor="w", pady=3)
            self.step_labels.append(label)
        self.body = ttk.Frame(outer)
        self.body.grid(row=0, column=1, sticky="nsew")
        nav = ttk.Frame(outer)
        nav.grid(row=1, column=0, columnspan=2, sticky="ew", pady=(10, 0))
        nav.columnconfigure(0, weight=1)
        self.back_button = ttk.Button(nav, text="< Back", command=lambda: self.show(self.page - 1))
        self.back_button.grid(row=0, column=1, padx=4)
        self.next_button = ttk.Button(nav, text="Next >", command=self._next)
        self.next_button.grid(row=0, column=2)
        self.builders = [self._page_pc, self._page_access, self._page_download, self._page_settings,
                         self._page_checks, self._page_finish]
        root.after(100, self._poll)
        self.show(0)

    # --- frame ------------------------------------------------------------

    def show(self, page):
        self.page = max(0, min(page, len(STEPS) - 1))
        for w in self.body.winfo_children():
            w.destroy()
        for i, label in enumerate(self.step_labels):
            mark = "✓" if self.done[i] else ("▶" if i == self.page else " ")
            label.configure(text=f"{mark}  {i + 1}. {STEPS[i]}",
                            font=("TkDefaultFont", 10, "bold" if i == self.page else "normal"))
        self.back_button.configure(state="normal" if self.page else "disabled")
        self.next_button.configure(text="Next >", state="disabled", command=self._next)
        self.builders[self.page]()
        if self.done[self.page] and self.page < len(STEPS) - 1:
            self.next_button.configure(state="normal")  # done earlier: no need to redo it

    def complete(self, enable_next=True):
        self.done[self.page] = True
        self.step_labels[self.page].configure(text=f"✓  {self.page + 1}. {STEPS[self.page]}")
        if enable_next:
            self.next_button.configure(state="normal")

    def _next(self):
        if self.page == 3 and not self._save_settings():
            return
        self.show(self.page + 1)

    def heading(self, text, intro):
        ttk = self.ttk
        ttk.Label(self.body, text=text, font=("TkDefaultFont", 14, "bold")).pack(anchor="w")
        ttk.Label(self.body, text=intro, wraplength=560, justify="left").pack(anchor="w", pady=(4, 10))

    def log_box(self, height=12):
        box = self.tk.Text(self.body, height=height, wrap="word", font=("Consolas", 9))
        box.pack(fill="both", expand=True, pady=(8, 0))
        for tag, colour in (("PASS", "#1a7f37"), ("FIXED", "#1a7f37"), ("WARN", "#9a6700"), ("FAIL", "#cf222e")):
            box.tag_configure(tag, foreground=colour)
        box.configure(state="disabled")
        return box

    def write(self, box, line):
        box.configure(state="normal")
        parsed = parse_doctor_line(line)
        box.insert("end", line + "\n", parsed[0] if parsed else ())
        box.see("end")
        box.configure(state="disabled")

    def run_in_background(self, work, on_done):
        """work(log) runs off the window's thread; log lines and the result
        come back through the queue (Tk mustn't be touched from a thread)."""
        def target():
            try:
                result = work(lambda line: self.events.put(("log", line)))
                self.events.put(("done", (on_done, True, result)))
            except Exception as e:  # shown to the user, never lost
                self.events.put(("log", f"ERROR: {e}"))
                self.events.put(("done", (on_done, False, e)))
        threading.Thread(target=target, daemon=True).start()

    def _poll(self):
        try:
            while True:
                kind, payload = self.events.get_nowait()
                if kind == "log" and getattr(self, "current_log", None) is not None:
                    try:
                        self.write(self.current_log, payload)
                    except self.tk.TclError:
                        pass  # the page was left meanwhile
                elif kind == "call":
                    try:
                        payload()  # a change to the page, made on Tk's thread
                    except self.tk.TclError:
                        pass  # the page was left meanwhile
                elif kind == "done":
                    on_done, ok, result = payload
                    on_done(ok, result)
        except queue.Empty:
            pass
        self.root.after(100, self._poll)

    # --- 1. This PC ---------------------------------------------------------

    def _page_pc(self):
        ttk = self.ttk
        self.heading("This PC", "The installer found the following. Python, Git and SSH are needed; "
                                "Wireshark is needed for packet captures.")
        grid = ttk.Frame(self.body)
        grid.pack(anchor="w")
        tools = find_tools()
        for row, (name, (ok, detail)) in enumerate(tools.items()):
            ttk.Label(grid, text="✓" if ok else "✗", foreground="#1a7f37" if ok else "#cf222e").grid(
                row=row, column=0, padx=(0, 6), sticky="w")
            ttk.Label(grid, text=name, font=("TkDefaultFont", 10, "bold")).grid(row=row, column=1, sticky="w")
            ttk.Label(grid, text=detail, wraplength=430).grid(row=row, column=2, sticky="w", padx=10, pady=2)
        ttk.Label(self.body, text=f"The tests will be installed in:\n{install_dir()}\n(you can pick another "
                                  f"folder on the Download page)", justify="left").pack(anchor="w", pady=(14, 0))
        if os.environ.get("ZIGBEE_RELOGIN") == "1":
            ttk.Label(self.body, foreground="#9a6700", wraplength=560, justify="left",
                      text="You've just been allowed to use serial ports. That takes effect when you next log "
                           "in: carry on here, then log out and back in (or restart) before using the sniffer or "
                           "a serial DUT. Until then the Lab settings page may list no ports, and the checks may "
                           "say a port won't open.").pack(anchor="w", pady=(14, 0))
        needed_ok = all(tools[n][0] for n in ("Python", "Git", "SSH"))
        if needed_ok:
            self.complete()
        else:
            ttk.Label(self.body, foreground="#cf222e", wraplength=560, justify="left",
                      text=f"Something needed is missing. Close this window and run {install_script()} again: "
                           "it installs what's missing.").pack(anchor="w", pady=(14, 0))

    # --- 2. Access ----------------------------------------------------------

    def _page_access(self):
        tk, ttk = self.tk, self.ttk
        self.heading("Access to the repo",
                     f"The tests' repo, {expected_repo()}, is private (it's not the installer's repo). This PC "
                     "gets its own key, which can only read it: no GitHub account is needed. Send the key below "
                     "to the repo's owner (Email it to the owner... writes the email). They add it on GitHub (that repo > Settings > Deploy keys > Add deploy "
                     "key, with this PC's name as the title and \"Allow write access\" left unticked). Then press "
                     "Check access.")
        try:
            had_key = os.path.exists(key_path())
            public_key = ensure_key()
            ensure_ssh_settings()
        except Exception as e:
            ttk.Label(self.body, text=f"Couldn't make this PC's key: {e}", foreground="#cf222e",
                      wraplength=560).pack(anchor="w")
            return
        box = tk.Text(self.body, height=3, wrap="char", font=("Consolas", 9))
        box.insert("1.0", public_key)
        box.configure(state="disabled")
        box.pack(fill="x")
        row = ttk.Frame(self.body)
        row.pack(anchor="w", pady=8)

        def copy():
            self.root.clipboard_clear()
            self.root.clipboard_append(public_key)
            self.access_status.configure(text="Copied. Paste it into an email or message to the repo's owner.",
                                         foreground="")
        def email():
            owner = known_owner_email() or getattr(self, "owner_email", "")
            if not owner:
                from tkinter import simpledialog
                owner = simpledialog.askstring(
                    "The repo's owner", "The tests' repo owner's email address (ask the lab if you don't know it; "
                    "leave it blank to fill it in yourself):", parent=self.root)
                if owner is None:  # Cancel
                    return
                owner = self.owner_email = owner.strip()
            self._show_key_email(owner, public_key)
        ttk.Button(row, text="Copy key", command=copy).pack(side="left")
        ttk.Button(row, text="Email it to the owner...", command=email).pack(side="left", padx=(8, 0))
        check = ttk.Button(row, text="Check access", command=lambda: self._check_access(check))
        check.pack(side="left", padx=8)
        self.access_status = ttk.Label(self.body, text="", wraplength=560, justify="left")
        self.access_status.pack(anchor="w")
        if os.path.isdir(os.path.join(install_dir(), ".git")):
            self.access_status.configure(text="The repo is already on this PC. Check access to make sure updates "
                                              "will work, or press Next.")
            self.complete()
        elif preview():
            self.access_status.configure(text="(Preview: Next works without access.)", foreground="gray")
            self.next_button.configure(state="normal")
            return
        # A key made before (e.g. installing again without uninstalling)
        # may be on GitHub already: check now, so there's nothing to send
        # (tester, 2026-12-09). A key just made can't be, so it isn't checked.
        if had_key:
            self._check_access(check, auto=True)

    def _show_key_email(self, owner, public_key):
        """The email to the owner, shown to copy into any mail app or
        message (tester, 2026-12-09: not everyone wants their mail app
        opened), or opened in this computer's mail app."""
        import tkinter as tk
        from tkinter import ttk
        text = key_email_text(owner, public_key)
        win = tk.Toplevel(self.root)
        win.title("Email to the repo's owner")
        win.transient(self.root)
        ttk.Label(win, text="Copy this into an email or message to the tests' repo owner, or open it in your "
                            "mail app. Once they've added the key, press Check access.",
                  wraplength=560, justify="left").pack(anchor="w", padx=12, pady=(12, 6))
        box = tk.Text(win, width=80, height=14, wrap="word")
        box.insert("1.0", text)
        box.configure(state="disabled")
        box.pack(fill="both", expand=True, padx=12)
        note = ttk.Label(win, text="", wraplength=560, justify="left")
        buttons = ttk.Frame(win)
        buttons.pack(anchor="w", padx=12, pady=8)
        note.pack(anchor="w", padx=12, pady=(0, 12))

        def copy():
            win.clipboard_clear()
            win.clipboard_append(text)
            note.configure(text="Copied: paste it into an email or message.", foreground="")

        def mail_app():
            if open_url(key_email_url(owner, public_key)):
                note.configure(text="Your mail app has the email: press Send there.", foreground="")
            else:
                note.configure(text="No mail app opened: press Copy email and paste it into one.",
                               foreground="#9a6700")

        ttk.Button(buttons, text="Copy email", command=copy).pack(side="left")
        ttk.Button(buttons, text="Open in my mail app", command=mail_app).pack(side="left", padx=8)
        ttk.Button(buttons, text="Close", command=win.destroy).pack(side="left")
        return win

    def _check_access(self, button, auto=False):
        """Checks the key reads the repo. `auto` (the page's own check when
        it opens): a key that isn't on GitHub yet, or no network, isn't
        reported, as the page's instructions already say what to do; a key
        on the wrong repo, or a wrong host key, still is."""
        button.configure(state="disabled")
        before = (self.access_status.cget("text"), self.access_status.cget("foreground"))
        self.access_status.configure(text="Checking whether GitHub already knows this PC's key..." if auto
                                     else "Checking...", foreground="")

        def done(ok, result):
            if not button.winfo_exists():
                return  # the page was left while checking
            button.configure(state="normal")
            good, message = result if ok else (False, f"Couldn't check: {result}")
            if auto and not good and not ("added to the" in message or "host key" in message):
                self.access_status.configure(text=before[0], foreground=before[1])
                return
            if auto and good:
                message = "This PC's key is already on GitHub: access works. Press Next."
            self.access_status.configure(text=message, foreground="#1a7f37" if good else "#cf222e")
            if good:
                self.complete()
        self.current_log = None
        self.run_in_background(lambda log: check_access(), done)

    # --- 3. Download ----------------------------------------------------------

    def _page_download(self):
        tk, ttk = self.tk, self.ttk
        self.heading("Download and set up",
                     "Downloads the tests into the folder below (or updates them if they're there), then sets "
                     "up their own Python environment with the packages they need. This takes a few minutes. "
                     "The suggested folder is fine for most PCs.")
        row = ttk.Frame(self.body)
        row.pack(fill="x", pady=(0, 8))
        ttk.Label(row, text="Install the tests in:").pack(side="left")
        folder = tk.StringVar(value=install_dir())
        entry = ttk.Entry(row, textvariable=folder, width=60)
        entry.pack(side="left", fill="x", expand=True, padx=6)

        def browse():
            from tkinter import filedialog
            parent = filedialog.askdirectory(title="Pick the folder to put the tests' folder in",
                                             initialdir=os.path.dirname(folder.get()) or os.path.expanduser("~"))
            if parent:
                folder.set(os.path.join(os.path.normpath(parent), REPO_FOLDER))
        browse_button = ttk.Button(row, text="Browse...", command=browse)
        browse_button.pack(side="left")
        status = ttk.Label(self.body, text="", foreground="#cf222e", wraplength=560, justify="left")
        status.pack(anchor="w")
        button = ttk.Button(self.body, text="Download and set up", command=lambda: start())
        button.pack(anchor="w")
        steps = len(INSTALL_STEPS)
        bar = ttk.Progressbar(self.body, mode="determinate", maximum=steps, value=0)
        bar.pack(fill="x", pady=(8, 0))
        step_label = ttk.Label(self.body, text="")
        step_label.pack(anchor="w")
        current = [0]
        self.current_log = self.log_box()

        def show_step(n, text):
            current[0] = n
            bar.configure(value=n - 1)
            step_label.configure(text=f"Step {n} of {steps}: {text}... (this can take a few minutes)")

        def start():
            from tkinter import messagebox
            path = os.path.normpath(os.path.expanduser(folder.get().strip())) if folder.get().strip() else ""
            problem, warning = location_problems(path)
            status.configure(text=problem or "")
            if problem:
                return
            if warning and not messagebox.askyesno("Install the tests in", warning):
                return
            earlier = remembered_install_dir()
            if (earlier and os.path.normcase(earlier) != os.path.normcase(path)
                    and os.path.isdir(os.path.join(earlier, ".git"))
                    and not messagebox.askyesno(
                        "Install the tests in",
                        f"The tests are already installed in\n{earlier}\n\nPut a second copy in\n{path}?\n\n"
                        "(To move them instead: say No, run the uninstaller, then install again.)")):
                return
            set_install_dir(path)
            folder.set(path)
            for widget in (button, entry, browse_button):
                widget.configure(state="disabled")
            self.back_button.configure(state="disabled")
            self.run_in_background(
                lambda log: install(log, step=lambda n, text: self.events.put(("call", lambda: show_step(n, text)))),
                finished)

        def finished(ok, result):
            self.back_button.configure(state="normal")
            if ok:
                bar.configure(value=steps)
                step_label.configure(text="Done: the tests are downloaded and set up.")
                self.complete()
            else:
                step_label.configure(text=f"Stopped at step {current[0] or 1} of {steps}: see the messages below.")
                for widget in (entry, browse_button):
                    widget.configure(state="normal")
                button.configure(state="normal", text="Try again")

    # --- 4. Lab settings ----------------------------------------------------

    def _page_settings(self):
        tk, ttk = self.tk, self.ttk
        self.heading("Lab settings",
                     "Ask the lab for the Home Assistant address and the password of its Terminal & SSH add-on. "
                     "Get the password in person or by direct message, never in a shared document. Plug in the "
                     "sniffer, then pick its port (Refresh after plugging it in).")
        values = read_settings()
        form = ttk.Frame(self.body)
        form.pack(anchor="w", fill="x")
        form.columnconfigure(1, weight=1)
        self.form = {}
        fields = (("host", "Home Assistant address"), ("ssh_port", "SSH port"), ("ssh_username", "SSH user name"),
                  ("ssh_password", "SSH password"))
        for n, (key, label) in enumerate(fields):
            row = 2 * n  # each field with its hint under it (tester, 2026-12-10)
            ttk.Label(form, text=label + ":").grid(row=row, column=0, sticky="w", pady=(3, 0))
            var = tk.StringVar(value=values[key])
            ttk.Entry(form, textvariable=var, show="•" if key == "ssh_password" else "", width=40).grid(
                row=row, column=1, sticky="w", padx=8, pady=(3, 0))
            ttk.Label(form, text=SETTINGS_HINTS[key], foreground="gray", font=("TkDefaultFont", 8),
                      wraplength=420, justify="left").grid(row=row + 1, column=1, columnspan=2, sticky="w", padx=8)
            self.form[key] = var
        ttk.Label(form, text="Sniffer port:").grid(row=8, column=0, sticky="w", pady=3)
        self.form["sniffer_port"] = tk.StringVar(value=values["sniffer_port"])
        combo = ttk.Combobox(form, textvariable=self.form["sniffer_port"], width=18)
        combo.grid(row=8, column=1, sticky="w", padx=8)
        ports_note = ttk.Label(form, foreground="gray", wraplength=520, justify="left")
        ports_note.grid(row=9, column=1, sticky="w", padx=8)

        def refresh():
            ports = serial_ports()
            combo.configure(values=[p[0] for p in ports])
            guess = likely_sniffer(ports)
            if guess and not self.form["sniffer_port"].get():
                self.form["sniffer_port"].set(guess)
            ports_note.configure(text="\n".join(f"{p[0]}  {p[1]}" + ("   <- the sniffer" if p[0] == guess else "")
                                                for p in ports) or "(no serial ports found)")
        ttk.Button(form, text="Refresh", command=refresh).grid(row=8, column=2, sticky="w")
        refresh()

        ttk.Label(form, text="Lab inventory (optional):").grid(row=10, column=0, sticky="w", pady=(10, 3))
        self.form["inventory"] = tk.StringVar(value=values["inventory"])
        ttk.Entry(form, textvariable=self.form["inventory"], width=50).grid(row=10, column=1, sticky="w", padx=8,
                                                                            pady=(10, 3))

        def browse():
            from tkinter import filedialog
            path = filedialog.askopenfilename(title="The lab's inventory workbook",
                                              filetypes=[("Excel workbook", "*.xlsx")])
            if path:
                self.form["inventory"].set(os.path.normpath(path))
        ttk.Button(form, text="Browse...", command=browse).grid(row=10, column=2, sticky="w", pady=(10, 3))
        ttk.Label(form, foreground="gray", wraplength=420, justify="left",
                  text="No inventory yet? Leave it empty: the next page, Checks, starts your own from "
                       "the CSA lab's device list (the setup window's Make my own copy... also offers a blank "
                       "one).").grid(
            row=11, column=1, columnspan=2, sticky="w", padx=8)
        self.settings_status = ttk.Label(self.body, text="", foreground="#cf222e", wraplength=560)
        self.settings_status.pack(anchor="w", pady=(10, 0))
        self.next_button.configure(state="normal", text="Save and continue >")

    def _save_settings(self):
        values = {k: v.get() for k, v in self.form.items()}
        problems = settings_problems(values)
        if problems:
            self.settings_status.configure(text="Please fill in " + ", ".join(problems) + ".")
            return False
        try:
            write_settings(values)
        except Exception as e:
            self.settings_status.configure(text=f"Couldn't save the settings: {e}")
            return False
        self.done[3] = True
        return True

    # --- 5. Checks ------------------------------------------------------------

    def _page_checks(self):
        ttk = self.ttk
        # One pass that checks and fixes, run as the page opens (tester,
        # 2026-12-09): a separate "Fix what it can" was easy to skip, and
        # skipping it left the lab with no inventory. Every fix doctor makes
        # without asking is safe to make unasked (the Exegin unit's isn't
        # one of them).
        self.heading("Checks",
                     "Checks this PC, the config, the sniffer, Home Assistant and Zigbee2MQTT, and fixes what it "
                     "can (such as making your copy of the lab inventory). Green is fine (or was fixed); yellow "
                     "is a warning; red needs fixing: it says what to do. Fix that, then press Check and fix "
                     "again. You can finish with warnings.")
        row = ttk.Frame(self.body)
        row.pack(anchor="w")
        again = ttk.Button(row, text="Check and fix again", command=lambda: start())
        again.pack(side="left")
        summary = ttk.Label(self.body, text="")
        summary.pack(anchor="w", pady=(6, 0))
        self.current_log = self.log_box(16)

        def start():
            again.configure(state="disabled")
            summary.configure(text="Checking and fixing (this can take a minute)...", foreground="")
            self.run_in_background(lambda log: run_doctor(log, fix=True), finished)

        def finished(ok, counts):
            again.configure(state="normal")
            if not ok:
                summary.configure(text=f"The checks couldn't run: {counts}", foreground="#cf222e")
                return
            fails = counts.get("FAIL", 0)
            summary.configure(text=", ".join(f"{n} {s}" for s, n in counts.items()) or "No results",
                              foreground="#cf222e" if fails else "#1a7f37")
            self.complete(enable_next=True)
        self.next_button.configure(state="normal")
        start()

    # --- 6. Finish ------------------------------------------------------------

    def _page_finish(self):
        tk, ttk = self.tk, self.ttk
        self.heading("Finish", "All set. The setup window is where you pick the DUT and the tests, and press Run. "
                               "SETUP.md in the tests' folder explains each part.")
        shortcut = tk.BooleanVar(value=True)
        ttk.Checkbutton(self.body, text='Put a "Zigbee Tests" shortcut on the desktop',
                        variable=shortcut).pack(anchor="w")
        status = ttk.Label(self.body, text="", wraplength=560, justify="left")
        status.pack(anchor="w", pady=(10, 0))

        def finish():
            notes = []
            if shortcut.get():
                try:
                    path = make_shortcut()
                    if preview():
                        notes.append(f'Preview: the "Zigbee Tests" shortcut was put in\n{os.path.dirname(path)}\n'
                                     f"instead of your desktop.")
                        ttk.Button(self.body, text="Open that folder",
                                   command=lambda: open_folder(os.path.dirname(path))).pack(anchor="w", pady=(8, 0))
                    else:
                        notes.append('A "Zigbee Tests" shortcut is now on your desktop.')
                except Exception as e:
                    notes.append(f"Couldn't make the shortcut: {e}")
            try:
                open_setup_window()
                notes.append("Opening the setup window...")
            except Exception as e:
                notes.append(f"Couldn't open the setup window: {e}")
            status.configure(text="\n".join(notes))
            self.complete(enable_next=False)
            self.next_button.configure(text="Close", state="normal", command=self.root.destroy)
        ttk.Button(self.body, text="Finish and open the setup window", command=finish).pack(anchor="w", pady=(14, 0))


def main():
    if sys.version_info[:2] < MIN_PYTHON:
        sys.exit(f"Python {MIN_PYTHON[0]}.{MIN_PYTHON[1]} or newer is needed (this is {sys.version.split()[0]}).")
    import tkinter as tk
    root = tk.Tk()
    InstallerWindow(root)
    root.mainloop()


if __name__ == "__main__":
    main()
