# Zigbee Platform Interop Tests: Installer

This sets up a PC to run the CSA Zigbee platform interop tests. It installs
what the tests need, downloads them, and checks your setup. The tests
themselves are in a private repository: this installer gets your PC access
to it, with the repository owner's approval.

## Install

1. **Download this installer:** click the green **Code** button above, then
   **Download ZIP**, and unzip it anywhere (your Downloads folder is fine).
2. **Double-click the installer for your computer:**

   | Computer | Double-click | The first time |
   |---|---|---|
   | **Windows 10 or 11** | `Install-Windows.cmd` | If Windows says "Windows protected your PC", click **More info**, then **Run anyway**. Approve any "Do you want to allow…" prompts. |
   | **Mac** | `Install-Mac.command` | macOS blocks it the first time: see **On a Mac** below. |
   | **Linux / Raspberry Pi** | `Install-Linux.sh` | Choose **Execute** (or **Run in Terminal**). Enter your password when asked. |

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

   While it runs, macOS may also ask for your **Mac password** (to
   install Python or Wireshark; nothing shows while you type it), to
   install Apple's **developer tools** (click **Install**; they include
   Git), and whether **Terminal** may control **Terminal** (click **OK**:
   that's how its window closes itself when done).

   It installs whatever is missing (Python, Git, Wireshark), then opens the
   installer window.
3. **Follow the installer window.** Its steps:
   - **Access:** it shows this PC's access key. Copy it and send it to the
     tests' repository owner. Once they've added it, press **Check access**.
   - **Download:** it downloads the tests and what they need, into a folder
     it suggests (`lab-tools/platform_test_automation` in your home folder)
     or one you pick.
   - **Lab settings:** your lab's Home Assistant address and password (ask
     your lab for them, in person or by direct message), and the sniffer's
     port.
   - **Checks:** checks everything, and fixes what it can.
   - **Finish:** puts a **Zigbee Tests** shortcut on your desktop.

Running it again is safe: it only does what isn't done yet.

## After installing

Open **Zigbee Tests** from your desktop. To get a newer version of the
tests later, press **Update...** in that window.

The full setup guide, `SETUP.md`, comes with the tests: it's in the
folder the installer downloaded them to (`lab-tools/platform_test_automation`
in your home folder, unless you picked another).

## Uninstall

Double-click `Uninstall-Windows.cmd`, `Uninstall-Mac.command` or
`Uninstall-Linux.sh` (the same first-time prompts as installing). It lists
what it will remove and asks first. Your own lab inventory is kept, and so
are your test results unless you say otherwise (both are moved to your
home folder), and it asks separately about each shared tool (Python, Git,
Wireshark), defaulting to no. Afterwards, ask the tests' repository owner
to delete this PC's access key; the uninstaller shows which one.

## What this repository holds

Only the installer. It contains no passwords, keys or test material. The
access key it makes stays on your PC; only its public half is sent to the
repository owner, and it gives read-only access to the tests' repository.
