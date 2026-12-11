# Monitoreo de rebajasREQ (paso 6.5). Lo ejecuta una tarea programada como SYSTEM cada 5 minutos.
#
# Revisa:
#   1) que el servicio rebajasREQ esté en marcha;
#   2) /api/health directo al backend (127.0.0.1:8001): 200 si la app responde y llega a la BD, 503 si no;
#   3) /api/health por IIS y ARR, con HTTPS y SNI de rebajasreq.duckdns.org contra 127.0.0.1:443 (el servidor no
#      llega a su IP pública por el NAT);
#   4) el certificado que IIS entrega de verdad: válido y con al menos -DiasCert días. win-acme renueva unos 35 días
#      antes del vencimiento, así que si quedan menos de 25 la renovación lleva unos 10 días fallando;
#   5) el último resultado de la tarea de renovación de win-acme.
#
# Cómo avisa: escribe en el registro Application (origen «rebajasREQ»; Error 1 = problema nuevo, Información 2 =
# normalizado) y muestra un mensaje (msg.exe) a quien tenga sesión abierta en el servidor. Solo avisa cuando aparece o
# se resuelve un problema, y lo recuerda cada 24 h mientras siga; el estado queda en C:\ProgramData\rebajasREQ.
#
# Uso:
#   Probar a mano (muestra el resultado, no avisa ni guarda estado):
#     powershell -NoProfile -ExecutionPolicy Bypass -File C:\apps\rebajasREQ\scripts\monitor.ps1 -Prueba
#   Tarea programada: ver guia_servidor.md, paso 6.5.

param(
    [string]$Servicio = "rebajasREQ",
    [string]$Dominio = "rebajasreq.duckdns.org",
    [int]$PuertoBackend = 8001,
    [int]$DiasCert = 25,
    [string]$TareaWinAcme = "win-acme-rebajasreq renew*",
    [string]$CarpetaEstado = "C:\ProgramData\rebajasREQ",
    [switch]$Prueba
)
$ErrorActionPreference = "Stop"
$problemas = [ordered]@{}   # clave -> descripción
$info = [System.Collections.Generic.List[string]]::new()

# 1) Servicio
try {
    $svc = Get-Service -Name $Servicio
    if ($svc.Status -ne "Running") { $problemas["servicio"] = "El servicio $Servicio está en estado $($svc.Status)" }
    else { $info.Add("Servicio: Running") }
} catch {
    $problemas["servicio"] = "No existe el servicio $Servicio"
}

# 2) Backend directo
try {
    $r = Invoke-WebRequest "http://127.0.0.1:$PuertoBackend/api/health" -UseBasicParsing -TimeoutSec 15
    $info.Add("Backend /api/health: $($r.StatusCode)")
} catch {
    $codigo = $null
    if ($_.Exception.Response) { $codigo = [int]$_.Exception.Response.StatusCode }
    if ($codigo -eq 503) { $problemas["backend"] = "La app responde pero no llega a la BD (/api/health = 503)" }
    else { $problemas["backend"] = "La app no responde en 127.0.0.1:$PuertoBackend ($($_.Exception.Message))" }
}

# 3) y 4) Por IIS con HTTPS: un GET a mano sobre SslStream para mandar el SNI del dominio a 127.0.0.1
$cert = $null
$erroresTls = "None"
try {
    $tcp = [System.Net.Sockets.TcpClient]::new()
    $tcp.ReceiveTimeout = 15000
    $tcp.SendTimeout = 15000
    $tcp.Connect("127.0.0.1", 443)
    $callback = [System.Net.Security.RemoteCertificateValidationCallback] {
        param($s, $c, $ch, $errores)
        $script:cert = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new($c)
        $script:erroresTls = $errores.ToString()
        return $true   # se acepta para poder leer la respuesta; los errores se informan abajo
    }
    $ssl = [System.Net.Security.SslStream]::new($tcp.GetStream(), $false, $callback)
    $ssl.AuthenticateAsClient($Dominio, $null, [System.Security.Authentication.SslProtocols]::Tls12, $false)
    $peticion = "GET /api/health HTTP/1.1`r`nHost: $Dominio`r`nUser-Agent: rebajasREQ-monitor`r`nConnection: close`r`n`r`n"
    $bytes = [System.Text.Encoding]::ASCII.GetBytes($peticion)
    $ssl.Write($bytes, 0, $bytes.Length)
    $ssl.Flush()
    $lector = [System.IO.StreamReader]::new($ssl)
    $primeraLinea = $lector.ReadLine()
    $tcp.Close()
    if ($primeraLinea -match '^HTTP/\S+ (\d{3})') {
        $codigoIis = [int]$Matches[1]
        if ($codigoIis -ne 200) { $problemas["iis"] = "Por IIS, /api/health devuelve $codigoIis (IIS, ARR o la app)" }
        else { $info.Add("IIS https /api/health: 200") }
    } else {
        $problemas["iis"] = "Por IIS, respuesta inesperada: $primeraLinea"
    }
} catch {
    $problemas["iis"] = "No se pudo consultar https://$Dominio en 127.0.0.1:443 ($($_.Exception.Message))"
}

