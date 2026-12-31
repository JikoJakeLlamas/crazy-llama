@echo off
rem Starts an online server on this computer, UDP port 7777. The game connects to 127.0.0.1 by default.
"%~dp0tools\godot\Godot_v4.8-stable_win64_console.exe" --headless --path "%~dp0game" -- --server --port 7777
pause
