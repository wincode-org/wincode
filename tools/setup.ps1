#requires -Version 5.1
<#
.SYNOPSIS
Gets a Windows PC ready for winCode's PC lane.

.DESCRIPTION
It shows its plan, asks once, and then runs the scripts of this repository one after another: Flutter with LF line ends
in a folder of its own, a WSL2 distribution with the toolchain and the iOS SDK, gen_snapshot, the pinned zsign, and
wincode.exe. Run it again after a failure or a git pull: finished steps are skipped. docs/SETUP.md says more.

It never asks for an Apple password, key or token, never downloads Xcode, and changes no environment variable.
tools/setup_test.ps1 tests it.

.PARAMETER Xip
Your own Xcode.xip, from https://developer.apple.com/download/all/. Apple's file has a longer name, for example
Xcode_26.6_Universal.xip. Only the step that makes the iOS SDK reads it.

.PARAMETER Root
The folder for Flutter, wincode.exe and the disk of the WSL2 distribution.

.PARAMETER Distro
The name of the WSL2 distribution to make. It is winCode's own: setup writes its /etc/wsl.conf.

.EXAMPLE
powershell -ExecutionPolicy Bypass -File tools\setup.ps1 -Xip C:\Downloads\Xcode_26.6_Universal.xip
#>
param(
    [Parameter(Position = 0)][string]$Xip,
    [string]$Root = "$env:USERPROFILE\.wincode",
    [string]$Distro = 'wincode'
)
$ErrorActionPreference = 'Stop'
$env:WSL_UTF8 = '1'    # without it, wsl writes UTF-16 to a pipe

$flutterVersion = '3.47.5'
$xcodeVersion = '26.6'
$repo = Split-Path $PSScriptRoot
$Root = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Root)
$flutter = "$Root\flutter\$flutterVersion"
$exe = "$Root\bin\wincode.exe"
$buildZsign = "$repo\spikes\c-store-acceptance\build-zsign.sh"

# Runs a program with its output on the screen; the step stops when it fails.
function Invoke-Program {
    $program = $args[0]
    $arguments = @($args | Select-Object -Skip 1)    # an array, also when there is one: a string would be splatted by letters
    & $program @arguments
    if ($LASTEXITCODE -ne 0) { throw "$program stopped with exit code $LASTEXITCODE" }
}

# Whether a bash command succeeds in the distribution, as its default user. No double quotes in it: Windows PowerShell
# does not pass them on.
function Test-Linux([string]$Command) {
    $ErrorActionPreference = 'Continue'
    wsl -d $Distro --exec bash -c $Command *> $null
    $LASTEXITCODE -eq 0
}

function ConvertTo-LinuxPath([string]$Path) {
    $linux = wsl -d $Distro --exec wslpath -a $Path
    if ($LASTEXITCODE -ne 0) { throw "WSL2 cannot read $Path" }
    $linux
}

function Stop-Setup([string]$What, [string]$Next) {
    Write-Host "`n$What" -ForegroundColor Red
    Write-Host "Next: $Next"
    exit 1
}

