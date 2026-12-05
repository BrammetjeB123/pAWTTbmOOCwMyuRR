# Bijzaak Studio's - bouwt de Rust (Tauri) app en maakt een Windows-setup (.exe)
# Gebruik: dubbelklik build-setup.bat  (of: powershell -ExecutionPolicy Bypass -File build-setup.ps1)

$ErrorActionPreference = "Stop"
Set-Location -Path $PSScriptRoot

function Step($msg) { Write-Host ""; Write-Host "==> $msg" -ForegroundColor Cyan }

function Refresh-Path {
    $machine = [Environment]::GetEnvironmentVariable("Path", "Machine")
    $user    = [Environment]::GetEnvironmentVariable("Path", "User")
    $env:Path = "$machine;$user;$env:USERPROFILE\.cargo\bin"
}

function Have($cmd) { return [bool](Get-Command $cmd -ErrorAction SilentlyContinue) }

function Winget-Install($id, $extra) {
    if (-not (Have "winget")) {
        throw "winget niet gevonden. Installeer '$id' handmatig en start dit script opnieuw."
    }
    $args = @("install", "--id", $id, "-e", "--accept-package-agreements", "--accept-source-agreements")
    if ($extra) { $args += $extra }
    & winget @args
    Refresh-Path
}

Refresh-Path

# 1. Visual Studio Build Tools (C++ linker voor Rust op Windows)
Step "Controleren: Visual Studio C++ Build Tools"
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$hasMsvc = $false
if (Test-Path $vswhere) {
    $found = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if ($found) { $hasMsvc = $true }
}
if (-not $hasMsvc) {
    Write-Host "C++ Build Tools ontbreken, installeren (kan even duren)..."
    Winget-Install "Microsoft.VisualStudio.2022.BuildTools" @("--override", "--wait --quiet --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended")
}

# 2. Rust
Step "Controleren: Rust"
if (-not (Have "cargo")) {
    Winget-Install "Rustlang.Rustup" $null
    if (-not (Have "rustup")) { throw "Rustup is geinstalleerd, maar niet gevonden. Open een nieuw venster en draai het script opnieuw." }
    & rustup default stable-msvc
}
& cargo --version

# 3. Node.js
Step "Controleren: Node.js"
if (-not (Have "node")) {
    Winget-Install "OpenJS.NodeJS.LTS" $null
    if (-not (Have "node")) { throw "Node.js is geinstalleerd, maar niet gevonden. Open een nieuw venster en draai het script opnieuw." }
}
& node --version

# 4. ffmpeg / ffprobe (sidecars die de app meelevert)
Step "Controleren: ffmpeg en ffprobe"
$binDir = Join-Path $PSScriptRoot "src-tauri\binaries"
$ffmpeg  = Join-Path $binDir "ffmpeg-x86_64-pc-windows-msvc.exe"
$ffprobe = Join-Path $binDir "ffprobe-x86_64-pc-windows-msvc.exe"
if (-not ((Test-Path $ffmpeg) -and (Test-Path $ffprobe) -and ((Get-Item $ffmpeg).Length -gt 1MB))) {
    Write-Host "Downloaden van ffmpeg (ongeveer 100 MB)..."
    $zip = Join-Path $env:TEMP "ffmpeg-release-essentials.zip"
    $tmp = Join-Path $env:TEMP "ffmpeg-extract"
    if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
    $ProgressPreference = "SilentlyContinue"
    Invoke-WebRequest -Uri "https://www.gyan.dev/ffmpeg/builds/ffmpeg-release-essentials.zip" -OutFile $zip
    Expand-Archive -Path $zip -DestinationPath $tmp -Force
    $bin = Join-Path (Get-ChildItem -Path $tmp -Directory | Select-Object -First 1).FullName "bin"
    New-Item -ItemType Directory -Force -Path $binDir | Out-Null
    Copy-Item (Join-Path $bin "ffmpeg.exe")  $ffmpeg  -Force
    Copy-Item (Join-Path $bin "ffprobe.exe") $ffprobe -Force
    Remove-Item $zip, $tmp -Recurse -Force
}

# 5. Frontend-dependencies
Step "npm-pakketten installeren"
if (Test-Path "package-lock.json") { & npm ci } else { & npm install }
if ($LASTEXITCODE -ne 0) { throw "npm install is mislukt." }

# 6. Bouwen + setup maken (NSIS -> een enkele setup.exe)
Step "Draaiende app/ffmpeg afsluiten (bestanden kunnen anders vergrendeld zijn)"
Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(ikoch|Bijzaak.*|ffmpeg.*|ffprobe.*|makensis)$' } | ForEach-Object {
    Write-Host "  afsluiten: $($_.Name)"
    Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue
}
Start-Sleep -Seconds 2

if ($PSScriptRoot -match '\\(Downloads|Desktop|Documents|OneDrive)') {
    Write-Host "Tip: staat de map in Downloads/Bureaublad/OneDrive, dan kan Windows Defender of OneDrive bestanden vergrendelen. Zet de map bij 'Access is denied' in bijvoorbeeld C:\\dev\\iKoch-main." -ForegroundColor Yellow
}

Step "App bouwen en setup maken (eerste keer duurt een paar minuten)"
& npx tauri build --bundles nsis --verbose
if ($LASTEXITCODE -ne 0) { throw "tauri build is mislukt. Zie de foutmelding hierboven." }

# 7. Setup verzamelen
Step "Setup klaarzetten"
$outDir = Join-Path $PSScriptRoot "Setup"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$installers = @()
foreach ($dir in @("target\release\bundle\nsis", "src-tauri\target\release\bundle\nsis")) {
    $p = Join-Path $PSScriptRoot $dir
    if (Test-Path $p) { $installers += Get-ChildItem -Path $p -Filter "*-setup.exe" }
}
if ($installers.Count -eq 0) { throw "Geen setup.exe gevonden na het bouwen." }
foreach ($f in $installers) { Copy-Item $f.FullName $outDir -Force }

Write-Host ""
Write-Host "Klaar! Je setup staat in:" -ForegroundColor Green
Get-ChildItem $outDir -Filter "*.exe" | ForEach-Object { Write-Host "  $($_.FullName)" }
Invoke-Item $outDir
