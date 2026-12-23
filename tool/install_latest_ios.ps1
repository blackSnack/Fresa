<#
.SYNOPSIS
    Downloads the newest unsigned iOS build from GitHub Releases and opens it in
    Sideloadly for signing and installation on a USB-attached device.

.DESCRIPTION
    Sideloadly 0.80 exposes no documented command line switches, so the Apple ID
    sign/install step still belongs to its GUI (it needs 2FA or an app-specific
    password). This script automates everything around that click: resolve the
    latest release tag, download the IPA, verify it against SHA256SUMS.txt,
    confirm a device is attached, then launch Sideloadly with the IPA loaded.

.PARAMETER Tag
    Release tag to install. Defaults to the repository's latest release.

.PARAMETER Dest
    Download directory. Defaults to %LOCALAPPDATA%\EchoSpeak\downloads.

.PARAMETER Sideloadly
    Explicit path to sideloadly.exe when automatic detection fails.

.PARAMETER NoLaunch
    Only download and verify; do not start Sideloadly.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tool\install_latest_ios.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tool\install_latest_ios.ps1 -Tag v0.2.5.4 -NoLaunch
#>
[CmdletBinding()]
param(
    [string]$Repo = 'blackSnack/Fresa',
    [string]$Tag = '',
    [string]$Dest = "$env:LOCALAPPDATA\EchoSpeak\downloads",
    [string]$Sideloadly = '',
    [switch]$NoLaunch
)

$ErrorActionPreference = 'Stop'

function Write-Step([string]$Message) {
    Write-Host "==> $Message" -ForegroundColor Cyan
}

function Resolve-Sideloadly([string]$Explicit) {
    if ($Explicit) {
        if (Test-Path $Explicit) { return (Resolve-Path $Explicit).Path }
        throw "Sideloadly not found at '$Explicit'."
    }
    $candidates = @(
        "$env:ProgramFiles\Sideloadly\Sideloadly.exe",
        "${env:ProgramFiles(x86)}\Sideloadly\Sideloadly.exe",
        "$env:LOCALAPPDATA\Programs\Sideloadly\Sideloadly.exe",
        "$env:LOCALAPPDATA\Sideloadly\Sideloadly.exe"
    )
    foreach ($path in $candidates) {
        if ($path -and (Test-Path $path)) { return (Resolve-Path $path).Path }
    }
    $menus = @(
        "$env:APPDATA\Microsoft\Windows\Start Menu\Programs",
        "$env:ProgramData\Microsoft\Windows\Start Menu"
    )
    foreach ($menu in $menus) {
        $shortcut = Get-ChildItem $menu -Recurse -Filter 'Sideloadly*.lnk' -ErrorAction SilentlyContinue |
            Select-Object -First 1
        if (-not $shortcut) { continue }
        $target = (New-Object -ComObject WScript.Shell).CreateShortcut($shortcut.FullName).TargetPath
        if ($target -and (Test-Path $target)) { return $target }
    }
    throw 'Sideloadly was not found. Install it or pass -Sideloadly <path to sideloadly.exe>.'
}

function Get-AttachedDevice {
    $devices = @(Get-PnpDevice -ErrorAction SilentlyContinue |
        Where-Object { $_.Status -eq 'OK' -and $_.FriendlyName -match 'Apple (iPhone|iPad)' })
    return [pscustomobject]@{
        Devices = $devices
        Service = Get-Service 'Apple Mobile Device Service' -ErrorAction SilentlyContinue
    }
}

if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
    throw 'GitHub CLI (gh) is required. Install it and run "gh auth login" once.'
}

if (-not $Tag) {
    Write-Step "Resolving the latest release of $Repo"
    $Tag = ((& gh release view --repo $Repo --json tagName --jq '.tagName') | Out-String).Trim()
}
if (-not $Tag) { throw 'Could not resolve the latest release tag.' }

$ipaName = "EchoSpeak-$Tag-ios-unsigned.ipa"
$ipaPath = Join-Path $Dest $ipaName
$sumsPath = Join-Path $Dest 'SHA256SUMS.txt'

New-Item -ItemType Directory -Force -Path $Dest | Out-Null

Write-Step "Downloading $ipaName"
& gh release download $Tag --repo $Repo --pattern $ipaName --dir $Dest --clobber
if ($LASTEXITCODE -ne 0) { throw "Download failed for $ipaName." }
& gh release download $Tag --repo $Repo --pattern 'SHA256SUMS.txt' --dir $Dest --clobber
if ($LASTEXITCODE -ne 0) { throw 'Download failed for SHA256SUMS.txt.' }

Write-Step 'Verifying SHA256 checksum'
$expected = $null
foreach ($line in Get-Content $sumsPath) {
    $parts = $line.Trim() -split '\s+', 2
    if ($parts.Count -eq 2 -and $parts[1].TrimStart('*') -eq $ipaName) {
        $expected = $parts[0].ToLowerInvariant()
        break
    }
}
if (-not $expected) { throw "SHA256SUMS.txt has no entry for $ipaName." }
$actual = (Get-FileHash $ipaPath -Algorithm SHA256).Hash.ToLowerInvariant()
if ($actual -ne $expected) {
    throw "Checksum mismatch for $ipaName (expected $expected, got $actual)."
}
$sizeMb = [math]::Round((Get-Item $ipaPath).Length / 1MB, 1)
Write-Host "    OK: $ipaPath ($sizeMb MB)" -ForegroundColor Green

Write-Step 'Checking USB-attached device'
$state = Get-AttachedDevice
if ($state.Devices.Count -eq 0) {
    Write-Warning 'No iPhone/iPad detected. Connect the device, unlock it, trust this computer and run again.'
}
else {
    foreach ($device in $state.Devices) {
        Write-Host "    Device: $($device.FriendlyName)" -ForegroundColor Green
    }
}
if ($state.Service -and $state.Service.Status -ne 'Running') {
    Write-Warning "Apple Mobile Device Service is $($state.Service.Status); Sideloadly needs it running."
}

$sideloadlyPath = Resolve-Sideloadly $Sideloadly

if ($NoLaunch) {
    Write-Step 'Skipping Sideloadly launch (-NoLaunch)'
    Write-Host "    IPA ready: $ipaPath"
    exit 0
}

if (Get-Process sideloadly -ErrorAction SilentlyContinue) {
    Write-Step 'Stopping the running Sideloadly so it picks up the new IPA'
    Get-Process sideloadly -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep -Seconds 2
}

Write-Step "Launching $(Split-Path $sideloadlyPath -Leaf) with $ipaName"
Start-Process -FilePath $sideloadlyPath -ArgumentList ('"{0}"' -f $ipaPath)

Write-Host ''
Write-Host 'Remaining manual steps in Sideloadly:' -ForegroundColor Yellow
Write-Host '  1. Check the IPA path shown in the window is the one printed below.'
Write-Host '  2. Pick the iPhone/iPad, enter the Apple ID (app-specific password for 2FA).'
Write-Host '  3. Press Start and wait for the success message.'
Write-Host '  4. On the device: Settings > General > VPN & Device Management > trust the developer app.'
Write-Host ''
Write-Host "IPA: $ipaPath" -ForegroundColor Green
