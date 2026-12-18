@echo off
rem ===================================================================
rem  mkiso-run.cmd - Gdisk-Mkiso Windows runtime loader
rem -------------------------------------------------------------------
rem  Called by boot\Gdisk-Mkiso\*.cmd with GK_SCRIPT + GK_SCRIPT_DIR set.
rem
rem  1. Picks the portable MSYS2 runtime (first match wins):
rem       %GDISK_RUNTIME%\bin                       override (used as-is)
rem       <this folder>\bin                         unpacked by hand
rem       %LOCALAPPDATA%\Gdisk-Mkiso\runtime-N\bin  default (N = archive size)
rem  2. Unpacks bin.tar.xz there on first use with Windows' own tar.exe
rem     (bsdtar, xz capable on Windows 11). The Gdisk tree is never
rem     written to, so a read-only stick / ISO works too.
rem  3. Runs the bash builder, pauses when double-clicked.
rem ===================================================================
setlocal EnableExtensions DisableDelayedExpansion
set "GK_HERE=%~dp0"
set "GK_HERE=%GK_HERE:~0,-1%"
set "GK_ARCHIVE=%GK_HERE%\bin.tar.xz"
set "GK_RC=1"
set "GK_BASE="
if "%GK_SCRIPT_DIR:~-1%"=="\" set "GK_SCRIPT_DIR=%GK_SCRIPT_DIR:~0,-1%"

if defined GDISK_RUNTIME set "GK_RT=%GDISK_RUNTIME%" & goto :have_rt
if exist "%GK_HERE%\bin\usr\bin\bash.exe" set "GK_RT=%GK_HERE%" & goto :have_rt
if not exist "%GK_ARCHIVE%" goto :no_archive

for %%F in ("%GK_ARCHIVE%") do set "GK_STAMP=%%~zF"
set "GK_BASE=%LOCALAPPDATA%\Gdisk-Mkiso"
if not defined LOCALAPPDATA set "GK_BASE=%TEMP%\Gdisk-Mkiso"
set "GK_RT=%GK_BASE%\runtime-%GK_STAMP%"

:check_rt
if exist "%GK_RT%\.complete" if exist "%GK_RT%\bin\usr\bin\bash.exe" goto :have_rt
echo [+] First run: unpacking the portable runtime
echo     from %GK_ARCHIVE%
echo     to   %GK_RT%
if exist "%GK_RT%" rmdir /s /q "%GK_RT%"
mkdir "%GK_RT%" 2>nul
if not exist "%GK_RT%" goto :unpack_failed
"%SystemRoot%\System32\tar.exe" -xf "%GK_ARCHIVE%" -C "%GK_RT%"
if errorlevel 1 goto :unpack_failed
if not exist "%GK_RT%\bin\usr\bin\bash.exe" goto :unpack_failed
echo ok>"%GK_RT%\.complete"
echo [+] Runtime ready
echo.
rem drop runtimes unpacked from older bin.tar.xz versions
if defined GK_BASE for /d %%D in ("%GK_BASE%\runtime-*") do if /i not "%%~fD"=="%GK_RT%" rmdir /s /q "%%~fD" 2>nul

:have_rt
set "GK_BIN=%GK_RT%\bin"
if not exist "%GK_BIN%\usr\bin\bash.exe" goto :no_bash
if not exist "%GK_BIN%\tmp" mkdir "%GK_BIN%\tmp" 2>nul
if exist "%GK_BIN%\etc\fstab" goto :env
if not exist "%GK_BIN%\etc" mkdir "%GK_BIN%\etc" 2>nul
>"%GK_BIN%\etc\fstab" echo none / cygdrive binary,posix=0,noacl,user 0 0
>>"%GK_BIN%\etc\fstab" echo none /tmp usertemp binary,posix=0,noacl 0 0

:env
set "PATH=%GK_BIN%\usr\bin;%GK_BIN%\ucrt64\bin;%PATH%"
set "MSYSTEM=MSYS"
set "CHERE_INVOKING=1"
set "TERM=xterm-256color"
set "LANG=C.UTF-8"
set "TMPDIR="
set "MTOOLS_SKIP_CHECK=1"
if not defined HOME set "HOME=%USERPROFILE%"
for /f "usebackq delims=" %%P in (`call "%GK_BIN%\usr\bin\cygpath.exe" -u "%GK_SCRIPT_DIR%"`) do set "GK_SD_POSIX=%%P"
for /f "usebackq delims=" %%P in (`call "%GK_BIN%\usr\bin\cygpath.exe" -u "%GK_HERE%"`) do set "GK_HERE_POSIX=%%P"

rem UTF-8 console for the banner glyphs, restored afterwards
set "GK_OLDCP="
for /f "tokens=2 delims=:" %%C in ('chcp') do set "GK_OLDCP=%%C"
if defined GK_OLDCP set "GK_OLDCP=%GK_OLDCP: =%"
if defined GK_OLDCP set "GK_OLDCP=%GK_OLDCP:.=%"
chcp 65001 >nul

if /i "%GK_SCRIPT%"=="--shell" goto :shell
"%GK_BIN%\usr\bin\bash.exe" "%GK_SD_POSIX%/%GK_SCRIPT%" %*
set "GK_RC=%ERRORLEVEL%"
goto :done

:shell
cd /d "%GK_SCRIPT_DIR%"
"%GK_BIN%\usr\bin\bash.exe" --rcfile "%GK_HERE_POSIX%/mkiso-shellrc" -i
set "GK_RC=%ERRORLEVEL%"
goto :done

:no_archive
echo [x] Portable runtime not found: %GK_ARCHIVE%
echo     Expected boot\grub\mkiso-bin\bin.tar.xz in the Gdisk tree,
echo     or set GDISK_RUNTIME to a folder that holds bin\usr\bin\bash.exe
goto :end

:no_bash
echo [x] No bash.exe in %GK_BIN%\usr\bin
goto :end

:unpack_failed
echo.
echo [x] Could not unpack %GK_ARCHIVE%
echo     Windows 11 tar.exe handles .tar.xz. On older Windows 10 builds
echo     tar.exe has no xz support: unpack bin.tar.xz with 7-Zip into
echo     %GK_HERE%
echo     so that bin\usr\bin\bash.exe sits next to bin.tar.xz, then run again.
if defined GK_BASE if exist "%GK_RT%" rmdir /s /q "%GK_RT%"
goto :end

:done
if defined GK_OLDCP chcp %GK_OLDCP% >nul

:end
rem pause only when double-clicked: Explorer runs "cmd /c" with no arguments
if defined GDISK_NOPAUSE exit /b %GK_RC%
if not "%~1"=="" exit /b %GK_RC%
if /i "%GK_SCRIPT%"=="--shell" exit /b %GK_RC%
setlocal EnableDelayedExpansion
set "GK_CMDL=!cmdcmdline!"
if /i "!GK_CMDL:/c=!"=="!GK_CMDL!" exit /b %GK_RC%
echo.
pause
exit /b %GK_RC%
