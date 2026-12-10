# Auto-elevate to Administrator
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "Requesting Administrator privileges, please click 'Yes'..." -ForegroundColor Yellow
    Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs
    exit
}

$ErrorActionPreference = "SilentlyContinue"
$Host.UI.RawUI.WindowTitle = "Windows 11 C-Drive Deep Cleaner"

$BeforeFree = (Get-PSDrive C).Free

Write-Host "========================================================" -ForegroundColor Cyan
Write-Host "         Windows 11 C-Drive Safe Deep Cleaner" -ForegroundColor Cyan
Write-Host "   Scope: System, Updates, User Caches, Residual Scan" -ForegroundColor Cyan
Write-Host "========================================================" -ForegroundColor Cyan
Write-Host ""

function Clear-TargetFolder {
    param ([string]$Path)
    if (Test-Path $Path) {
        Get-ChildItem -Path $Path -Force -Recurse | Remove-Item -Force -Recurse
    }
}

Write-Host "[1/8] Cleaning User and System Temp files..." -ForegroundColor Green
Clear-TargetFolder "$env:TEMP\*"
Clear-TargetFolder "C:\Windows\Temp\*"

Write-Host "[2/8] Stopping Update services and cleaning Update Cache..." -ForegroundColor Green
Stop-Service -Name wuauserv -Force
Stop-Service -Name bits -Force
Clear-TargetFolder "C:\Windows\SoftwareDistribution\Download\*"
Start-Service -Name wuauserv
Start-Service -Name bits

Write-Host "[3/8] Cleaning System Logs, Error Reports, and Prefetch..." -ForegroundColor Green
Clear-TargetFolder "C:\Windows\Logs\*"
Clear-TargetFolder "C:\Windows\Prefetch\*"
Clear-TargetFolder "$env:ProgramData\Microsoft\Windows\WER\*"

Write-Host "[4/8] Cleaning Browser Caches (Edge & Chrome) and DNS..." -ForegroundColor Green
Clear-TargetFolder "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Cache\*"
Clear-TargetFolder "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Code Cache\*"
Clear-TargetFolder "$env:LOCALAPPDATA\Google\Chrome\User Data\Default\Cache\*"
Clear-TargetFolder "$env:LOCALAPPDATA\Google\Chrome\User Data\Default\Code Cache\*"
Clear-DnsClientCache

Write-Host "[5/8] Running DISM Component Cleanup (Takes a few minutes)..." -ForegroundColor Green
Dism.exe /online /Cleanup-Image /StartComponentCleanup

Write-Host "[6/8] Cleaning Safe User Directory Caches (CrashDumps, Icon/Thumb Cache, Dev Caches)..." -ForegroundColor Green
# 1. Windows Explorer thumbnail & icon caches (will rebuild automatically)
Stop-Process -Name explorer -Force
Clear-TargetFolder "$env:LOCALAPPDATA\Microsoft\Windows\Explorer\thumbcache_*.db"
Clear-TargetFolder "$env:LOCALAPPDATA\Microsoft\Windows\Explorer\iconcache_*.db"
Start-Process explorer.exe

# 2. App crash dumps & Squirrel installer temp packages
Clear-TargetFolder "$env:LOCALAPPDATA\CrashDumps\*"
Clear-TargetFolder "$env:LOCALAPPDATA\SquirrelTemp\*"
Clear-TargetFolder "$env:LOCALAPPDATA\Temp\*"

# 3. Safe developer package caches (only deletes downloaded archives, keeps installed environments)
Clear-TargetFolder "$env:LOCALAPPDATA\pip\cache\*"
Clear-TargetFolder "$env:LOCALAPPDATA\npm-cache\*"
Clear-TargetFolder "$env:APPDATA\npm-cache\*"
Clear-TargetFolder "$env:LOCALAPPDATA\NuGet\v3-cache\*"

Write-Host "[7/8] Emptying Recycle Bin..." -ForegroundColor Green
Clear-RecycleBin -DriveLetter C -Force

$AfterFree = (Get-PSDrive C).Free
$FreedMB = [math]::Round(($AfterFree - $BeforeFree) / 1MB, 2)
if ($FreedMB -lt 0) { $FreedMB = 0 }

Write-Host ""
Write-Host "========================================================" -ForegroundColor Cyan
Write-Host "  Cleanup Complete! Space Freed: $FreedMB MB" -ForegroundColor Yellow
Write-Host "========================================================" -ForegroundColor Cyan
Write-Host ""

Write-Host "[8/8] Scanning User AppData for Large Folders (> 150MB) to check for uninstalled software..." -ForegroundColor Green
$ScanPaths = @("$env:LOCALAPPDATA", "$env:APPDATA")
$IgnoreList = @("Microsoft", "Windows", "Packages", "Temp", "Google", "Mozilla", "Programs", "ConnectedDevicesPlatform")

$LargeFolders = foreach ($Base in $ScanPaths) {
    Get-ChildItem -Path $Base -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $IgnoreList -notcontains $_.Name } | ForEach-Object {
        $Size = (Get-ChildItem $_.FullName -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
        if ($Size -gt 150MB) {
            [PSCustomObject]@{
                "Size(MB)"     = [math]::Round($Size / 1MB, 2)
                "FolderName"   = $_.Name
                "LastModified" = $_.LastWriteTime.ToString("yyyy-MM-dd")
                "FullPath"     = $_.FullName
            }
        }
    }
}

if ($LargeFolders) {
    Write-Host "Found the following large folders in your user directory (Review before deleting):" -ForegroundColor Yellow
    $LargeFolders | Sort-Object "Size(MB)" -Descending | Select-Object -First 20 | Format-Table -AutoSize
    Write-Host "To delete an uninstalled app folder, run: Remove-Item -Path 'FullPath' -Recurse -Force" -ForegroundColor Gray
} else {
    Write-Host "No suspicious large folders (> 150MB) found in AppData." -ForegroundColor Green
}

Read-Host "Press Enter to exit"
