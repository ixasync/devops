# 自动请求管理员权限
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "正在请求管理员权限，请在弹窗中点击“是”..." -ForegroundColor Yellow
    Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs
    exit
}

$ErrorActionPreference = "SilentlyContinue"
$Host.UI.RawUI.WindowTitle = "Windows 11 C盘深度清理工具 (PowerShell版)"

# 记录清理前的 C 盘可用空间
$BeforeFree = (Get-PSDrive C).Free

Write-Host "========================================================" -ForegroundColor Cyan
Write-Host "           Windows 11 C盘安全深度清理脚本" -ForegroundColor Cyan
Write-Host "   清理范围：临时文件、更新缓存、系统日志、浏览器缓存" -ForegroundColor Cyan
Write-Host "========================================================" -ForegroundColor Cyan
Write-Host ""

# 辅助清理函数
function Clear-TargetFolder {
    param ([string]$Path)
    if (Test-Path $Path) {
        Get-ChildItem -Path $Path -Force -Recurse | Remove-Item -Force -Recurse
    }
}

Write-Host "[1/6] 正在清理用户及系统临时文件..." -ForegroundColor Green
Clear-TargetFolder "$env:TEMP\*"
Clear-TargetFolder "C:\Windows\Temp\*"

Write-Host "[2/6] 正在停止更新服务并清理 Windows 更新缓存..." -ForegroundColor Green
Stop-Service -Name wuauserv -Force
Stop-Service -Name bits -Force
Clear-TargetFolder "C:\Windows\SoftwareDistribution\Download\*"
Start-Service -Name wuauserv
Start-Service -Name bits

Write-Host "[3/6] 正在清理系统日志、错误报告及预读取缓存..." -ForegroundColor Green
Clear-TargetFolder "C:\Windows\Logs\*"
Clear-TargetFolder "C:\Windows\Prefetch\*"
Clear-TargetFolder "$env:ProgramData\Microsoft\Windows\WER\*"

Write-Host "[4/6] 正在清理 Edge 浏览器缓存及 DNS 缓存..." -ForegroundColor Green
Clear-TargetFolder "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Cache\*"
Clear-DnsClientCache

Write-Host "[5/6] 正在运行 Windows 组件存储清理 (清理旧版更新备份，耗时较长请耐心等待)..." -ForegroundColor Green
Dism.exe /online /Cleanup-Image /StartComponentCleanup

Write-Host "[6/6] 正在清空回收站..." -ForegroundColor Green
Clear-RecycleBin -DriveLetter C -Force

# 计算释放的总空间
$AfterFree = (Get-PSDrive C).Free
$FreedMB = [math]::Round(($AfterFree - $BeforeFree) / 1MB, 2)
if ($FreedMB -lt 0) { $FreedMB = 0 }

Write-Host ""
Write-Host "========================================================" -ForegroundColor Cyan
Write-Host "  清理完成！本次共释放 C 盘空间：$FreedMB MB" -ForegroundColor Yellow
Write-Host "========================================================" -ForegroundColor Cyan
Read-Host "按回车键退出"
