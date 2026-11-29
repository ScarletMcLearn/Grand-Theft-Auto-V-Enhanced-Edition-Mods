@echo off
where pwsh.exe >nul 2>nul
if errorlevel 1 (
  echo PowerShell 7 ^(pwsh.exe^) was not found in PATH.
  pause
  exit /b 1
)
pwsh.exe -NoProfile -File "%~dp0GTA V Enhanced Mods\Scripts\Manage-Mods.ps1" -Action Restore -Interactive %*
set "result=%errorlevel%"
echo Exit code: %result%
pause
exit /b %result%
