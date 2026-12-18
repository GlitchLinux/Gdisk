@echo off
rem ===================================================================
rem  mkiso-shell.cmd - bash shell with xorriso, mtools, mkfs.vfat (Windows)
rem  Usage: mkiso-shell.cmd   (opens in this folder, drives are /c /d /e)
rem  Starts an interactive bash on the portable MSYS2 runtime in
rem  ..\grub\mkiso-bin\bin.tar.xz (unpacked once to %%LOCALAPPDATA%%).
rem ===================================================================
setlocal EnableExtensions DisableDelayedExpansion
set "GK_SCRIPT=--shell"
set "GK_SCRIPT_DIR=%~dp0"
if not exist "%~dp0..\grub\mkiso-bin\mkiso-run.cmd" goto :missing
call "%~dp0..\grub\mkiso-bin\mkiso-run.cmd" %*
exit /b %ERRORLEVEL%
:missing
echo [x] Missing ..\grub\mkiso-bin\mkiso-run.cmd - run this from inside a Gdisk tree
pause
exit /b 1
