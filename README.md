# Zigbee Platform Interop Tests: Installer

This sets up a PC to run the CSA Zigbee platform interop tests. It installs
what the tests need, downloads them, and checks your setup. The tests
themselves are in a private repository: this installer gets your PC access
to it, with the repository owner's approval.

## Before you start

Ask your lab (in person or by direct message, never in a shared document)
for:

- **who the tests' repository owner is, and their email address:** they
  add this PC's access key during the install;
- the **Home Assistant host's address**, and the **password** of its
  Terminal & SSH add-on.

Have the **sniffer** (the nRF52840 USB dongle) plugged in before you start.

### Using a Raspberry Pi

Get the Pi ready first. A Pi hasn't been used for a full test run yet
(the installer has been tried on Raspberry Pi OS's base, Debian), so if
you're the first, tell the tests' repository owner how it went.

**What you need**

- **A Raspberry Pi 4 or 5, with 4 GB of memory or more.** A Pi with less
  may work, but the setup window, Wireshark and a web browser together
  will be slow.
- **A microSD card of 32 GB or more.** Writing the OS to it erases
  everything on it.
- **The Pi's own power supply** (Pi 5: 27 W USB-C; Pi 4: 15 W USB-C). A
  weaker one can make USB devices such as the sniffer drop out.
- **A screen, keyboard and mouse** for the installer window (the Pi 4
  and 5 have micro-HDMI ports, so you need a micro-HDMI cable or adapter).
  Without a screen, see **A Raspberry Pi with no screen** below.
- **A network cable** to the lab network that the Home Assistant host is
  on, or Wi-Fi on that same network.
- A computer with a microSD card slot, or a USB card reader, to write the
  card.

**Write the card**

1. On that computer, install **Raspberry Pi Imager** from
   https://www.raspberrypi.com/software/ and start it.
2. Choose your Pi model, then **Raspberry Pi OS (64-bit)**: the
   standard one, with the desktop. Not "Lite", which has no desktop.
3. Choose the microSD card. Check you've picked the card and not
   another drive.
4. When Imager offers to **edit settings** (also called OS
   customisation), set:
   - a **hostname**, so the Pi is easy to find (for example `zigbee-pi`);
   - a **username and password**: you'll type the password whenever the
     installer asks for it;
   - **Wi-Fi**, only if you won't use a network cable;
   - your **time zone and keyboard layout**;
   - under **Services**, **Enable SSH**, if you'd like to reach the Pi
     from another computer (optional).
5. Write the card, put it in the Pi, connect everything, and switch on.

**On first start**

1. Finish the welcome screens. If they offer to update the software,
   let them, and restart when asked.
2. If they didn't update it, open a **Terminal** (top bar) and type:
   ```
   sudo apt update && sudo apt full-upgrade -y
   ```
   Then restart. Until this first update has finished, the installer
   can't install anything (it says the package system is busy, or
   "Could not get lock"): wait for it, then run the installer again.
3. Open the web browser on the Pi and continue with **Install** below,
   using the **Linux / Raspberry Pi** row.

Flash the DUT boards and the sniffer dongle on another computer: their
flashing tools (Simplicity Studio, nRF Connect for Desktop) don't run on
a Pi.

## Install

1. **Download this installer:** click the green **Code** button above, then
   **Download ZIP**. Unzip it anywhere (your Downloads folder is fine). On
   a Mac, Safari usually unzips it for you: you'll find a folder named
   `zigbee-platform-automation-installer-main` in Downloads. Its
   `files` folder holds what the installer uses: you never open those.
