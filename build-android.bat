@echo off
rem Builds a debug-signed APK for test phones.
if not exist "%~dp0build" mkdir "%~dp0build"
"%~dp0tools\godot\Godot_v4.8-stable_win64_console.exe" --headless --path "%~dp0game" --export-debug Android ../build/riot-rumble-debug.apk
pause
