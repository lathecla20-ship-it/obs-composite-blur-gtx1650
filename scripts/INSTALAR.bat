@echo off
chcp 65001 >nul
echo ==================================================================
echo   OBS Composite Blur Optimized - GTX 1650 Edition
echo   Solicitando permisos de Administrador para instalacion segura...
echo ==================================================================
powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process powershell -ArgumentList '-NoProfile -ExecutionPolicy Bypass -NoExit -File \"%~dp0Instalar-OBS-Composite-Blur-GTX1650.ps1\"' -Verb RunAs"
