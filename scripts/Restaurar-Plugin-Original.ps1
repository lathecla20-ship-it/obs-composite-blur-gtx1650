#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Restaura la version original de OBS Composite Blur desde la copia de seguridad.
#>

$ErrorActionPreference = "Stop"

Write-Host "==================================================================" -ForegroundColor Yellow
Write-Host "  OBS Composite Blur - Restauracion de Version Original           " -ForegroundColor Yellow
Write-Host "==================================================================" -ForegroundColor Yellow
Write-Host ""

# 1. Verificar que OBS Studio este cerrado
$obsProcs = Get-Process -Name "obs64", "obs32", "obs" -ErrorAction SilentlyContinue
if ($obsProcs) {
    Write-Host "[ERROR] OBS Studio esta abierto actualmente." -ForegroundColor Red
    Write-Host "Cierre OBS Studio por completo y vuelva a ejecutar este script." -ForegroundColor Yellow
    exit 1
}

$BackupBase = "C:\OBS-Composite-Blur-Backup"
if (-not (Test-Path $BackupBase)) {
    Write-Host "[ERROR] No se encontro ninguna carpeta de respaldo en: $BackupBase" -ForegroundColor Red
    exit 1
}

$LatestBackup = Get-ChildItem -Path $BackupBase -Directory | Sort-Object Name -Descending | Select-Object -First 1
if (-not $LatestBackup) {
    Write-Host "[ERROR] No hay copias de seguridad disponibles dentro de: $BackupBase" -ForegroundColor Red
    exit 1
}

$ManifestPath = Join-Path $LatestBackup.FullName "backup_manifest.json"
if (-not (Test-Path $ManifestPath)) {
    Write-Host "[ERROR] No se encontro backup_manifest.json en: $($LatestBackup.FullName)" -ForegroundColor Red
    exit 1
}

$Manifest = Get-Content -Path $ManifestPath -Raw | ConvertFrom-Json
Write-Host "[INFO] Restaurando copia de seguridad: $($LatestBackup.Name)" -ForegroundColor Cyan

$ProgramDataDest = "C:\ProgramData\obs-studio\plugins\obs-composite-blur"
$LegacyBinDir    = "C:\Program Files\obs-studio\obs-plugins\64bit"
$LegacyDataPath  = "C:\Program Files\obs-studio\data\obs-plugins\obs-composite-blur"

# Limpiar version optimizada
if (Test-Path $ProgramDataDest) {
    Remove-Item -Path $ProgramDataDest -Recurse -Force
}

# Restaurar ProgramData si existia
if ($Manifest.had_programdata) {
    $SrcPd = Join-Path $LatestBackup.FullName "ProgramData_obs-composite-blur"
    if (Test-Path $SrcPd) {
        Copy-Item -Path $SrcPd -Destination $ProgramDataDest -Recurse -Force
        Write-Host "[OK] Restaurado en: $ProgramDataDest" -ForegroundColor Green
    }
}

# Restaurar Program Files DLL/PDB si existia
if ($Manifest.had_legacy_dll) {
    $SrcLegacyDll = Join-Path $LatestBackup.FullName "ProgramFiles_bin_64bit\obs-composite-blur.dll"
    if (Test-Path $SrcLegacyDll) {
        New-Item -ItemType Directory -Path $LegacyBinDir -Force | Out-Null
        Copy-Item -Path $SrcLegacyDll -Destination (Join-Path $LegacyBinDir "obs-composite-blur.dll") -Force
        $RestoredHash = (Get-FileHash (Join-Path $LegacyBinDir "obs-composite-blur.dll") -Algorithm SHA256).Hash
        Write-Host "[OK] DLL original restaurada en: $LegacyBinDir (SHA-256: $RestoredHash)" -ForegroundColor Green
    }
    if ($Manifest.had_legacy_pdb) {
        $SrcLegacyPdb = Join-Path $LatestBackup.FullName "ProgramFiles_bin_64bit\obs-composite-blur.pdb"
        if (Test-Path $SrcLegacyPdb) {
            Copy-Item -Path $SrcLegacyPdb -Destination (Join-Path $LegacyBinDir "obs-composite-blur.pdb") -Force
        }
    }
}

# Restaurar Program Files data si existia
if ($Manifest.had_legacy_data) {
    $SrcLegacyData = Join-Path $LatestBackup.FullName "ProgramFiles_data_obs-composite-blur"
    if (Test-Path $SrcLegacyData) {
        if (Test-Path $LegacyDataPath) {
            Remove-Item -Path $LegacyDataPath -Recurse -Force
        }
        Copy-Item -Path $SrcLegacyData -Destination $LegacyDataPath -Recurse -Force
        Write-Host "[OK] Carpeta data original restaurada en: $LegacyDataPath" -ForegroundColor Green
    }
}

Write-Host ""
Write-Host "==================================================================" -ForegroundColor Green
Write-Host "  RESTAURACION COMPLETADA CON EXITO" -ForegroundColor Green
Write-Host "==================================================================" -ForegroundColor Green
