# Tests tools/setup.ps1 without WSL2, a download or an Xcode.xip: wsl, git, the question and the free disk space are
# functions here, which PowerShell finds before the real ones. Run it with Windows PowerShell, which is what the README starts:
#   powershell -ExecutionPolicy Bypass -File tools\setup_test.ps1
#requires -PSEdition Desktop
$ErrorActionPreference = 'Stop'
$temp = Join-Path ([IO.Path]::GetTempPath()) "wincode setup $([guid]::NewGuid().ToString('N').Substring(0, 8))"
$engine = 'e' * 40
$commit = 'c' * 40
$failed = 0

# What the fakes know: the distributions, the files in the distribution, and what they were asked to do.
$fake = @{}
function Reset-Fakes {
    foreach ($pair in @{ Wsl = $true; Distros = @(); Linux = @{}; Calls = @(); Answer = 'y'; Asked = 0; Fail = ''; Changed = ''; FreeGB = 100 }.GetEnumerator()) {
        $fake[$pair.Key] = $pair.Value
    }
    if (Test-Path $temp) { Remove-Item $temp -Recurse -Force }
    $null = New-Item -ItemType Directory "$temp\root"
    [IO.File]::WriteAllText("$temp\Xcode.xip", 'xar!....')
    Copy-Item $builtExe "$temp\wincode.exe"
}
# What the last step builds: a program that prints the commit, as wincode --version does.
$builtExe = "$temp.exe"
Add-Type -OutputAssembly $builtExe -OutputType ConsoleApplication -TypeDefinition "class P { static void Main() { System.Console.WriteLine(`"wincode 0.0.0 (commit $commit)`"); } }"
function Read-Host { $fake.Asked++; $fake.Answer }
function Get-PSDrive { @{ Free = $fake.FreeGB * 1GB } }
function git {
    $global:LASTEXITCODE = 0
    if ($args -contains 'rev-parse') { return $commit }
    if ($args -contains 'status') { return $fake.Changed }
    $fake.Calls += "git $args"
    $to = $args[-1]
    foreach ($folder in 'bin\internal', 'bin\cache\dart-sdk') { $null = New-Item -ItemType Directory "$to\$folder" }
    Set-Content "$to\bin\internal\engine.version" $engine
    Set-Content "$to\bin\flutter.bat" "@echo off`r`nif not `"%*`"==`"--version`" exit /b 64`r`necho {}> `"%~dp0cache\flutter.version.json`"`r`necho 3.13.4> `"%~dp0cache\dart-sdk\version`""
    Set-Content "$to\bin\dart.bat" "@md %2`r`n@copy /y `"$temp\wincode.exe`" %2 >nul"
}
function wsl {
    $global:LASTEXITCODE = 0
    $line = "$args"
    if ($line -eq '--version') { if (-not $fake.Wsl) { $global:LASTEXITCODE = 1 }; return }
    if ($line -eq '--list --quiet') { return $fake.Distros }
    if ($args -contains 'wslpath') { return '/mnt/' + $args[-1].Replace(':', '').Replace('\', '/') }
    if ($args -contains '-c') {
        # A check that a step is finished: it is once the step's command has run.
        $what = switch -Wildcard ($line) { '*toolchain-checked*' { 'toolchain' } '*engines*' { 'engine' } '*zsign*' { 'zsign' } }
        if (-not $fake.Linux[$what]) { $global:LASTEXITCODE = 1 }
        return
    }
    $fake.Calls += "wsl $line"
    if ($fake.Fail -and $line -like "*$($fake.Fail)*") { $global:LASTEXITCODE = 7; return }
    switch -Wildcard ($line) {
        '--install*' { $fake.Distros += $args[[array]::IndexOf($args, '--name') + 1] }
        '*toolchain-checked*' { $fake.Linux.toolchain = $true }
        '*engine/build.sh*' { $fake.Linux.engine = $true }
        '*build-zsign.sh*' { $fake.Linux.zsign = $true }
    }
}
# setup.ps1 in this session, so that it meets the fakes: its output and its exit code.
function Invoke-Setup {
    $global:LASTEXITCODE = 0
    $text = & "$PSScriptRoot\setup.ps1" -Root "$temp\root" -Distro test-distro @args *>&1 | Out-String -Width 400
    @{ Text = $text; Code = $LASTEXITCODE }
}
function Test-That([string]$Name, [scriptblock]$Body) {
    Reset-Fakes
    try { & $Body; Write-Host "ok   $Name" } catch { $script:failed++; Write-Host "FAIL $Name`n     $_" }
}
function Assert([bool]$Ok, [string]$What) { if (-not $Ok) { throw $What } }
function Assert-Has($Run, [string[]]$Parts) { foreach ($p in $Parts) { Assert ($Run.Text.Contains($p)) "no '$p' in:`n$($Run.Text)" } }

Test-That 'without WSL2 it prints the administrator command and stops' {
    $fake.Wsl = $false
    $r = Invoke-Setup -Xip "$temp\Xcode.xip"
    Assert ($r.Code -eq 1) "exit $($r.Code)"
    Assert-Has $r 'wsl --install --no-distribution', 'administrator'
    Assert ($fake.Asked -eq 0 -and $fake.Calls.Count -eq 0) "it went on: $($fake.Calls)"
}

Test-That 'without Xcode.xip it says where to get it, and downloads nothing' {
    foreach ($xip in $null, "$temp\none.xip", "$PSCommandPath") {
        $r = Invoke-Setup -Xip $xip
        Assert ($r.Code -eq 1) "exit $($r.Code) for '$xip'"
        Assert-Has $r 'https://developer.apple.com/download/all/'
        Assert ($fake.Asked -eq 0 -and $fake.Calls.Count -eq 0) "it went on: $($fake.Calls)"
    }
}

