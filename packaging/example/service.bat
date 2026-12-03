@echo off
setlocal EnableExtensions
cd /d "%~dp0"
if not exist run mkdir run
if "%~1"=="" goto usage
if /i "%~1"=="install" (
  echo installed> run\installed
  call :write_record
  if errorlevel 1 exit /b 1
  echo installed
  exit /b 0
)
if /i "%~1"=="start" (
  echo running> run\running
  echo started
  exit /b 0
)
if /i "%~1"=="stop" (
  if exist run\running del /f /q run\running
  echo stopped
  exit /b 0
)
if /i "%~1"=="restart" (
  call "%~f0" stop
  call "%~f0" start
  exit /b %ERRORLEVEL%
)
if /i "%~1"=="status" (
  if exist run\running (echo running) else (echo stopped)
  exit /b 0
)
if /i "%~1"=="uninstall" (
  call "%~f0" stop
  if exist run\installed del /f /q run\installed
  call :remove_record
  echo uninstalled
  exit /b 0
)
:usage
echo usage: service.bat install^|start^|stop^|restart^|status^|uninstall 1>&2
exit /b 1

:write_record
powershell -NoProfile -ExecutionPolicy Bypass -Command "$root='%~dp0'.TrimEnd('\'); $m=Get-Content -Raw -Encoding UTF8 (Join-Path $root 'product.json') | ConvertFrom-Json; $id=[string]$m.id; if ($id -notmatch '^[A-Za-z0-9_-]+$') { exit 1 }; $dir=Join-Path $env:USERPROFILE '.mxonepeer\services'; New-Item -ItemType Directory -Force -Path $dir | Out-Null; $path=Join-Path $dir ($id+'.json'); $now=[DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ'); $installed=$now; if (Test-Path $path) { try { $old=Get-Content -Raw -Encoding UTF8 $path | ConvertFrom-Json; if ($old.installedAt) { $installed=[string]$old.installedAt } } catch {} }; $port=0; if ($m.port) { $port=[int]$m.port }; $record=[ordered]@{ productId=$id; title=[string]$m.title; subtitle=[string]$m.subtitle; version=[string]$m.version; installDir=$root; port=$port; healthPath=[string]$m.healthPath; serviceScript='service.bat'; installedAt=$installed; updatedAt=$now }; [IO.File]::WriteAllText($path, ($record | ConvertTo-Json -Compress))"
exit /b %ERRORLEVEL%

:remove_record
powershell -NoProfile -ExecutionPolicy Bypass -Command "$m=Get-Content -Raw -Encoding UTF8 '%~dp0product.json' | ConvertFrom-Json; $id=[string]$m.id; if ($id -match '^[A-Za-z0-9_-]+$') { Remove-Item -Force -ErrorAction SilentlyContinue (Join-Path $env:USERPROFILE ('.mxonepeer\services\' + $id + '.json')) }"
exit /b 0
