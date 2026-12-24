@echo off
chcp 65001 >nul
setlocal EnableExtensions
cd /d "%~dp0"
set "SCRIPT=%~n0.sh"
set "RC=1"

rem ============================================================================
rem  PICO Space Pro (B3110) 6GHz Wi-Fi Country Code Utility - Windows Launcher
rem  - 6ghz-fresh.bat : Full self-contained script (first run / repair deploy)
rem  - 6ghz-on.bat    : Lightweight rerun / --status query / --reset cleanup
rem  Note: Modifies in-memory country code only; may trigger device reboot.
rem        Save headset work before running; comply with local radio rules.
rem ============================================================================

echo ============================================================================
if /i "%~n0"=="6ghz-旧固件1218前-首跑fresh" (
    echo  [旧固件 1218 前 · 全量首跑版] 校验内核 ^-^> 按需部署 ^-^> 写入国家码 ^-^> 核实
) else if /i "%~n0"=="6ghz-旧固件1218前-重跑on" (
    echo  [旧固件 1218 前 · 轻量重跑版] 复用已部署文件重放 / --status 查询 / --reset 清除
) else (
    echo  [%~n0] 启动 %SCRIPT%
)
echo  适用固件：2026-12-18 之前旧系统（构建号 ^< 20261218032653）；新系统请用 dirtywrap\ 目录。
echo  提示：运行前请保存头显未保存数据；过程可能触发自动重启；请遵守当地无线电法规。
echo ============================================================================
echo.

if not exist "%SCRIPT%" (
    echo [ERROR] Cannot find "%SCRIPT%" next to this .bat file.
    echo         Keep this .bat together with the .sh files.
    goto :done
)

set "BASH_EXE="

rem -- 1) Git for Windows from Registry --------------------------------------
for %%K in ("HKLM\SOFTWARE\GitForWindows" "HKCU\SOFTWARE\GitForWindows" "HKLM\SOFTWARE\WOW6432Node\GitForWindows") do (
    if not defined BASH_EXE (
        for /f "tokens=2,*" %%A in ('reg query %%K /v InstallPath 2^>nul ^| find /i "InstallPath"') do (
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

rem -- 4) Run with native Git / MSYS2 bash -----------------------------------
if defined BASH_EXE goto :run_bash

rem -- 5) Fallback: WSL (propagate env vars via WSLENV) ----------------------
where wsl.exe >nul 2>nul
if errorlevel 1 goto :nobash

set "WSCRIPT="
for /f "usebackq delims=" %%P in (`wsl.exe wslpath -a "%~dp0%SCRIPT%" 2^>nul`) do (
    if not defined WSCRIPT set "WSCRIPT=%%P"
)
if not defined WSCRIPT goto :nobash
if not "%WSCRIPT:~0,1%"=="/" goto :nobash

set "_ADD_WSLENV=COUNTRY/u:SERIAL/u:MAX_TRIES/u:ADB/p:REMOTE_DIR/u:SOCK/u:KEEP_PBD/u:STOP_PBD/u:FORCE/u"
if defined WSLENV (
    set "WSLENV=%WSLENV%:%_ADD_WSLENV%"
) else (
    set "WSLENV=%_ADD_WSLENV%"
)

echo Running %SCRIPT% inside WSL ...
echo.
wsl.exe bash "%WSCRIPT%" %*
set "RC=%ERRORLEVEL%"
goto :done

:run_bash
echo Running %SCRIPT% ...
echo.
"%BASH_EXE%" "%SCRIPT%" %*
set "RC=%ERRORLEVEL%"
goto :done

:nobash
echo.
echo [ERROR] No suitable bash found.
echo         Please install Git for Windows first:
echo             https://git-scm.com/downloads
echo         Then double-click this file again.
set "RC=1"
goto :done

:try_bash
if defined BASH_EXE exit /b 0
set "CAND=%~1"
if not defined CAND exit /b 0
if not exist "%CAND%" exit /b 0
echo "%CAND%" | findstr /i /c:"\System32\bash.exe" /c:"\WindowsApps\bash.exe" >nul 2>&1
if not errorlevel 1 exit /b 0
set "BASH_EXE=%CAND%"
exit /b 0

:done
echo.
if not defined NO_PAUSE pause
exit /b %RC%
