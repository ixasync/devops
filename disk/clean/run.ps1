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
Write-Host "   Scope: Temp, Update Cache, Logs, Browser Cache" -ForegroundColor Cyan
Write-Host "========================================================" -ForegroundColor Cyan
Write-Host ""

function Clear-TargetFolder {
    param ([string]$Path)
    if (Test-Path $Path) {
        Get-ChildItem -Path $Path -Force -Recurse | Remove-Item -Force -Recurse
    }
}

Write-Host "[1/6] Cleaning User and System Temp files..." -ForegroundColor Green
Clear-TargetFolder "$env:TEMP\*"
Clear-TargetFolder "C:\Windows\Temp\*"

Write-Host "[2/6] Stopping Update services and cleaning Update Cache..." -ForegroundColor Green
Stop-Service -Name wuauserv -Force
Stop-Service -Name bits -Force
Clear-TargetFolder "C:\Windows\SoftwareDistribution\Download\*"
Start-Service -Name wuauserv
Start-Service -Name bits

Write-Host "[3/6] Cleaning System Logs, Error Reports, and Prefetch..." -ForegroundColor Green
Clear-TargetFolder "C:\Windows\Logs\*"
Clear-TargetFolder "C:\Windows\Prefetch\*"
Clear-TargetFolder "$env:ProgramData\Microsoft\Windows\WER\*"

Write-Host "[4/6] Cleaning Edge Browser Cache and DNS Cache..." -ForegroundColor Green
Clear-TargetFolder "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Cache\*"
Clear-DnsClientCache

Write-Host "[5/6] Running DISM Component Cleanup (This may take a few minutes)..." -ForegroundColor Green
Dism.exe /online /Cleanup-Image /StartComponentCleanup

Write-Host "[6/6] Emptying Recycle Bin..." -ForegroundColor Green
Clear-RecycleBin -DriveLetter C -Force

$AfterFree = (Get-PSDrive C).Free
$FreedMB = [math]::Round(($AfterFree - $BeforeFree) / 1MB, 2)
if ($FreedMB -lt 0) { $FreedMB = 0 }

Write-Host ""
Write-Host "========================================================" -ForegroundColor Cyan
Write-Host "  Cleanup Complete! Space Freed: $FreedMB MB" -ForegroundColor Yellow
Write-Host "========================================================" -ForegroundColor Cyan
Read-Host "Press Enter to exit"
