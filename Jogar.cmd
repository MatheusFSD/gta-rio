@echo off
setlocal
set "GTA_GODOT=%USERPROFILE%\Documents\hard boyled\.qa\engine\Godot_v4.7.2-stable_win64.exe"
if exist "%GTA_GODOT%" goto run
set "GTA_GODOT=%USERPROFILE%\Downloads\Godot_v4.7.2-stable_win64.exe"
if exist "%GTA_GODOT%" goto run
echo Abra project.godot no Godot 4.7 e pressione F5.
pause
exit /b 1
:run
"%GTA_GODOT%" --path "%~dp0."
