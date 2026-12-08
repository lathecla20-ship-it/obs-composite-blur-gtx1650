#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Instalador seguro para OBS Composite Blur Optimized - GTX 1650 Edition.
.DESCRIPTION
    1. Verifica que OBS Studio este cerrado.
    2. Detecta instalaciones previas (ProgramData y Program Files).
    3. Realiza copia de seguridad completa con hash SHA-256 en C:\OBS-Composite-Blur-Backup\.
    4. Instala obs-composite-blur.dll y carpeta data completa en C:\ProgramData\obs-studio\plugins\obs-composite-blur\.
    5. Desactiva duplicados antiguos en Program Files (tras respaldarlos) para evitar conflictos de carga en OBS 30+.
#>

$ErrorActionPreference = "Stop"

Write-Host "==================================================================" -ForegroundColor Cyan
Write-Host "  OBS Composite Blur Optimized - GTX 1650 Edition (Instalador)    " -ForegroundColor Cyan
Write-Host "==================================================================" -ForegroundColor Cyan
Write-Host ""

# 1. Verificar que OBS Studio este cerrado
$obsProcs = Get-Process -Name "obs64", "obs32", "obs" -ErrorAction SilentlyContinue
if ($obsProcs) {
    Write-Host "[ERROR] OBS Studio esta abierto actualmente." -ForegroundColor Red
    Write-Host "Cerro OBS Studio por completo antes de continuar y vuelva a ejecutar este instalador." -ForegroundColor Yellow
    exit 1
}
Write-Host "[OK] OBS Studio no esta en ejecucion." -ForegroundColor Green

# Verificar archivos fuente del paquete junto al script
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$PackageRoot = Split-Path -Parent $ScriptDir
$PluginSrcDir = Join-Path $PackageRoot "obs-composite-blur"
$DllSrc = Join-Path $PluginSrcDir "bin\64bit\obs-composite-blur.dll"
$DataSrc = Join-Path $PluginSrcDir "data"

if (-not (Test-Path $DllSrc) -or -not (Test-Path $DataSrc)) {
    Write-Host "[ERROR] No se encontraron los archivos compilados en: $PluginSrcDir" -ForegroundColor Red
    Write-Host "Asegurese de descomprimir el archivo ZIP completo antes de ejecutar el instalador." -ForegroundColor Yellow
    exit 1
}

# Rutas oficiales en Windows
$ProgramDataDest = "C:\ProgramData\obs-studio\plugins\obs-composite-blur"
$LegacyDllPath   = "C:\Program Files\obs-studio\obs-plugins\64bit\obs-composite-blur.dll"
$LegacyPdbPath   = "C:\Program Files\obs-studio\obs-plugins\64bit\obs-composite-blur.pdb"
$LegacyDataPath  = "C:\Program Files\obs-studio\data\obs-plugins\obs-composite-blur"

# 2. Detectar version instalada y crear respaldo completo
$Timestamp = Get-Date -Format "yyyy-MM-dd_HH-mm-ss"
$BackupBase = "C:\OBS-Composite-Blur-Backup"
$BackupDir  = Join-Path $BackupBase $Timestamp
New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null

$Manifest = [ordered]@{
    timestamp = $Timestamp
    had_programdata = $false
    had_legacy_dll = $false
    had_legacy_pdb = $false
    had_legacy_data = $false
    legacy_dll_version = $null
    legacy_dll_sha256 = $null
    programdata_dll_version = $null
    programdata_dll_sha256 = $null
}

Write-Host ""
Write-Host "[INFO] Buscando instalaciones previas y creando copia de seguridad..." -ForegroundColor Cyan

if (Test-Path $ProgramDataDest) {
    $Manifest.had_programdata = $true
    $pdDll = Join-Path $ProgramDataDest "bin\64bit\obs-composite-blur.dll"
    if (Test-Path $pdDll) {
        $Manifest.programdata_dll_version = (Get-Item $pdDll).VersionInfo.FileVersion
        $Manifest.programdata_dll_sha256  = (Get-FileHash $pdDll -Algorithm SHA256).Hash
        Write-Host "  -> Detectado en ProgramData (version: $($Manifest.programdata_dll_version))" -ForegroundColor Yellow
    }
    Copy-Item -Path $ProgramDataDest -Destination (Join-Path $BackupDir "ProgramData_obs-composite-blur") -Recurse -Force
    Write-Host "  -> Respaldo ProgramData guardado." -ForegroundColor Green
}