2. **Run the installer for your computer:**

   | Computer | Run | The first time |
   |---|---|---|
   | **Windows 10 or 11** | double-click `Install-Windows.cmd` | Windows may warn you. If it says "Windows protected your PC", click **More info**, then **Run anyway**; if it says "Open File – Security Warning", click **Run**. Approve any "Do you want to allow…" prompts. |
   | **Mac** | double-click `Install-Mac.command` | macOS blocks it the first time: see **On a Mac** below. |
   | **Linux / Raspberry Pi** | right-click `Install-Linux.sh` and choose **Run as a Program** or **Execute in Terminal** (the names vary by desktop) | If it opens in a text editor instead, see **On Linux** below. Enter your password when asked. |

   **On a Mac: letting the installer run.** macOS won't run a script
   downloaded from the internet until you allow it, once per script (the
   same for `Uninstall-Mac.command` later).
   1. Double-click `Install-Mac.command`. macOS says it "can't be opened"
      or "Apple could not verify it is free of malware". Click **Done**
      (not **Move to Trash**).
   2. Open the **Apple menu** (top left of the screen) → **System
      Settings…** → **Privacy & Security** (in the left column).
   3. Scroll down to the **Security** section. It says
      *"Install-Mac.command" was blocked…*. Click **Open Anyway**, and
      enter your Mac password (or use Touch ID) if asked.
   4. Double-click `Install-Mac.command` again and click **Open Anyway**
      (or **Open**) in the dialog. It opens in a **Terminal** window.

   On older macOS (before macOS 15, Sequoia), instead: right-click the
   file (or Control-click it), choose **Open**, then **Open** again. If
   it says you don't have permission to run it instead: open **Terminal**
   (press Command+Space, type `Terminal`, press Return), type `bash ` with
   a space after it, drag the file into the Terminal window, and press
   Return.

   While it runs, macOS may also ask, each in its own window: for your
   **Mac password** (or Touch ID), to install Python or Wireshark; to
   install Apple's **developer tools** (click **Install** and wait a few
   minutes; they include Git); and whether **Terminal** may control
   **Terminal** (click **OK**: that's how its window closes itself when
   done).

   **On Linux: if double-clicking opens a text editor** (Ubuntu does
   this), or nothing seems to happen: open a terminal in the unzipped
   folder (right-click inside it → **Open in Terminal**) and type
   `bash Install-Linux.sh`, then press Enter. Always run it in a terminal
   window: its messages and questions appear there. Run it as yourself,
   **not with `sudo`**: it asks for your password when it needs it (it
   refuses to run under sudo, which would set everything up for root).

   On Linux it also offers a network setting named `exegin-usb`, needed
   only to test an Exegin unit over its USB cable: it gives this PC the
   address the unit expects (`192.168.238.1`) whenever the unit is
   plugged in. It never carries internet traffic. If the installer says
   the OS is too old, write a new card (see **Using a Raspberry Pi**) or
   upgrade it.

   It installs whatever is missing (Python, Git, Wireshark). If there's no
   Excel or LibreOffice, it asks whether to install LibreOffice (free), to
   edit the lab inventory with; say No if you'll use Excel. Without either,
   the only changes this PC can make to the inventory are Add device's
   (new devices, and what Z2M reports): anything else (Active, Known
   Issues, Notes, changing reset steps, removing a device) means editing the file on a
   computer that has one. Then it opens the installer window.
