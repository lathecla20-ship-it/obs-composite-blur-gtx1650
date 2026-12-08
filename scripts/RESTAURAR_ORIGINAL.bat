@echo off
chcp 65001 >nul
echo ==================================================================
echo   OBS Composite Blur - Restaurar Version Original
echo   Solicitando permisos de Administrador...
echo ==================================================================
powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process powershell -ArgumentList '-NoProfile -ExecutionPolicy Bypass -NoExit -File \"%~dp0Restaurar-Plugin-Original.ps1\"' -Verb RunAs"
