@echo off
title Windows 11 C盘深度清理工具
color 0A

:: 自动获取管理员权限
>nul 2>&1 "%SYSTEMROOT%\system32\cacls.exe" "%SYSTEMROOT%\system32\config\system"
if '%errorlevel%' NEQ '0' (
    echo 正在请求管理员权限，请在弹窗中点击“是”...
    goto UACPrompt
) else ( goto gotAdmin )

:UACPrompt
    echo Set UAC = CreateObject^("Shell.Application"^) > "%temp%\getadmin.vbs"
    echo UAC.ShellExecute "%~s0", "", "", "runas", 1 >> "%temp%\getadmin.vbs"
    "%temp%\getadmin.vbs"
    exit /B

:gotAdmin
    if exist "%temp%\getadmin.vbs" ( del "%temp%\getadmin.vbs" )
    pushd "%CD%"
    CD /D "%~dp0"

echo ========================================================
echo           Windows 11 C盘安全深度清理脚本
echo   清理范围：系统临时文件、更新缓存、日志文件、浏览器缓存
echo ========================================================
echo.
pause

echo [1/6] 正在清理用户及系统临时文件...
del /f /s /q "%temp%\*.*" >nul 2>&1
for /d %%p in ("%temp%\*.*") do rmdir "%%p" /s /q >nul 2>&1
del /f /s /q "C:\Windows\Temp\*.*" >nul 2>&1
for /d %%p in ("C:\Windows\Temp\*.*") do rmdir "%%p" /s /q >nul 2>&1

echo [2/6] 正在停止更新服务并清理 Windows 更新缓存...
net stop wuauserv >nul 2>&1
net stop bits >nul 2>&1
del /f /s /q "C:\Windows\SoftwareDistribution\Download\*.*" >nul 2>&1
for /d %%p in ("C:\Windows\SoftwareDistribution\Download\*.*") do rmdir "%%p" /s /q >nul 2>&1
net start wuauserv >nul 2>&1
net start bits >nul 2>&1

echo [3/6] 正在清理系统日志、错误报告及预读取缓存...
del /f /s /q "C:\Windows\Logs\*.*" >nul 2>&1
del /f /s /q "C:\Windows\Prefetch\*.*" >nul 2>&1
del /f /s /q "%ProgramData%\Microsoft\Windows\WER\*.*" >nul 2>&1

echo [4/6] 正在清理 Edge 浏览器缓存及 DNS 缓存...
del /f /s /q "%LocalAppData%\Microsoft\Edge\User Data\Default\Cache\*.*" >nul 2>&1
ipconfig /flushdns >nul 2>&1

echo [5/6] 正在运行 Windows 组分存储清理 (清理旧版更新备份，耗时较长请耐心等待)...
Dism.exe /online /Cleanup-Image /StartComponentCleanup

echo [6/6] 正在清理回收站...
rd /s /q C:\$Recycle.Bin >nul 2>&1

echo.
echo ========================================================
echo                 清理完成！C盘空间已释放。
echo ========================================================
pause