3. **Follow the installer window.** Its steps:
   - **Access:** it shows this PC's access key. Copy it and send it to the
     tests' repository owner, or press **Email it to the owner...**: it
     shows the email to copy, or opens it in your mail app (it asks for
     their address if it doesn't know it). Once they've added it, press **Check access**.
     If the key is already on GitHub (installing again without uninstalling
     first), the page finds that by itself: just press **Next**.
   - **Download:** it downloads the tests and what they need, into a folder
     it suggests (`lab-tools/platform_test_automation` in your home folder)
     or one you pick.
   - **Lab settings:** your lab's Home Assistant address and password, and
     the sniffer's port.
   - **Checks:** checks everything, and fixes what it can.
   - **Finish:** puts a **Zigbee Tests** shortcut on your desktop.

Running it again is safe: it only does what isn't done yet.

### A Raspberry Pi with no screen

The installer window needs a screen. On a Pi you reach only by SSH, do this
instead (the tests' full guide, `SETUP.md`, Step 2, explains each step):

1. Download and run the first part of the installer, which installs what's
   missing:
   ```
   wget https://github.com/gursharkkhatra/zigbee-platform-automation-installer/archive/refs/heads/main.zip
   unzip main.zip
   bash zigbee-platform-automation-installer-main/Install-Linux.sh
   ```
   Then log out and back in, so you can use the sniffer's serial port.
2. Make this PC's access key, and show its public half:
   ```
   mkdir -p ~/.ssh
   ssh-keygen -t ed25519 -N "" -C "zigbee-tests-$(hostname)" -f ~/.ssh/zigbee_tests_deploy
   cat ~/.ssh/zigbee_tests_deploy.pub
   ```
   Send that one line to the tests' repository owner.
3. Tell SSH to use it for the tests' repository:
   ```
   printf '\nHost github-zigbee-tests\n  HostName github.com\n  User git\n  IdentityFile ~/.ssh/zigbee_tests_deploy\n  IdentitiesOnly yes\n' >> ~/.ssh/config
   ```
4. Once the owner has added the key, download the tests and set up their
   Python:
   ```
   mkdir -p ~/lab-tools && cd ~/lab-tools
   git clone git@github-zigbee-tests:gursharkkhatra/platform_test_automation.git
   cd platform_test_automation
   python3 -m venv .venv
   .venv/bin/python -m pip install --prefer-binary -r requirements.txt
   ```
   The first time, SSH asks whether to trust `github.com`: type `yes`.
5. Make the settings file and check everything; it asks for what it needs:
   ```
   .venv/bin/python doctor.py --fix
   ```

From here on, `SETUP.md` in that folder is the full guide.

## After installing

- Open **Zigbee Tests** from your desktop. **On a Mac** it opens in a
  Terminal window next to the setup window: leave that Terminal window
  open while you use the tests (closing it closes them). Buttons such as
  **Run** open their own Terminal window; the first time, macOS may ask
  whether Terminal may control Terminal: click **OK** (it's what lets
  them open).
- **On Linux,** if the desktop shortcut won't open the first time,
  right-click it and choose **Allow Launching**.
- **Testing a Silicon Labs board?** Also install Simplicity Studio, for the
  board's USB driver (not on a Raspberry Pi).
- **On Linux,** log out and back in once, so you can use serial ports.
- To get a newer version of the tests later, press **Update...** in the
  setup window.

The full setup guide, `SETUP.md`, comes with the tests: it's in the
folder the installer downloaded them to (`lab-tools/platform_test_automation`
in your home folder, unless you picked another).

## Uninstall

Close the **Zigbee Tests** window first. Then run `Uninstall-Windows.cmd`,
`Uninstall-Mac.command` or `Uninstall-Linux.sh` (the same first-time
prompts as installing; on Linux, in a terminal: `bash Uninstall-Linux.sh`).
It lists what it will remove and asks first. Your own lab inventory is
kept, and so are your test results unless you say otherwise (both are moved
to your home folder), and it asks separately about each shared tool
the installer added on this OS (such as Wireshark and LibreOffice; on
Linux never Python or Git, which the system needs), defaulting to no; on
Linux also the `exegin-usb` network setting. Its list ends with what it
keeps on purpose (on Linux, your serial-port group and GitHub's entry in
`~/.ssh/known_hosts`).
Python is offered only if the installer itself installed it: a Python that
was already on the computer is left alone.
It also asks whether to keep this PC's access key (default: remove it):
keep it to install again on this computer without a new key. If it's
removed, ask the tests' repository owner to delete it on GitHub; the
uninstaller shows which one, and offers an email to them with it:
opened in your mail app, or shown in the window to copy.

## What this repository holds

Only the installer. It contains no passwords, keys or test material. The
access key it makes stays on your PC; only its public half is sent to the
repository owner, and it gives read-only access to the tests' repository.
