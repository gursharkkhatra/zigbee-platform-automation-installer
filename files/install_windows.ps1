# Stage 1 of the Zigbee platform interop tests' installer (Windows).
# Started by Install-Windows.cmd (double-click). Makes sure Python (3.10 or newer,
# with Tk), Git and Wireshark are installed -- with winget, Windows' own
# installer, asking for approval where Windows needs it -- and, if you agree
# when there's no Excel, LibreOffice for the lab inventory; then opens the
# installer window (installer_window.py, next to this file in files\) and closes.
#
#   -CheckOnly   report what's found and what would be installed; change
#                nothing and open no window (for testing)
param([switch]$CheckOnly)

$ErrorActionPreference = 'Stop'
try { $Host.UI.RawUI.WindowTitle = 'Zigbee tests - installer' } catch {}

function Say([string]$text) { Write-Host $text }

function Update-SessionPath {
    # A program winget just installed is on the PATH for new windows only.
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' +
                [Environment]::GetEnvironmentVariable('Path', 'User')
}

function Find-Python {
    # The newest Python 3.10+ with Tk: the py launcher first, then python.
    # Every 3.x the launcher lists, newest first ("-V:3.14 *" lines; older
    # launchers write "-3.14-64"). Not a fixed list, so a release newer than
    # this script (3.15, 2026-10) is found too. Free-threaded "3.14t" builds
    # are skipped.
    $tries = @()
    if (Get-Command py -ErrorAction SilentlyContinue) {
        $listed = & py --list 2>$null | Out-String
        $minors = [regex]::Matches($listed, '(?m)^\s*-(?:V:)?3\.(\d+)(?:-\d+)?(?=\s|\*|$)') |
            ForEach-Object { [int]$_.Groups[1].Value } | Sort-Object -Descending -Unique
        foreach ($m in $minors) { $tries += , @('py', "-3.$m") }
    }
    if (Get-Command python -ErrorAction SilentlyContinue) { $tries += , @('python') }
    $check = 'import sys, tkinter; print(sys.executable) if sys.version_info[:2] >= (3, 10) else sys.exit(1)'
    foreach ($t in $tries) {
        $exe = $t[0]
        $rest = @($t | Select-Object -Skip 1)
        try {
            $out = & $exe @rest -c $check 2>$null
            if ($LASTEXITCODE -eq 0 -and $out) { return ([string]($out | Select-Object -Last 1)).Trim() }
        } catch {}
    }
    return $null
}

function Find-Git { [bool](Get-Command git -ErrorAction SilentlyContinue) }

function Find-Wireshark {
    foreach ($root in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) {
        if ($root -and (Test-Path (Join-Path $root 'Wireshark\tshark.exe'))) { return $true }
    }
    return [bool](Get-Command tshark -ErrorAction SilentlyContinue)
}

function Find-XlsxApp {
    # An app that opens and saves .xlsx, for editing the lab inventory.
    foreach ($hive in 'HKLM:', 'HKCU:') {
        if (Test-Path "$hive\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\excel.exe") { return 'Excel' }
    }
    foreach ($root in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) {
        if ($root -and (Test-Path (Join-Path $root 'LibreOffice\program\soffice.exe'))) { return 'LibreOffice' }
    }
    return $null
}

function Install-Package([string]$name, [string[]]$ids, [string[]]$extra) {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        throw "winget (Windows' App Installer) isn't available, so $name can't be installed automatically. " +
              "Install it from the Microsoft Store (search 'App Installer'), or install $name yourself, " +
              "then double-click Install-Windows.cmd again."
    }
    foreach ($id in $ids) {
        Say "  Installing $name ($id). Approve the Windows prompt if one appears..."
        & winget install --id $id -e --silent --accept-package-agreements --accept-source-agreements @extra
        if ($LASTEXITCODE -eq 0) { $script:installedId = $id; Update-SessionPath; return }
        Say "  ($id didn't install, exit $LASTEXITCODE)"
    }
    throw "$name couldn't be installed with winget. Install it yourself, then double-click Install-Windows.cmd again."
}

