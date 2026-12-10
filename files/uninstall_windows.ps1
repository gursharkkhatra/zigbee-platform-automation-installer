# Removes the Zigbee platform interop tests from this PC: everything
# Install-Windows.cmd and the installer window put here. Started by
# Uninstall-Windows.cmd (double-click).
#
# Always removed, after you confirm: the tests' folder (with its Python
# environment and zigbee_test_config.json, which holds the Home Assistant
# password), this PC's deploy key, its entry in .ssh\config, the
# "Zigbee Tests" desktop shortcut and the sniffer plugin copied into
# Wireshark. Then it asks about each shared tool the installer may have
# added with winget (Python, Git, Wireshark, LibreOffice): other programs can use
# those, so the answer defaults to no. Python is offered only if the
# installer installed it (it records the winget ID in
# %APPDATA%\ZigbeeTests\installed_python.txt); any other Python stays.
#
# Kept, moved to your home folder: your own lab inventory
# (lab_inventory.xlsx) always, and your test results unless you say
# to delete them.
#
#   -DryRun   list what would be removed; change nothing
#
# The tests' folder is the one the installer recorded in
# %APPDATA%\ZigbeeTests\install_location.txt (else
# %USERPROFILE%\lab-tools\platform_test_automation), and it is only removed
# if it really is the tests (a Git copy with run_test.py).
# ZIGBEE_INSTALL_DIR, ZIGBEE_SSH_DIR and ZIGBEE_DESKTOP_DIR are honoured
# (the first two as in the installer; the last for testing).
param([switch]$DryRun)

# Not 'Stop' globally: in Windows PowerShell 5.1 a native command's stderr
# (winget, ssh-keygen) would then throw. The removals stop on error themselves.
$ErrorActionPreference = 'Continue'
function Say($text) { Write-Host $text }
function Ask($question) {
    $answer = Read-Host "$question [y/N]"
    return $answer -match '^(y|yes)$'
}

$locationFile = Join-Path $(if ($env:APPDATA) { $env:APPDATA } else { $HOME }) 'ZigbeeTests\install_location.txt'
$remembered = if (Test-Path -LiteralPath $locationFile) {
    (Get-Content -LiteralPath $locationFile -TotalCount 1).Trim() } else { '' }
$installDir = if ($env:ZIGBEE_INSTALL_DIR) { $env:ZIGBEE_INSTALL_DIR } elseif ($remembered) { $remembered } else {
    Join-Path $HOME 'lab-tools\platform_test_automation' }
$notTests = ''
if ((Test-Path -LiteralPath $installDir) -and -not ((Test-Path -LiteralPath (Join-Path $installDir '.git')) -and
        (Test-Path -LiteralPath (Join-Path $installDir 'run_test.py')))) {
    $notTests = $installDir
    $installDir = $null  # never removed: it isn't the tests
}
# The tests' repo owner's address, from a file in the (private) tests' repo,
# read before the folder goes: offered an email asking them to delete this
# PC's key (tester, 2026-12-09). Asked for if it isn't there.
$owner = ''
if ($installDir -and (Test-Path -LiteralPath (Join-Path $installDir 'repo_owner_email.txt'))) {
    $owner = ([string](Get-Content -LiteralPath (Join-Path $installDir 'repo_owner_email.txt') -TotalCount 1)).Trim() }
$sshDir = if ($env:ZIGBEE_SSH_DIR) { $env:ZIGBEE_SSH_DIR } else { Join-Path $HOME '.ssh' }
$desktop = if ($env:ZIGBEE_DESKTOP_DIR) { $env:ZIGBEE_DESKTOP_DIR } else {
    [Environment]::GetFolderPath('Desktop') }
$key = Join-Path $sshDir 'zigbee_tests_deploy'
$sshConfig = Join-Path $sshDir 'config'
$alias = 'github-zigbee-tests'
$extcap = if ($env:APPDATA) { Join-Path $env:APPDATA 'Wireshark\extcap' } else { $null }