if (Test-Path $LegacyDllPath) {
    $Manifest.had_legacy_dll = $true
    $Manifest.legacy_dll_version = (Get-Item $LegacyDllPath).VersionInfo.FileVersion
    $Manifest.legacy_dll_sha256  = (Get-FileHash $LegacyDllPath -Algorithm SHA256).Hash
    Write-Host "  -> Detectado en Program Files (version: $($Manifest.legacy_dll_version))" -ForegroundColor Yellow

    $LegacyBackupBin = Join-Path $BackupDir "ProgramFiles_bin_64bit"
    New-Item -ItemType Directory -Path $LegacyBackupBin -Force | Out-Null
    Copy-Item -Path $LegacyDllPath -Destination $LegacyBackupBin -Force

    if (Test-Path $LegacyPdbPath) {
        $Manifest.had_legacy_pdb = $true
        Copy-Item -Path $LegacyPdbPath -Destination $LegacyBackupBin -Force
    }
    Write-Host "  -> Respaldo Program Files DLL guardado." -ForegroundColor Green
}

if (Test-Path $LegacyDataPath) {
    $Manifest.had_legacy_data = $true
    Copy-Item -Path $LegacyDataPath -Destination (Join-Path $BackupDir "ProgramFiles_data_obs-composite-blur") -Recurse -Force
    Write-Host "  -> Respaldo Program Files data guardado." -ForegroundColor Green
}

$Manifest | ConvertTo-Json -Depth 4 | Set-Content -Path (Join-Path $BackupDir "backup_manifest.json") -Encoding UTF8
Write-Host "[OK] Respaldo completo guardado en: $BackupDir" -ForegroundColor Green

# 3. Remover instalacion legacy duplicada (ya respaldada) para evitar doble carga en OBS
if ($Manifest.had_legacy_dll) {
    Write-Host ""
    Write-Host "[INFO] Retirando DLL legacy de Program Files (ya respaldada) para evitar conflictos..." -ForegroundColor Cyan
    Remove-Item -Path $LegacyDllPath -Force
    if ($Manifest.had_legacy_pdb -and (Test-Path $LegacyPdbPath)) {
        Remove-Item -Path $LegacyPdbPath -Force
    }
}
if ($Manifest.had_legacy_data -and (Test-Path $LegacyDataPath)) {
    Remove-Item -Path $LegacyDataPath -Recurse -Force
}

# 4. Instalar la version optimizada en C:\ProgramData\obs-studio\plugins\obs-composite-blur\
Write-Host ""
Write-Host "[INFO] Instalando OBS Composite Blur Optimized - GTX 1650 Edition..." -ForegroundColor Cyan

if (Test-Path $ProgramDataDest) {
    Remove-Item -Path $ProgramDataDest -Recurse -Force
}
New-Item -ItemType Directory -Path $ProgramDataDest -Force | Out-Null
Copy-Item -Path (Join-Path $PluginSrcDir "*") -Destination $ProgramDataDest -Recurse -Force

# Verificar instalacion final
$InstalledDll = Join-Path $ProgramDataDest "bin\64bit\obs-composite-blur.dll"
$InstalledData = Join-Path $ProgramDataDest "data\shaders\dual_kawase_down_sample.effect"

if ((Test-Path $InstalledDll) -and (Test-Path $InstalledData)) {
    $NewHash = (Get-FileHash $InstalledDll -Algorithm SHA256).Hash
    Write-Host ""
    Write-Host "==================================================================" -ForegroundColor Green
    Write-Host "  INSTALACION COMPLETADA CON EXITO" -ForegroundColor Green
    Write-Host "==================================================================" -ForegroundColor Green
    Write-Host "  Destino : $ProgramDataDest"
    Write-Host "  SHA-256 : $NewHash"
    Write-Host "  Backup  : $BackupDir"
    Write-Host ""
    Write-Host "  Al abrir OBS Studio, el filtro 'Composite Blur' tendra:" -ForegroundColor White
    Write-Host "   - Seccion 'OBS PERFORMANCE MODE' en Modo Equilibrado (50%)" -ForegroundColor White
    Write-Host "   - Algoritmo predeterminado: Dual Kawase (3 pasadas)" -ForegroundColor White
    Write-Host "   - Para volver a la version original, ejecute RESTAURAR_ORIGINAL.bat" -ForegroundColor Yellow
} else {
    Write-Host "[ERROR] La verificacion post-instalacion fallo. Ejecute RESTAURAR_ORIGINAL.bat." -ForegroundColor Red
    exit 1
}
