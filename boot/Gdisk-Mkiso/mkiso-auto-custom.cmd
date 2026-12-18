@echo off
rem ===================================================================
rem  mkiso-auto-custom.cmd - Gdisk v3.2 ISO Compiler, unattended (Windows)
rem  Usage: mkiso-auto-custom.cmd [source-dir] [output.iso]
rem  Runs mkiso-auto-custom.sh from this folder on the portable MSYS2 runtime in
rem  ..\grub\mkiso-bin\bin.tar.xz (unpacked once to %%LOCALAPPDATA%%).
rem ===================================================================
setlocal EnableExtensions DisableDelayedExpansion
set "GK_SCRIPT=mkiso-auto-custom.sh"
set "GK_SCRIPT_DIR=%~dp0"
if not exist "%~dp0..\grub\mkiso-bin\mkiso-run.cmd" goto :missing
call "%~dp0..\grub\mkiso-bin\mkiso-run.cmd" %*
exit /b %ERRORLEVEL%
:missing
echo [x] Missing ..\grub\mkiso-bin\mkiso-run.cmd - run this from inside a Gdisk tree
pause
exit /b 1