Test-That 'a path without a file says "file not found" and lists the .xip files of that folder' {
    $folder = "$temp\My Downloads"
    $null = New-Item -ItemType Directory $folder
    $r = Invoke-Setup -Xip "$folder\Xcode.xip"
    Assert ($r.Code -eq 1) "exit $($r.Code)"
    Assert-Has $r "File not found: $folder\Xcode.xip", 'https://developer.apple.com/download/all/'
    Assert (-not $r.Text.Contains('is not an Xcode.xip')) $r.Text

    [IO.File]::WriteAllText("$folder\Xcode_26.6_Universal.xip", 'xar!....')
    [IO.File]::WriteAllText("$folder\notes.txt", '')
    foreach ($xip in "$folder\Xcode.xip", $folder) {
        $r = Invoke-Setup -Xip $xip
        Assert ($r.Code -eq 1) "exit $($r.Code) for '$xip'"
        Assert-Has $r "$folder\Xcode_26.6_Universal.xip"
        Assert (-not $r.Text.Contains('notes.txt')) $r.Text
        Assert ($fake.Asked -eq 0 -and $fake.Calls.Count -eq 0) "it went on: $($fake.Calls)"
    }
    Push-Location $folder
    try { Assert-Has (Invoke-Setup -Xip 'Xcode.xip') 'File not found: Xcode.xip', "$folder\Xcode_26.6_Universal.xip" } finally { Pop-Location }
    Assert-Has (Invoke-Setup -Xip "<$folder\Xcode.xip>") 'File not found: <'    # the signs of the README's placeholder left in
}

Test-That 'a checkout with changes stops before anything starts, not at the last step' {
    $fake.Changed = ' M README.md'
    $r = Invoke-Setup -Xip "$temp\Xcode.xip"
    Assert ($r.Code -eq 1 -and $fake.Asked -eq 0 -and $fake.Calls.Count -eq 0) "exit $($r.Code), $($fake.Calls)"
    Assert-Has $r 'git status'
}

Test-That 'too little disk space stops it after the plan, before the question' {
    $fake.FreeGB = 24
    $r = Invoke-Setup -Xip "$temp\Xcode.xip"
    Assert ($r.Code -eq 1 -and $fake.Asked -eq 0 -and $fake.Calls.Count -eq 0) "exit $($r.Code), $($fake.Calls)"
    Assert-Has $r 'has 24 GB free', 'too little', '-Root'
}

Test-That 'the plan comes first, and any answer but yes changes nothing' {
    foreach ($answer in '', 'n', 'later') {
        $fake.Answer = $answer
        $r = Invoke-Setup -Xip "$temp\Xcode.xip"
        Assert-Has $r 'Flutter 3.47.5', 'test-distro', 'iOS SDK', 'gen_snapshot', 'zsign', 'wincode.exe', ' GB', ' min', 'free'
        Assert ($fake.Calls.Count -eq 0 -and -not (Get-ChildItem "$temp\root")) "it went on: $($fake.Calls)"
    }
    Assert ($fake.Asked -eq 3) "asked $($fake.Asked) times in 3 runs"
}

Test-That 'a failed step is named with what to do next, and a second run goes on from it' {
    $fake.Fail = 'engine/build.sh'
    $r = Invoke-Setup -Xip "$temp\Xcode.xip"
    Assert ($r.Code -eq 1) "exit $($r.Code)"
    Assert-Has $r 'stopped at step 4 of 6, gen_snapshot', 'exit code 7', 'Next:', 'finished steps are skipped'
    Assert ($fake.Asked -eq 1) "asked $($fake.Asked) times"
    Assert (-not ($fake.Calls -match 'build-zsign')) 'it went on after the failure'

    $fake.Fail = ''
    $fake.Calls = @()
    $null = Invoke-Setup    # Xcode.xip is not needed again
    Assert (-not ($fake.Calls -match 'git clone|--install|setup-wsl-toolchain')) "a finished step ran again: $($fake.Calls)"
    Assert ([bool]($fake.Calls -match 'engine/sync.sh') -and [bool]($fake.Calls -match 'build-zsign.sh')) "$($fake.Calls)"
}

Test-That 'a finished setup says what each window needs, and is not asked or done again' {
    $first = Invoke-Setup -Xip "$temp\Xcode.xip"
    $fake.Calls = @()
    $second = Invoke-Setup
    foreach ($r in $first, $second) {
        Assert ($r.Code -eq 0) "exit $($r.Code): $($r.Text)"
        Assert-Has $r "`$env:FLUTTER_ROOT = `"$temp\root\flutter\3.47.5`"", '$env:WINCODE_WSL_DISTRO = "test-distro"', "$temp\root\bin;", 'type powershell', 'starts with PS', 'Not as administrator'
    }
    Assert ($fake.Asked -eq 1 -and $fake.Calls.Count -eq 0) "asked $($fake.Asked) times; $($fake.Calls)"
}

Test-That 'the steps get the folders and the distribution that were given, in a path with spaces' {
    $null = Invoke-Setup -Xip "$temp\Xcode.xip"
    $calls = $fake.Calls -join "`n"
    foreach ($part in "--branch 3.47.5", 'core.autocrlf=false', "$temp\root\flutter\3.47.5", '--name test-distro',
        "--location $temp\root\wsl\test-distro", 'Xcode.xip') {
        Assert ($calls.Contains($part)) "no '$part' in:`n$calls"
    }
    Assert (-not (($fake.Calls -match '^wsl' -notmatch '--install') -notmatch 'test-distro')) "another distribution: $calls"
}

Remove-Item $temp, $builtExe -Recurse -Force
if ($failed) { Write-Host "$failed failed"; exit 1 }
Write-Host 'all passed'