# Disk and time are those measured on a 12-core PC (docs/SETUP.md).
$steps = @(
    @{
        Name = "Flutter $flutterVersion with LF line ends"; GB = 1; Minutes = 6
        Done = { (Test-Path "$flutter\bin\cache\flutter.version.json") -and (Test-Path "$flutter\bin\cache\dart-sdk\version") }
        Run  = {
            if (-not (Test-Path "$flutter\bin\flutter.bat")) {
                Invoke-Program git clone --depth 1 -c core.autocrlf=false -c core.eol=lf --branch $flutterVersion https://github.com/flutter/flutter.git $flutter
            }
            Invoke-Program "$flutter\bin\flutter.bat" --version
        }
        Next = "check the network. If $flutter is there but not complete, delete that folder."
    }
    @{
        Name = "WSL2 distribution $Distro (Ubuntu 24.04)"; GB = 1.4; Minutes = 1
        Done = { (wsl --list --quiet) -contains $Distro }
        Run  = { Invoke-Program wsl --install -d Ubuntu-24.04 --name $Distro --location "$Root\wsl\$Distro" --no-launch }
        Next = 'run wsl --update. If WSL2 says that virtualization is off, turn it on in the BIOS of the PC.'
    }
    @{
        Name = 'Swift, xtool and the iOS SDK from your Xcode.xip'; GB = 16; Minutes = 23
        # The mark is made last, so a toolchain whose smoke test failed does not count.
        Done = { Test-Linux 'test -e ~/.wincode/toolchain-checked && test -d ~/.swiftpm/swift-sdks/darwin.artifactbundle' }
        Run  = {
            # The user's name is a word that no file of an app may hold (ADR-0017, section 4), so it is an unusual one.
            Invoke-Program wsl -d $Distro -u root --exec env WSL_USER=wcbuild bash (ConvertTo-LinuxPath "$repo\tools\setup-wsl-toolchain.sh") (ConvertTo-LinuxPath $Xip)
            Invoke-Program wsl --terminate $Distro    # the next start has the new default user
            Invoke-Program wsl -d $Distro --cd '~' --exec install -D /dev/null .wincode/toolchain-checked
        }
        Next = 'read the last lines above. If they are about the XIP, the file is not complete: download it again.'
    }
    @{
        Name = "gen_snapshot for Flutter $flutterVersion"; GB = 7; Minutes = 10
        # build.sh writes info.txt last.
        Done = {
            $version = "$flutter\bin\internal\engine.version"
            (Test-Path $version) -and (Test-Linux "test -s ~/.wincode/engines/$((Get-Content $version -Raw).Trim())/info.txt")
        }
        Run  = {
            $sdk = ConvertTo-LinuxPath $flutter
            Invoke-Program wsl -d $Distro --exec bash (ConvertTo-LinuxPath "$repo\engine\sync.sh") $sdk
            Invoke-Program wsl -d $Distro --exec bash (ConvertTo-LinuxPath "$repo\engine\build.sh") $sdk
        }
        Next = 'read the last lines above, and engine\README.md. The sources come from googlesource.com.'
    }
    @{
        Name = 'zsign, the pinned version'; GB = 0.1; Minutes = 4
        Done = {
            $commit = (Select-String -Path $buildZsign -Pattern '^COMMIT=(\w+)').Matches[0].Groups[1].Value
            Test-Linux "~/.wincode/zsign/zsign-$commit/bin/zsign -v"
        }
        Run  = {
            Invoke-Program wsl -d $Distro -u root --exec env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends make libssl-dev
            Invoke-Program wsl -d $Distro --cd '~' --exec bash (ConvertTo-LinuxPath $buildZsign) .wincode/zsign
        }
        Next = 'read the last lines above. The source comes from github.com.'
    }
    @{
        Name = 'wincode.exe'; GB = 0.1; Minutes = 2
        Done = { (Test-Path $exe) -and "$(& $exe --version)".Contains($head) }
        Run  = { Invoke-Program "$flutter\bin\dart.bat" "$repo\packages\wincode_cli\tool\build_exe.dart" "$Root\bin" }
        Next = 'close every window where wincode.exe runs, and see the message above.'
    }
)

# What would stop a step later stops here.
$installed = $null -ne (Get-Command wsl -ErrorAction SilentlyContinue)
if ($installed) {
    $null = wsl --version
    $installed = $LASTEXITCODE -eq 0
}
if (-not $installed) {
    Stop-Setup 'WSL2 is not installed.' @'
run this in PowerShell as an administrator, restart the PC, and run setup again:

    wsl --install --no-distribution

'@
}
if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    Stop-Setup 'git is not installed.' 'install Git for Windows from https://git-scm.com/downloads/win, open a new window, and run setup again.'
}
$head = git -C $repo rev-parse HEAD
if ($LASTEXITCODE -ne 0) { Stop-Setup "$repo is not a git clone." 'clone the repository with git: wincode.exe says which commit it was built from.' }

