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
   | **Mac** | `Install-Mac.command` | If macOS says it can't be opened: click **Done**, open **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to it (older macOS: right-click it, choose **Open**, then **Open** again). Enter your Mac password when asked. If macOS asks whether Terminal may control Terminal, click **OK**: that's how its window closes itself when done. |
   | **Linux / Raspberry Pi** | `Install-Linux.sh` | Choose **Execute** (or **Run in Terminal**). Enter your password when asked. |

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