if ($cert) {
    $dias = [int][math]::Floor(($cert.NotAfter - (Get-Date)).TotalDays)
    $info.Add("Certificado: vence $($cert.NotAfter.ToString('yyyy-MM-dd')) ($dias días), errores TLS: $erroresTls")
    if ($erroresTls -ne "None") { $problemas["cert_valido"] = "El certificado de $Dominio no es válido ($erroresTls)" }
    if ($dias -lt $DiasCert) {
        $problemas["cert_dias"] = "Al certificado de $Dominio le quedan $dias días (vence $($cert.NotAfter.ToString('yyyy-MM-dd'))); la renovación de win-acme no está funcionando"
    }
} elseif (-not $problemas.Contains("iis")) {
    $problemas["cert_valido"] = "No se pudo leer el certificado de $Dominio"
}

# 5) Tarea de win-acme. 0 = OK; 267011 (0x41303) = todavía no se ejecutó
try {
    $tarea = Get-ScheduledTask -TaskName $TareaWinAcme | Select-Object -First 1
    if (-not $tarea) { throw "no existe" }
    $ti = $tarea | Get-ScheduledTaskInfo
    $info.Add("win-acme: última ejecución $($ti.LastRunTime), resultado $($ti.LastTaskResult)")
    if ($ti.LastTaskResult -notin 0, 267011) {
        $problemas["winacme"] = "La tarea de win-acme terminó con el código $($ti.LastTaskResult) el $($ti.LastRunTime)"
    }
} catch {
    $problemas["winacme"] = "No se encontró la tarea de win-acme «$TareaWinAcme»"
}

if ($Prueba) {
    $info | ForEach-Object { "  OK    $_" }
    if ($problemas.Count -eq 0) { "Sin problemas." }
    else { $problemas.GetEnumerator() | ForEach-Object { "  FALLA [$($_.Key)] $($_.Value)" } }
    return
}

# ---- Avisos: solo cambios de estado, y un recordatorio cada 24 h ----
$origen = "rebajasREQ"
if (-not [System.Diagnostics.EventLog]::SourceExists($origen)) { New-EventLog -LogName Application -Source $origen }
New-Item -ItemType Directory -Force $CarpetaEstado | Out-Null
$archivoEstado = Join-Path $CarpetaEstado "monitor_estado.json"

$anterior = @{}   # clave -> fecha del último aviso
if (Test-Path $archivoEstado) {
    try {
        (Get-Content $archivoEstado -Raw | ConvertFrom-Json).PSObject.Properties |
            ForEach-Object { $anterior[$_.Name] = [datetime]$_.Value }
    } catch { $anterior = @{} }
}

$ahora = Get-Date
$nuevoEstado = @{}
$avisar = @()
foreach ($p in $problemas.GetEnumerator()) {
    if ($anterior.ContainsKey($p.Key) -and ($ahora - $anterior[$p.Key]).TotalHours -lt 24) {
        $nuevoEstado[$p.Key] = $anterior[$p.Key].ToString("o")
    } else {
        $nuevoEstado[$p.Key] = $ahora.ToString("o")
        $avisar += $p.Value
    }
}
$resueltos = @($anterior.Keys | Where-Object { -not $problemas.Contains($_) })

if ($avisar.Count -gt 0) {
    $texto = "rebajasREQ: problema detectado`r`n- " + ($avisar -join "`r`n- ")
    Write-EventLog -LogName Application -Source $origen -EventId 1 -EntryType Error -Message $texto
    & "$env:SystemRoot\System32\msg.exe" * /TIME:86400 $texto 2>$null
}
if ($resueltos.Count -gt 0) {
    $texto = "rebajasREQ: se normalizó ($($resueltos -join ', '))"
    Write-EventLog -LogName Application -Source $origen -EventId 2 -EntryType Information -Message $texto
    & "$env:SystemRoot\System32\msg.exe" * /TIME:86400 $texto 2>$null
}
$nuevoEstado | ConvertTo-Json | Set-Content -Path $archivoEstado -Encoding UTF8
