@echo off
start "Folder View Keeper" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0FolderViewKeeper.ps1" -Tray
