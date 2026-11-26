# Instala (o reconfigura) rebajasREQ como servicio de Windows con NSSM: un solo worker, solo en 127.0.0.1:8001,
# detras del proxy de IIS. Lo ejecuta un administrador en el servidor. Re-ejecutable: si el servicio ya existe,
# solo lo reconfigura y lo reinicia.
#
# Requisitos:
#   - nssm.exe (https://nssm.cc) en el PATH o indicado con -Nssm.
#   - backend\.venv creado con un Python instalado PARA TODOS LOS USUARIOS (p. ej. C:\Program Files\Python313):
#     la cuenta del servicio (LocalService) no puede leer un Python instalado en el perfil de un usuario.
#   - backend\.env.production creado desde backend\.env.production.example.
#   - npm run build ya ejecutado (FastAPI sirve frontend\dist).
#   - El uvicorn de prueba detenido (el puerto 8001 debe estar libre).
#
# Uso (PowerShell como administrador):
#   powershell -ExecutionPolicy Bypass -File scripts\servicio_nssm.ps1 -Carpeta C:\apps\rebajasREQ -Nssm C:\nssm\nssm.exe
#
# Logs: <Carpeta>\logs\rebajasreq.log (salida y errores), rotado por NSSM al pasar de 10 MB. NSSM no borra los
# archivos rotados: hay que limpiarlos a mano o con una tarea programada.

param(
    [string]$Carpeta = "C:\apps\rebajasREQ",
    [string]$Nssm = "nssm.exe",
    [string]$Servicio = "rebajasREQ",
    [string]$Cuenta = "NT AUTHORITY\LocalService"
)
$ErrorActionPreference = "Stop"

$backend = Join-Path $Carpeta "backend"
$python = Join-Path $backend ".venv\Scripts\python.exe"
$logs = Join-Path $Carpeta "logs"
$log = Join-Path $logs "rebajasreq.log"

# ---- Comprobaciones: si alguna falla, no se cambia nada ----
if (-not (Get-Command $Nssm -ErrorAction SilentlyContinue)) { throw "No se encontro nssm.exe (${Nssm})" }
if (-not (Test-Path $python)) { throw "No existe ${python}: crea el venv e instala requirements.txt" }
if (-not (Test-Path (Join-Path $backend ".env.production"))) { throw "Falta backend\.env.production" }
if (-not (Test-Path (Join-Path $Carpeta "frontend\dist\index.html"))) { throw "Falta el build del front: npm run build" }
$pyHome = [string](Get-Content (Join-Path $backend ".venv\pyvenv.cfg") | Where-Object { $_ -match '^home\s*=' } |
    Select-Object -First 1) -replace '^home\s*=\s*', ''
if ($pyHome -like "C:\Users\*") {
    throw "El venv usa un Python del perfil de un usuario (${pyHome}). Instala Python para todos los usuarios y recrea el venv"
}
$existe = Get-Service -Name $Servicio -ErrorAction SilentlyContinue
$ocupado = Get-NetTCPConnection -LocalPort 8001 -State Listen -ErrorAction SilentlyContinue
if ($ocupado -and -not ($existe -and $existe.Status -eq "Running")) {
    throw "El puerto 8001 ya esta en uso (PID $($ocupado[0].OwningProcess)): deten el uvicorn de prueba"
}

# ---- Carpeta de logs y permisos minimos: la cuenta del servicio lee la app y escribe solo en logs ----
New-Item -ItemType Directory -Force $logs | Out-Null
icacls $Carpeta /grant "${Cuenta}:(OI)(CI)RX" | Out-Null
icacls $logs /grant "${Cuenta}:(OI)(CI)M" | Out-Null

# ---- Servicio ----
function Set-Nssm {
    & $Nssm set $Servicio @args | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Fallo: nssm set $Servicio $args" }
}
if ($existe) {
    & $Nssm stop $Servicio | Out-Null
} else {
    & $Nssm install $Servicio $python | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Fallo: nssm install $Servicio" }
}
Set-Nssm Application $python
# Igual que npm start: un solo worker (el bloqueo de carga y el limite de login viven en memoria)
Set-Nssm AppParameters "-m uvicorn app.main:app --host 127.0.0.1 --port 8001 --workers 1"
Set-Nssm AppDirectory $backend
Set-Nssm AppEnvironmentExtra "ENV_FILE=.env.production" "PYTHONUNBUFFERED=1"
Set-Nssm DisplayName "rebajasREQ"
Set-Nssm Description "rebajasREQ: carga de rebajas (FastAPI en 127.0.0.1:8001, detras de IIS)"
Set-Nssm Start SERVICE_DELAYED_AUTO_START
Set-Nssm AppStdout $log
Set-Nssm AppStderr $log
Set-Nssm AppRotateFiles 1
Set-Nssm AppRotateOnline 1
Set-Nssm AppRotateBytes 10485760
Set-Nssm AppExit Default Restart
Set-Nssm AppRestartDelay 5000
# Con NSSM y no con sc.exe: PowerShell 5.1 descarta el argumento vacío de `password= ""` y sc.exe falla.
# LocalService es una cuenta integrada: no lleva contraseña.
Set-Nssm ObjectName $Cuenta

& $Nssm start $Servicio | Out-Null
Start-Sleep -Seconds 5
try {
    $r = Invoke-WebRequest "http://127.0.0.1:8001/api/health" -UseBasicParsing -TimeoutSec 10
    Write-Host "Servicio $Servicio en marcha: /api/health -> $($r.StatusCode) $($r.Content)"
} catch {
    Write-Warning "El servicio no responde en /api/health. Revisa $log"
}
