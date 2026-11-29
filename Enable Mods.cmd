@echo off
pwsh.exe -NoProfile -File "%~dp0Scripts\Manage-Mods.ps1" -Action Enable
set "result=%errorlevel%"
echo Exit code: %result%
pause
exit /b %result%
