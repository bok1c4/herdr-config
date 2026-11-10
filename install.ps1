# herdr-config bootstrap for Windows 11. Idempotent; safe to re-run. No admin needed.
#   powershell -NoProfile -ExecutionPolicy Bypass -File install.ps1 [-DryRun]
# Env: HERD_NAME (machine name; else prompt defaulting to the name saved by an
# earlier run, else the short hostname).
# Windows PowerShell 5.1 compatible. Keep this file ASCII.
param([switch]$DryRun)

$ErrorActionPreference = 'Stop'
$Repo = Split-Path -Parent $MyInvocation.MyCommand.Path
$ReleasesUrl = 'https://releases.herdr.dev'

function Say($m) { Write-Host $m }
function Warn($m) { Write-Host "install: $m" -ForegroundColor Yellow }
function Die($m) { Write-Host "install: $m" -ForegroundColor Red; exit 1 }

# Prints the step name; returns $false in dry-run mode (caller skips the work).
function Step($name) {
    if ($DryRun) { Say "[dry-run] step: $name"; return $false }
    Say "==> $name"
    return $true
}

function Have($cmd) { return [bool](Get-Command $cmd -ErrorAction SilentlyContinue) }

# Run a native command with ErrorActionPreference=Continue (PS 5.1 turns native stderr into
# terminating errors under Stop), discard its output, and return its exit code.
function Invoke-Native([scriptblock]$Cmd) {
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try { & $Cmd *> $null; return $LASTEXITCODE } finally { $ErrorActionPreference = $old }
}

function Find-Bash {
    # Git Bash: <git root>\bin\bash.exe, found via `git --exec-path` or `where git`.
    $roots = @()
    if (Have 'git') {
        $ep = (& git --exec-path) -replace '/', '\'
        if ($ep) { $roots += (Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $ep))) }
        $g = (Get-Command git).Source
        $roots += (Split-Path -Parent (Split-Path -Parent $g))
    }
    $roots += 'C:\Program Files\Git'
    foreach ($r in $roots) {
        $b = Join-Path $r 'bin\bash.exe'
        if (Test-Path $b) { return $b }
    }
    return $null
}

function Find-Hc {
    $c = Get-Command hc.exe -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }
    $p = Join-Path $env:LOCALAPPDATA 'Programs\herdr-core\hc.exe'
    if (Test-Path $p) { return $p }
    return $null
}

function Invoke-Herd {
    param([string[]]$HerdArgs)
    $bash = Find-Bash
    if (-not $bash) { Die 'Git Bash (bash.exe) not found; install Git for Windows' }
    $herd = (Join-Path $Repo 'bin\herd') -replace '\\', '/'
    $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { & $bash $herd @HerdArgs } finally { $ErrorActionPreference = $old }
}

# The name an earlier `herd register` saved in herd-self (same place bin/herd
# uses), or $null. A re-run must not register the PC again under its hostname.
function Saved-Name {
    $core = Join-Path $env:APPDATA 'herdr-core'
    if ($env:HERD_CORE_HOME) { $core = $env:HERD_CORE_HOME }
    $f = Join-Path $core 'herd-self'
    if (Test-Path -LiteralPath $f) {
        $n = (Get-Content -Raw -LiteralPath $f) -replace '\s', ''
        if ($n) { return $n }
    }
    return $null
}

# HERD_NAME, else a prompt (non-interactive: no prompt) defaulting to the saved
# name, else the short lowercase hostname.
function Machine-Name {
    if ($env:HERD_NAME) { return $env:HERD_NAME }
    $def = Saved-Name
    if (-not $def) { $def = $env:COMPUTERNAME.ToLower() }
    if ([Environment]::UserInteractive -and -not [Console]::IsInputRedirected) {
        $a = Read-Host "Machine name [$def]"
        if ($a) { return $a }
    }
    return $def
}

# Registering this device commits to the repo, which needs a git identity.
function Test-GitIdentity {
    $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try {
        $n = & git -C $Repo config user.name 2>$null
        $e = & git -C $Repo config user.email 2>$null
    } finally { $ErrorActionPreference = $old }
    return [bool]($n -and $e)
}