Say 'Zigbee platform interop tests - installer'
Say '========================================='
Say ''

$python = Find-Python
$git = Find-Git
$wireshark = Find-Wireshark
$xlsxApp = Find-XlsxApp
Say ("Python 3.10+ with Tk : " + $(if ($python) { $python } else { 'missing' }))
Say ("Git                  : " + $(if ($git) { 'found' } else { 'missing' }))
Say ("Wireshark            : " + $(if ($wireshark) { 'found' } else { 'missing' }))
Say ("Spreadsheet (.xlsx)  : " + $(if ($xlsxApp) { $xlsxApp } else { 'missing (optional: LibreOffice is offered)' }))
Say ''

if ($CheckOnly) {
    $todo = @()
    if (-not $python) { $todo += 'Python' }
    if (-not $git) { $todo += 'Git' }
    if (-not $wireshark) { $todo += 'Wireshark' }
    if (-not $xlsxApp) { $todo += 'LibreOffice (if you agree)' }
    Say ("Would install: " + $(if ($todo) { $todo -join ', ' } else { 'nothing' }))
    Say ("Would open   : " + (Join-Path $PSScriptRoot 'installer_window.py'))
    exit 0
}

try {
    if (-not $python) {
        # A per-user install: no administrator approval needed.
        Install-Package 'Python' @('Python.Python.3.14', 'Python.Python.3.13') @('--scope', 'user')
        # Which Python this installed, so the uninstaller offers to remove
        # only that one, never one the PC had already (2026-12-10).
        $record = Join-Path $(if ($env:APPDATA) { $env:APPDATA } else { $HOME }) 'ZigbeeTests\installed_python.txt'
        New-Item -ItemType Directory -Force -Path (Split-Path $record -Parent) | Out-Null
        Set-Content -LiteralPath $record -Value $script:installedId -Encoding ascii
        $python = Find-Python
        if (-not $python) { throw 'Python was installed but isn''t found yet. Double-click Install-Windows.cmd again.' }
    }
    if (-not $git) { Install-Package 'Git' @('Git.Git') @() }
    if (-not $wireshark) {
        # Its live-capture driver (Npcap) isn't needed: the tests read the
        # sniffer through its serial port.
        Install-Package 'Wireshark' @('WiresharkFoundation.Wireshark') @()
    }
    if (-not $xlsxApp) {
        # Optional: only for editing the lab inventory by hand (2026-12-09).
        Say ''
        Say 'There''s no Excel or LibreOffice on this PC, to edit the lab inventory (an .xlsx file) with.'
        Say 'The tests run without one, and Add device... still adds devices and fills in what Z2M reports;'
        Say 'but any other change (Active, Known Issues, reset steps, removing a device) needs one.'
        $answer = Read-Host 'Install LibreOffice (free, about 350 MB)? [Y/n]'
        if ($answer -notmatch '^(n|no)$') {
            try { Install-Package 'LibreOffice' @('TheDocumentFoundation.LibreOffice') @() }
            catch { Say "  LibreOffice wasn't installed: $($_.Exception.Message) Carrying on." }
        } else {
            Say '  Skipped. To change the inventory later (Active, Known Issues, reset steps, removing a device),'
            Say '  install Excel or LibreOffice then, or edit the file on a computer that has one and copy it back.'
        }
    }
    $window = Join-Path $PSScriptRoot 'installer_window.py'
    $pythonw = Join-Path (Split-Path $python) 'pythonw.exe'
    if (-not (Test-Path $pythonw)) { $pythonw = $python }
    Say 'Opening the installer window...'
    Start-Process -FilePath $pythonw -ArgumentList ('"' + $window + '"') -WorkingDirectory $PSScriptRoot
    exit 0
} catch {
    Say ''
    Say ("Problem: " + $_.Exception.Message)
    Say ''
    Read-Host 'Press Enter to close this window'
    exit 1
}