$items = @((Join-Path $desktop 'Zigbee Tests.lnk'), $locationFile)
if ($installDir) { $items = @($installDir) + $items }
if ($extcap) { $items += (Join-Path $extcap 'nrf802154_sniffer.py'), (Join-Path $extcap 'nrf802154_sniffer.bat') }
$present = @($items | Where-Object { Test-Path -LiteralPath $_ })
$aliasPattern = "^\s*Host\s+$([regex]::Escape($alias))\s*$"
$hasAlias = (Test-Path -LiteralPath $sshConfig) -and
    (@(Get-Content -LiteralPath $sshConfig) -match $aliasPattern).Count -gt 0
# The access key is asked about (tester, 2026-12-10): kept, a reinstall on
# this PC needs nothing from the repo owner. Removed unless kept.
$keyFiles = @($key, "$key.pub" | Where-Object { Test-Path -LiteralPath $_ })
$hasKey = $keyFiles.Count -gt 0 -or $hasAlias

Say 'Zigbee platform interop tests - uninstall'
Say '========================================='
Say ''
Say 'Will remove:'
if ($notTests) { Say "  (not $notTests`: it doesn't look like the tests, so it stays)" }
foreach ($item in $present) { Say "  $item" }
if ($hasKey) {
    Say "  this PC's access key ($key, $key.pub, and the '$alias' entry in $sshConfig):"
    Say '    asked about, removed unless you choose to keep it'
}
$found = $present.Count -gt 0 -or $hasKey
if (-not $found) { Say '  (nothing: the tests aren''t installed for this user)' }
$results = if ($installDir) { Join-Path $installDir 'Test_Results' } else { '' }
$hasResults = $results -and (Test-Path -LiteralPath $results) -and (Get-ChildItem -LiteralPath $results -Force | Select-Object -First 1)
if ($hasResults) { Say "  (your test results in $results are asked about separately: kept unless you say so)" }
$inventory = if ($installDir) { Join-Path $installDir 'lab_inventory.xlsx' } else { '' }
$hasInventory = $inventory -and (Test-Path -LiteralPath $inventory)
if ($hasInventory) { Say "  (your lab inventory, $inventory, is kept: moved to your home folder)" }

$fingerprint = ''
$keygen = Get-Command ssh-keygen -ErrorAction SilentlyContinue
if ((Test-Path -LiteralPath "$key.pub") -and $keygen) { $fingerprint = (& $keygen.Source -lf "$key.pub") 2>$null }
# Its title on GitHub: the PC's name when it was installed (the installer's
# email asks the owner to use that), which the key's own name carries:
# zigbee-tests-<name>.
$keyTitle = ''
if (Test-Path -LiteralPath "$key.pub") {
    $parts = ([string](Get-Content -LiteralPath "$key.pub" -TotalCount 1)).Trim() -split '\s+'
    if ($parts.Count -ge 3) { $keyTitle = $parts[2] -replace '^zigbee-tests-', '' }
}

# The shared tools Install-Windows.cmd installs with winget, if winget lists them.
$tools = [ordered]@{ 'Python.Python.3.14' = 'Python 3.14'; 'Python.Python.3.13' = 'Python 3.13';
                     'Git.Git' = 'Git'; 'WiresharkFoundation.Wireshark' = 'Wireshark';
                     'TheDocumentFoundation.LibreOffice' = 'LibreOffice' }
# Python only if the installer added it (it records the winget ID), never
# one the PC already had: other programs and people use those (2026-12-10).
$pythonRecord = Join-Path $(if ($env:APPDATA) { $env:APPDATA } else { $HOME }) 'ZigbeeTests\installed_python.txt'
$ourPython = if (Test-Path -LiteralPath $pythonRecord) {
    ([string](Get-Content -LiteralPath $pythonRecord -TotalCount 1)).Trim() } else { '' }
