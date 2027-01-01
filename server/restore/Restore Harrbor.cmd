@echo off
setlocal EnableExtensions
title Restore Harrbor
rem Starts the restore on a new server, or opens a trial copy. Nothing is kept
rem here but the server's address and a key of this tool's own.
set "KEEP=%LOCALAPPDATA%\HarrborRestore"
set "SCRIPT=https://raw.githubusercontent.com/Howlesh3347/harrbor/main/server/restore/restore.sh"
where ssh >nul 2>nul || (echo This PC has no SSH. Turn on "OpenSSH Client" in Windows Settings, Optional features. & goto end)
if not exist "%KEEP%" mkdir "%KEEP%"
cd /d "%KEEP%" || goto end
set "SSH=ssh -i key -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=known_hosts -o ServerAliveInterval=30 -o ConnectTimeout=20"

echo.
echo   RESTORE HARRBOR
echo.
echo   Have these ready:
echo     1. The new server's IP address and its password
echo     2. The name and password of your Hetzner Storage Box
echo     3. The password your backup is locked with
echo.
echo   The server must be new or freshly reinstalled, with Ubuntu 24.04.
echo.
echo     1  Restore, or go on with a restore that stopped
echo     2  Open a trial copy that is ready
echo.
set "TODO="
set /p "TODO=Type 1 or 2: "

:address
set "LAST="
set "IP="
if exist server.txt set /p LAST=<server.txt
echo.
if defined LAST (set /p "IP=Server's IP address (Enter for %LAST%): ") else (set /p "IP=Server's IP address: ")
if not defined IP set "IP=%LAST%"
echo(%IP%| findstr /r /x "[0-9][0-9.]*[0-9]" >nul || (echo That does not look like an IP address. & goto address)
set "WHO="
set /p "WHO=User name on the server (Enter for root): "
if not defined WHO set "WHO=root"
set "SUDO=sudo "
if /i "%WHO%"=="root" set "SUDO="
>server.txt echo %IP%

if not exist key ssh-keygen -q -t ed25519 -N "" -C harrbor-restore -f key
%SSH% -o BatchMode=yes %WHO%@%IP% true >nul 2>nul && goto connected

rem A reinstalled server has a new identity at the same address.
if exist known_hosts del known_hosts
echo.
echo If your provider gave you a key file for this server, drag it here and press Enter.
set "KEYFILE="
set /p "KEYFILE=Otherwise just press Enter: "
set "WITH="
if defined KEYFILE set KEYFILE=%KEYFILE:"=%
if defined KEYFILE set WITH=-i "%KEYFILE%"
echo.
if not defined KEYFILE echo Type the server's password. Nothing shows while you type.
type key.pub | ssh %WITH% -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=known_hosts -o ConnectTimeout=20 %WHO%@%IP% "mkdir -p ~/.ssh && chmod 700 ~/.ssh && cat >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys"
%SSH% -o BatchMode=yes %WHO%@%IP% true >nul 2>nul && goto connected
echo.
echo That did not connect. Check the address and the password.
goto address

:connected
echo Connected.
if "%TODO%"=="2" goto view
%SSH% -t %WHO%@%IP% "curl -fsSL %SCRIPT% -o harrbor-restore.sh && %SUDO%bash harrbor-restore.sh"
if "%ERRORLEVEL%"=="10" goto view
goto end

:view
echo.
echo Opening the trial copy. Keep this window open while you look around.
echo.
echo   Nextcloud and Strata   http://localhost:8081
echo   Wealthfolio            http://localhost:8088
echo.
echo Sign in with your usual names and passwords. Close this window to stop.
start "" /b cmd /c "ping -n 9 127.0.0.1 >nul & start http://localhost:8081"
%SSH% -o ExitOnForwardFailure=yes -L 8080:127.0.0.1:8080 -L 8081:127.0.0.1:8081 -L 8082:127.0.0.1:8082 -L 8088:127.0.0.1:8088 %WHO%@%IP% "%SUDO%bash harrbor-restore.sh view && sleep infinity"

:end
echo.
pause
