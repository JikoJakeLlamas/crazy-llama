@echo off
rem Builds the browser preview (you against bots) and opens it on this computer.
if not exist "%~dp0build\web" mkdir "%~dp0build\web"
"%~dp0tools\godot\Godot_v4.8-stable_win64_console.exe" --headless --path "%~dp0game" --export-release Web ../build/web/index.html || (pause & exit /b 1)
node "%~dp0tools\pack-web.js" || (pause & exit /b 1)
start "" http://localhost:8060
node "%~dp0tools\serve-web.js" 8060
pause