$installedTools = [ordered]@{}
$otherPythons = @()
if (Get-Command winget -ErrorAction SilentlyContinue) {
    foreach ($id in $tools.Keys) {
        $listed = & winget list --id $id -e --accept-source-agreements 2>$null | Out-String
        if ($LASTEXITCODE -eq 0 -and $listed -match [regex]::Escape($id)) {
            if ($id -like 'Python.Python.*' -and $id -ne $ourPython) { $otherPythons += $tools[$id] }
            else { $installedTools[$id] = $tools[$id] }
        }
    }
}
if ($installedTools.Count) {
    Say ''
    Say 'Shared tools found (each asked about separately; other programs may use them):'
    foreach ($name in $installedTools.Values) { Say "  $name" }
}
foreach ($name in $otherPythons) { Say "$($name): left alone (the installer didn't add it)." }
Say ''

if ($DryRun) { Say '-DryRun: nothing removed.'; exit 0 }

# No here keeps the tests, but the shared tools are still asked about
# (tester, 2026-12-10: No used to end the uninstaller).
$keepKey = $false
$removing = $false
if ($found) {
    $removing = Ask 'Remove the tests and their files listed above? Close the Zigbee Tests window first.'
    if (-not $removing) { Say 'The tests and their files stay. (The shared tools are still asked about.)' }
}
if ($removing) {
    if ($hasKey) {
        $keepKey = Ask 'Keep this PC''s access key, to reinstall later without asking the repo owner again? (No removes it)'
    }
    if ($hasResults -and -not (Ask 'Also delete your test results? (No moves them to your home folder)')) {
        $keep = Join-Path $HOME 'Zigbee Test Results'
        if (Test-Path -LiteralPath $keep) { $keep = "$keep $(Get-Date -Format 'yyyy-MM-dd_HHmmss')" }
        try {
            Move-Item -LiteralPath $results $keep -ErrorAction Stop
            Say "  Your test results are now in $keep"
        } catch {
            Say "Problem moving the test results: $($_.Exception.Message). Nothing removed."
            exit 1
        }
    }
    if ($hasInventory) {
        $keepInventory = Join-Path $HOME 'Zigbee Lab Inventory.xlsx'
        if (Test-Path -LiteralPath $keepInventory) {
            $keepInventory = Join-Path $HOME "Zigbee Lab Inventory $(Get-Date -Format 'yyyy-MM-dd_HHmmss').xlsx" }
        try {
            Move-Item -LiteralPath $inventory $keepInventory -ErrorAction Stop
            Say "  Your lab inventory is now $keepInventory"
        } catch {
            Say "Problem moving the lab inventory: $($_.Exception.Message). Close it in Excel; nothing removed."
            exit 1
        }
    }
    try {
        foreach ($item in $present) { Remove-Item -LiteralPath $item -Recurse -Force -ErrorAction Stop }
        if (-not $keepKey) { foreach ($item in $keyFiles) { Remove-Item -LiteralPath $item -Force -ErrorAction Stop } }
    } catch {
        Say "Problem: $($_.Exception.Message)"
        Say 'Close every window of the tests (and any terminal open in their folder), then run this again.'
        exit 1
    }
    # Folders this left empty: lab-tools (only that one: a folder the tester
    # chose stays) and the one that held the location record.
    $leftovers = @((Split-Path $locationFile -Parent))
    if ($installDir -and (Split-Path (Split-Path $installDir -Parent) -Leaf) -eq 'lab-tools') {
        $leftovers += (Split-Path $installDir -Parent) }
    foreach ($folder in $leftovers) {
        if ((Test-Path -LiteralPath $folder) -and -not (Get-ChildItem -LiteralPath $folder -Force)) {
            Remove-Item -LiteralPath $folder }
    }
    if ($hasAlias -and -not $keepKey) {
        Copy-Item -LiteralPath $sshConfig "$sshConfig.before-zigbee-uninstall"
        # Drop the alias's block: its Host line up to the next Host/Match.
        $kept = New-Object System.Collections.Generic.List[string]
        $skip = $false
        foreach ($line in Get-Content -LiteralPath $sshConfig) {
            if ($line -match '^\s*(Host|Match)\s') { $skip = $line -match $aliasPattern }
            if (-not $skip) { $kept.Add($line) }
        }
        [IO.File]::WriteAllLines($sshConfig, $kept)
        Say "  (the old SSH settings are kept as $sshConfig.before-zigbee-uninstall)"
    }
    Say 'Removed the tests and their files.'
}

