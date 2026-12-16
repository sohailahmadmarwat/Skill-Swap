@echo off
rem Opens SkillSwap in Chrome, using the live Firebase project.
rem After changing the code, run: run_local.bat rebuild
cd /d "%~dp0"
if /i "%~1"=="rebuild" goto build
if exist "build\web\index.html" goto start
:build
echo Building the app. This takes a few minutes, and only happens once...
call flutter build web --release --pwa-strategy=none
if errorlevel 1 goto end
:start
node tool/serve.mjs
:end
pause
