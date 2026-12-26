@echo off
setlocal enabledelayedexpansion
title tundra-nh-v2 Userspace Fixes

echo ============================================
echo  tundra-los24-bakasu-nh-v2 Userspace Fixes
echo ============================================
echo.

set "ADB="
where adb >nul 2>&1
if %ERRORLEVEL% EQU 0 (
    set "ADB=adb"
) else if exist "C:\Users\Monu\Downloads\scrcpy-win64-v5.2\scrcpy-win64-v5.2\adb.exe" (
    set "ADB=C:\Users\Monu\Downloads\scrcpy-win64-v5.2\scrcpy-win64-v5.2\adb.exe"
) else (
    echo [FAIL] Could not find adb in PATH or fallback scrcpy folder.
    echo        Install Android platform-tools or edit the fallback path in run.bat.
    pause
    exit /b 1
)

echo Using ADB: %ADB%
echo.

set "ONLINE="
for /f "tokens=1,2" %%A in ('"%ADB%" devices') do (
    if "%%B"=="device" set "ONLINE=%%A"
)
if not defined ONLINE (
    echo [FAIL] No online ADB device detected ^(USB or wireless^).
    echo        Check USB debugging / adb connect ^<ip:port^> and re-run.
    pause
    exit /b 1
)
echo [PASS] Connected device: %ONLINE%
echo.

set "SCRIPT=%~dp0apply-nh-fixes.sh"
if not exist "%SCRIPT%" (
    echo [FAIL] Missing apply-nh-fixes.sh next to run.bat.
    pause
    exit /b 1
)

echo Pushing apply-nh-fixes.sh to /data/local/tmp/...
"%ADB%" -s "%ONLINE%" push "%SCRIPT%" /data/local/tmp/apply-nh-fixes.sh
if %ERRORLEVEL% NEQ 0 (
    echo [FAIL] Failed to push apply-nh-fixes.sh.
    pause
    exit /b 1
)

echo Running apply-nh-fixes.sh as root ^(su^)...
echo.
"%ADB%" -s "%ONLINE%" shell "su -c 'chmod 755 /data/local/tmp/apply-nh-fixes.sh && sh /data/local/tmp/apply-nh-fixes.sh'"
set "RC=%ERRORLEVEL%"

echo.
echo Cleaning up /data/local/tmp/apply-nh-fixes.sh...
"%ADB%" -s "%ONLINE%" shell "rm -f /data/local/tmp/apply-nh-fixes.sh" >nul 2>&1

if %RC% EQU 0 (
    echo [PASS] apply-nh-fixes.sh completed. Review any WARN lines above.
) else (
    echo [WARN] apply-nh-fixes.sh exited with code %RC%. Confirm root ^(su^) is granted.
)
echo.
pause
exit /b %RC%