foreach ($id in $installedTools.Keys) {
    if (Ask "Remove $($installedTools[$id])?") {
        & winget uninstall --id $id -e --silent --accept-source-agreements
        if ($LASTEXITCODE -eq 0) {
            Say '  Done.'
            if ($id -eq $ourPython) {
                Remove-Item -LiteralPath $pythonRecord -Force -ErrorAction SilentlyContinue
                $folder = Split-Path $pythonRecord -Parent
                if ((Test-Path -LiteralPath $folder) -and -not (Get-ChildItem -LiteralPath $folder -Force)) {
                    Remove-Item -LiteralPath $folder }
            }
        } else { Say "  Problem: winget couldn't remove it (exit $LASTEXITCODE)." }
    }
}

Say ''
if (-not $removing) {
    # Nothing of the tests' removed: the key stays, nothing to tell the owner.
} elseif ($keepKey) {
    Say "This PC's access key is kept ($key): installing again here uses it, with nothing to ask the"
    Say 'repo owner. It can still read the tests'' repo. If this PC is leaving the lab, run the uninstaller'
    Say 'again and don''t keep it.'
} elseif ($fingerprint) {
    # Only the repo's owner can delete a deploy key (tester, 2026-12-09):
    # whoever uninstalls sends them this line to find it by.
    Say 'Last step: ask the tests'' repo owner to delete this PC''s access key from GitHub (only they'
    Say 'can). Send them these lines, which identify it:'
    if ($keyTitle) { Say "  Title: $keyTitle" }
    Say "  Fingerprint: $fingerprint"
    Say '(For the owner: platform_test_automation > Settings > Deploy keys, which lists it by that title'
    Say 'and SHA256 fingerprint.) Until it''s deleted the key can still read the repo, though it''s gone from this PC.'
    # Opened in the mail app, or shown here to copy into any mail app or
    # message (tester, 2026-12-09: not everyone wants their mail app opened).
    $answer = (Read-Host 'Email the owner these lines? [M] open it in your mail app, [S] show it here to copy, [N] skip (M/s/n)').Trim()
    if ($answer -notmatch '^(n|no)$') {
        if (-not $owner) {
            $owner = (Read-Host 'The tests'' repo owner''s email address (Enter to leave it out)').Trim()
        }
        $host_ = if ($keyTitle) { $keyTitle } else { $env:COMPUTERNAME }
        $titled = if ($keyTitle) { " titled $keyTitle," } else { '' }
        $subject = "Please delete the Zigbee tests' deploy key for $host_"
        $body = "Hi,`n`nI've uninstalled the Zigbee platform interop tests from $host_. Please delete " +
                "its deploy key from platform_test_automation (Settings > Deploy keys): the one$titled with this " +
                "fingerprint.`n`n$fingerprint`n`nThanks"
        $show = $answer -match '^s'
        if (-not $show) {
            try {
                Start-Process ("mailto:$owner" + '?subject=' + [uri]::EscapeDataString($subject) +
                               '&body=' + [uri]::EscapeDataString($body)) -ErrorAction Stop
                Say '  Your mail app has the email ready: press Send there.'
            } catch {
                Say '  No mail app opened. Here''s the email to copy:'
                $show = $true
            }
        }
        if ($show) {
            $to = if ($owner) { $owner } else { '(the repo owner)' }
            Say ''
            Say '  ---- copy from here ----'
            Say "To: $to"
            Say "Subject: $subject"
            Say ''
            Say $body
            Say '  ---- to here ----'
        }
    }
}
if ($removing) { Say 'Uninstall finished. To install again, double-click Install-Windows.cmd.' }
else { Say 'Done. The tests are still installed.' }
