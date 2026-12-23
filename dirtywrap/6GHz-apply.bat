@echo off
chcp 65001 >nul
setlocal EnableExtensions
cd /d "%~dp0"
set "SCRIPT=6ghz-apply.sh"
set "MODE="
set "RC=1"

rem ============================================================================
rem  PICO Space Pro (B3110) 6GHz Wi-Fi Country Code Utility - DirtyWrap edition
rem  Double-click to write the country-code override (in memory, until reboot).
rem  See README.txt first. Save any unsaved work on the headset before running.
rem ============================================================================
echo ============================================================================
echo  [6GHz-apply] 写入 Wi-Fi 国家码 override = US（仅内存，重启失效）
echo  运行前请保存头显内未保存的内容；全程约 3 分钟，请勿拔线。
echo ============================================================================
echo.

if not exist "%SCRIPT%" (
    echo [ERROR] Cannot find "%SCRIPT%" next to this .bat file.
    goto :done
)

set "BASH_EXE="
rem -- 1) Git for Windows from Registry --------------------------------------
for %%K in ("HKLM\SOFTWARE\GitForWindows" "HKCU\SOFTWARE\GitForWindows" "HKLM\SOFTWARE\WOW6432Node\GitForWindows") do (
    if not defined BASH_EXE (
        for /f "tokens=2,*" %%A in ('reg query %%K /v InstallPath 2^>nul ^| "%SystemRoot%\System32\find.exe" /i "InstallPath"') do (
            call :try_bash "%%B\bin\bash.exe"
        )
    )
)
rem -- 2) Common Git / MSYS2 install paths -----------------------------------
call :try_bash "%ProgramFiles%\Git\bin\bash.exe"
call :try_bash "%ProgramFiles(x86)%\Git\bin\bash.exe"
call :try_bash "%LOCALAPPDATA%\Programs\Git\bin\bash.exe"
call :try_bash "%USERPROFILE%\scoop\apps\git\current\bin\bash.exe"
call :try_bash "C:\msys64\usr\bin\bash.exe"
rem -- 3) Any non-WSL bash on PATH -------------------------------------------
if not defined BASH_EXE (
    for /f "delims=" %%P in ('where bash 2^>nul') do (
        call :try_bash "%%P"
    )
)

if not defined BASH_EXE goto :nobash

echo Running %SCRIPT% %MODE% ...
echo.
"%BASH_EXE%" "%SCRIPT%" %MODE%
set "RC=%ERRORLEVEL%"
goto :done

:nobash
echo [ERROR] No suitable bash found. Please install Git for Windows first:
echo         https://git-scm.com/downloads
set "RC=1"
goto :done

:try_bash
if defined BASH_EXE exit /b 0
set "CAND=%~1"
if not defined CAND exit /b 0
if not exist "%CAND%" exit /b 0
echo "%CAND%" | "%SystemRoot%\System32\findstr.exe" /i /c:"\System32\bash.exe" /c:"\WindowsApps\bash.exe" >nul 2>&1
if not errorlevel 1 exit /b 0
set "BASH_EXE=%CAND%"
exit /b 0

:done
echo.
if not defined NO_PAUSE pause
exit /b %RC%