$todo = @($steps | Where-Object { -not (& $_.Done) })
if ($todo -contains $steps[2]) {
    $isXip = $false
    $isFile = $Xip -and (Test-Path -LiteralPath $Xip -PathType Leaf)
    if ($isFile) {
        $Xip = (Resolve-Path -LiteralPath $Xip).ProviderPath
        $stream = [IO.File]::OpenRead($Xip)
        $start = New-Object byte[] 4
        $null = $stream.Read($start, 0, 4)
        $stream.Dispose()
        $isXip = [Text.Encoding]::ASCII.GetString($start) -eq 'xar!'
    }
    if ($Xip -and -not $isFile) {
        $isFolder = Test-Path -LiteralPath $Xip -PathType Container
        $folder = if ($isFolder) { $Xip } else { Split-Path $Xip }
        if (-not $folder) { $folder = '.' }
        $found = @(Get-ChildItem -LiteralPath $folder -Filter *.xip -ErrorAction SilentlyContinue)
        $what = if ($isFolder) { "$Xip is a folder, not a file." } else { "File not found: $Xip" }
        if ($found) {
            Stop-Setup "$what`nThe .xip files in that folder:`n$(($found | ForEach-Object { "    $($_.FullName)" }) -join "`n")" @"
run the same command again with one of these paths, in quotes, after -Xip. It must be Xcode $xcodeVersion. If that one is
not there, download it from https://developer.apple.com/download/all/
"@
        }
        Stop-Setup $what @"
check the path: Apple's file is called for example Xcode_${xcodeVersion}_Universal.xip. If you don't have it yet, download it
in your browser, with your own Apple account, from https://developer.apple.com/download/all/
"@
    }
    if (-not $isXip) {
        Stop-Setup $(if ($Xip) { "$Xip is not an Xcode.xip." } else { 'Setup needs your Xcode.xip.' }) @"
download the .xip of Xcode $xcodeVersion in your browser, with your own Apple account, from
https://developer.apple.com/download/all/ and give setup its path: -Xip "C:\path\to\Xcode_${xcodeVersion}_Universal.xip"
"@
    }
}
if ($todo -contains $steps[5] -and (git -C $repo status --porcelain --untracked-files=no)) {
    Stop-Setup "Files in $repo differ from its commit, and wincode.exe is built only from a commit." 'see them with git status, and commit or undo the changes.'
}

if ($todo) {
    $gb = ($todo | ForEach-Object { $_.GB } | Measure-Object -Sum).Sum
    $minutes = ($todo | ForEach-Object { $_.Minutes } | Measure-Object -Sum).Sum
    $free = [math]::Floor((Get-PSDrive $Root.Substring(0, 1)).Free / 1GB)
    Write-Host "winCode setup for the PC lane`n"
    foreach ($step in $steps) {
        $cost = if ($todo -contains $step) { '{0,5} GB {1,4} min' -f $step.GB, $step.Minutes } else { 'done' }
        Write-Host ('  {0}. {1,-52} {2}' -f ($steps.IndexOf($step) + 1), $step.Name, $cost)
    }
    Write-Host "`nIn all about $gb GB and $minutes minutes. Everything goes into $Root, the disk of the distribution too."
    Write-Host "$([IO.Path]::GetPathRoot($Root)) has $free GB free."
    if ($free -lt $gb + 5) { Stop-Setup 'That is too little.' "free some space, or give another folder with -Root. Setup leaves 5 GB free." }
    if ((Read-Host "`nStart? [y/N]") -notmatch '^\s*y(es)?\s*$') { Write-Host 'Nothing was changed.'; exit 0 }

    $begun = Get-Date
    foreach ($step in $steps) {
        if (& $step.Done) { continue }
        $number = $steps.IndexOf($step) + 1
        Write-Host "`n=== $number of $($steps.Count): $($step.Name) ===" -ForegroundColor Cyan
        $stepBegun = Get-Date
        try { & $step.Run } catch {
            Stop-Setup "Setup stopped at step $number of $($steps.Count), $($step.Name): $_" "$($step.Next)`nThen run the same command again: finished steps are skipped."
        }
        Write-Host ('=== {0} took {1:N1} min' -f $number, ((Get-Date) - $stepBegun).TotalMinutes) -ForegroundColor Cyan
    }
    Write-Host ("`nSetup took {0:N0} min." -f ((Get-Date) - $begun).TotalMinutes)
}
Write-Host @"

This PC is ready for the PC lane. Setup changed no environment variable, so each new PowerShell window needs these lines.
For a new one, open a terminal, type powershell and press Enter. Not as administrator. Paste them only when the line
starts with PS:

    `$env:FLUTTER_ROOT = "$flutter"
    `$env:WINCODE_WSL_DISTRO = "$Distro"
    `$env:Path = "$Root\bin;`$env:Path"

Next: connect your app, as the README says.
"@
exit 0