# Register this machine, then commit and push machines.txt / authorized_keys
# when they changed or an earlier run left them uncommitted. A failed commit
# (usually no git identity) stops here: nothing is pushed.
function Register-Machine {
    $name = Machine-Name
    $env:HERD_NAME = $name
    $res = (Invoke-Herd @('register', $name, $env:USERNAME, 'windows') | Select-Object -Last 1)
    if ($LASTEXITCODE -ne 0) { Die "herd register failed for name '$name'" }
    Say "register: $res"
    $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { $dirty = & git -C $Repo status --porcelain -- machines.txt ssh/authorized_keys 2>$null }
    finally { $ErrorActionPreference = $old }
    if (($res -ne 'changed') -and -not $dirty) { return }
    $rc = Invoke-Native { git -C $Repo add machines.txt ssh/authorized_keys }
    if ($rc -eq 0) { $rc = Invoke-Native { git -C $Repo commit -m "chore: register $name" } }
    if ($rc -ne 0) {
        Warn 'could not commit the registration (git identity missing?). Run: git config --global user.name "Your Name"; git config --global user.email you@example.com   then re-run install.ps1'
        return
    }
    $rc = Invoke-Native { git -C $Repo push }
    if ($rc -ne 0) {
        Warn "push failed. Push manually: git -C `"$Repo`" push   (then run 'herd sync' on the other devices)"
    }
}

if (Step 'prerequisites') {
    if (-not (Have 'git')) { Die 'git is missing; install Git for Windows from https://git-scm.com/downloads/win' }
    if (-not (Test-GitIdentity)) { Warn 'git user.name / user.email are not set; the registration commit will fail. Run: git config --global user.name "Your Name"; git config --global user.email you@example.com' }
    if (-not (Have 'gh')) { Die 'gh is missing; install from https://cli.github.com then run: gh auth login' }
    $rc = Invoke-Native { gh auth status }
    if ($rc -ne 0) { Die 'gh is not signed in; run: gh auth login' }
    if (-not (Have 'ssh')) { Die 'OpenSSH client is missing (Settings > Optional features > OpenSSH Client)' }
    if (-not (Have 'tailscale') -and -not (Test-Path 'C:\Program Files\Tailscale')) {
        Warn 'Tailscale not found. Install from https://tailscale.com/download and sign in.'
    }
    if (-not (Find-Bash)) { Die 'Git Bash not found; install Git for Windows' }
}

if (Step 'herdr-app') {
    if ((Have 'herdr-app') -or (Test-Path (Join-Path $env:LOCALAPPDATA 'Programs\herdr-app\herdr-app.exe'))) {
        Say 'herdr-app already installed'
    } else {
        # Official installer (https://herdr.dev); also installs herdr-core if missing.
        $s = (Invoke-RestMethod "$ReleasesUrl/app/install.ps1")
        Invoke-Expression $s
    }
}

if (Step 'herdr-core') {
    if (Find-Hc) {
        Say 'hc already installed'
    } else {
        $s = (Invoke-RestMethod "$ReleasesUrl/core/install.ps1")
        Invoke-Expression $s
        if (-not (Find-Hc)) { Warn 'hc not found after install; open a new terminal or see https://herdr.dev' }
    }
}

if (Step 'claude-code') {
    if ((Have 'claude') -or (Test-Path (Join-Path $env:USERPROFILE '.local\bin\claude.exe'))) {
        Say 'claude already installed'
    } else {
        try { Invoke-Expression (Invoke-RestMethod 'https://claude.ai/install.ps1') }
        catch { Warn 'Claude Code install failed; see https://code.claude.com/docs/en/setup' }
    }
}

if (Step 'ssh-key') {
    $ssh = Join-Path $env:USERPROFILE '.ssh'
    New-Item -ItemType Directory -Force $ssh | Out-Null
    $key = Join-Path $ssh 'id_ed25519'
    if (-not (Test-Path $key)) {
        $rc = Invoke-Native { ssh-keygen -t ed25519 -N '""' -f $key -C "$env:USERNAME@$($env:COMPUTERNAME.ToLower())" }
        if ($rc -ne 0) { Die 'ssh-keygen failed' }
    }
    Say ('public key: ' + (Get-Content "$key.pub" -Raw).Trim())
}

if (Step 'register') { Register-Machine }

if (Step 'sync') {
    # Also prints the administrators_authorized_keys admin step.
    Invoke-Herd @('sync')
    if ($LASTEXITCODE -ne 0) { Warn 'herd sync reported a problem; re-run later' }
}

if (Step 'layout') {
    # The shown layout lives in Herdr's shared state, not settings.json: switch it
    # through the running window, or print the command for the person to run.
    $cmd = 'herdr-app do layout.switch --name bok1c4'
    if (-not (Have 'herdr-app')) { Say "herdr-app not found; later run: $cmd" }
    else {
        $rc = Invoke-Native { herdr-app status }
        if ($rc -eq 0) {
            $rc = Invoke-Native { herdr-app do layout.switch --name bok1c4 }
            if ($rc -ne 0) { Warn "layout switch failed; run: $cmd" }
        } else { Say "Herdr window is not running. Open it, then run: $cmd" }
    }
}

if (Step 'path-herd') {
    $bash = Find-Bash
    $dir = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps'
    $shim = Join-Path $dir 'herd.cmd'
    $herd = Join-Path $Repo 'bin\herd'
    $content = "@echo off`r`n`"$bash`" `"$herd`" %*`r`n"
    New-Item -ItemType Directory -Force $dir | Out-Null
    [IO.File]::WriteAllText($shim, $content, (New-Object Text.ASCIIEncoding))
    Say "wrote $shim"
    # Extensionless sh shim for Git Bash (which does not resolve .cmd). LF, no BOM.
    $shHerd = $herd.Replace('\', '/')
    $shContent = (@('#!/bin/sh', "exec `"$shHerd`" `"`$@`"") -join "`n") + "`n"
    $shPath = Join-Path $dir 'herd'
    [IO.File]::WriteAllText($shPath, $shContent, (New-Object Text.UTF8Encoding($false)))
    Say "wrote $shPath"
}

if (Step 'autostart') {
    # HKCU Run (no admin): herdr-core starts at login so SSH works without opening Herdr.
    $hc = Find-Hc
    if (-not $hc) { Warn 'hc.exe not found; skipping autostart' }
    else {
        $val = "`"$hc`" server start"
        $rk = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
        $cur = (Get-ItemProperty -Path $rk -Name 'herdr-core' -ErrorAction SilentlyContinue).'herdr-core'
        if ($cur -ne $val) { Set-ItemProperty -Path $rk -Name 'herdr-core' -Value $val }
    }
}

# Printed only; this script never runs them.
function Admin-Steps {
    Say 'ADMIN STEPS (run in an ELEVATED PowerShell; not run by this script):'
    Say '  Add-WindowsCapability -Online -Name OpenSSH.Server~~~~0.0.1.0'
    Say '  Set-Service sshd -StartupType Automatic; Start-Service sshd'
    Say '  New-NetFirewallRule -Name sshd-tailscale -DisplayName "OpenSSH (Tailscale only)" -Enabled True -Direction Inbound -Protocol TCP -Action Allow -LocalPort 22 -InterfaceAlias Tailscale'
    Say '  (the OpenSSH capability adds its own allow-from-anywhere rule; disable it so only the Tailscale rule admits port 22:)'
    Say '  Disable-NetFirewallRule -Name OpenSSH-Server-In-TCP'
    Say '  (authorized_keys copy into C:\ProgramData\ssh\administrators_authorized_keys with icacls Administrators:F and SYSTEM:F only: see the herd sync output above)'
    Say '  New-ItemProperty -Path HKLM:\SOFTWARE\OpenSSH -Name DefaultShell -Value "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -PropertyType String -Force'
    Say '  (keys only: turn off password logins in sshd_config; safe to run again:)'
    Say '  $c=''C:\ProgramData\ssh\sshd_config''; $l=@(Get-Content $c) -replace ''^\s*#?\s*PasswordAuthentication\s.*$'',''PasswordAuthentication no''; if ($l -notcontains ''PasswordAuthentication no'') { $l=@(''PasswordAuthentication no'') + $l }; Set-Content -Path $c -Value $l -Encoding ascii'
    Say '  Restart-Service sshd'
}

if (Step 'admin-steps') { Admin-Steps }

if (Step 'checklist') {
    Say 'Checklist:'
    foreach ($l in (Get-Content (Join-Path $Repo 'machines.txt') -ErrorAction SilentlyContinue)) {
        $t = $l.Trim()
        if ($t -and -not $t.StartsWith('#')) { Say ("  ssh " + ($t -split '\s+')[0] + " hc --version") }
    }
    Say '  hc machine ls'
    Say '  hc templates'
    Say "Remember: run 'claude' once to sign in; open a new terminal so PATH changes apply."
}
