@echo off
REM Launch a host and a client on this PC (Direct IP / localhost) for testing.
REM Set GODOT to your Godot 4.7.2 executable if it's not on PATH.
if "%GODOT%"=="" set GODOT=Godot_v4.7.2-stable_win64.exe
cd /d "%~dp0.."
start "Landfall host" "%GODOT%" --path . -- --host --world=dev --profile=p1 --name=Host
timeout /t 4 /nobreak >nul
start "Landfall client" "%GODOT%" --path . -- --join=127.0.0.1 --profile=p2 --name=Friend
