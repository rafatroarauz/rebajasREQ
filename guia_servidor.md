# Guía del servidor (etapas 3 a 6 de despliegue.md)

Comandos para el responsable en `OPERACIONES-WEB`, en orden. SQL en SSMS como `sa`, PowerShell **como
administrador**. Lo que pide pegar el resultado se pega en el chat para revisarlo. Nada de esto modifica objetos,
código ni configuración de REQ.

## Montar el hosting ya, en modo prueba (no espera a REQ)
El hosting (servicio + IIS + HTTPS) no depende de la etapa 3. Se monta ahora apuntando a los objetos
`Briefing_Prueba_*`, que ya existen y no tocan REQ:
1. Hacer los pasos **4.1 a 4.6**. En el 4.3 cambiar estas líneas por los valores de prueba:
   ```
   STAGING_TABLA=dbo.Briefing_Prueba_Staging
   SP_RETIRO=dbo.sp_Briefing_Prueba
   SP_RETIRO_PARAM_ARCHIVO=
   SP_RETIRO_PARAM_USUARIO=
   ```
   `DB_PASSWORD` es la clave actual de `briefing_app` (la del `backend\.env` de la prueba en
   `C:\briefREQ\briefingREQ-main`). Copiar también su `DB_TRUST_SERVER_CERTIFICATE`.
2. Hacer los pasos **5.1 y 5.2**, y probar como en «Verificación» del 5.2.
3. Entrar a `https://briefingreq.duckdns.org` con el usuario `prueba` y cargar `Book1.xlsx`. El historial debe
   mostrar OK.

No hacer el **3.4** todavía: quita los permisos de prueba que la app usa en este modo.

**Pasar a los objetos reales** (después de los pasos 3.1 a 3.3, con el OK de REQ): en `backend\.env.production`
volver esas cuatro líneas a los valores de `backend\.env.production.example`:
- `STAGING_TABLA=dbo.Briefing_Staging_Rebaja`;
- `SP_RETIRO=dbo.sp_Briefing_Aplicar_Rebaja`;
- `SP_RETIRO_PARAM_ARCHIVO=@Archivo`;
- `SP_RETIRO_PARAM_USUARIO=@Usuario`.

Después hacer el 3.4, poner la clave nueva en `DB_PASSWORD` y reiniciar con
`C:\nssm\nssm.exe restart briefingREQ`.

## Etapa 3 — Base de datos (en la ventana acordada con REQ)

**3.1 Respaldo completo**
```sql
SELECT SERVERPROPERTY('Edition') edicion, SERVERPROPERTY('InstanceDefaultBackupPath') carpeta_respaldos;
EXEC master.sys.xp_fixeddrives;   -- MB libres por disco; hacen falta unos 4 GB (los datos ocupan 3,3 GB)
```
Si la edición es Express, quitar `COMPRESSION`. `<carpeta>` es la de arriba u otra con espacio:
```sql
BACKUP DATABASE [Asignacion_Retiro_eq]
  TO DISK = N'<carpeta>\Asignacion_Retiro_eq_20261020_full.bak'
  WITH COPY_ONLY, CHECKSUM, COMPRESSION, STATS = 10;
RESTORE VERIFYONLY FROM DISK = N'<carpeta>\Asignacion_Retiro_eq_20261020_full.bak' WITH CHECKSUM;
```
Copiar el `.bak` fuera del servidor.

**3.2 Objetos reales**: ejecutar en orden `backend\sql\007_staging_real.sql`, `backend\sql\008_sp_real.sql` y
`backend\sql\000_login_briefing_app.sql`. Antes de correr el `000`, cambiar en la copia local `CAMBIA_ESTA_CLAVE` por
la clave actual. Esa copia no se commitea. Ya no debe imprimir ningún «Pendiente».

**3.3 Prueba controlada**. Antes, subir a Briefing (modo prueba, usuario `prueba`) el **último Excel que REQ cargó
para SMART LEGAL**. Al 2026-10-20 es `SMART LEGAL_Rebaja_Retiro_equipos_20261019.xlsx`; `Book1.xlsx` ya no coincide.
Si REQ vuelve a cargar la agencia, el `009` se detiene en el paso 0 y hay que subir el Excel nuevo.
Después, ejecutar `backend\sql\pruebas\009_prueba_controlada.sql` **antes** del `006`. El script
se verifica solo: pegar los mensajes y las tablas a) a d). Lo esperado:
- a) 50 449 filas, 1 lote y `fila_min` = 2;
- b) 0 y 0;
- d) 0 y 0, o diferencias que se revisan con REQ.

Si sale mal, la reversa está comentada al final del script.

**3.4 Clave y permisos de prueba**
```sql
ALTER LOGIN [briefing_app] WITH PASSWORD = N'<clave nueva>';
REVOKE SELECT, INSERT, DELETE ON dbo.Briefing_Prueba_Staging FROM [briefing_app];
REVOKE EXECUTE ON dbo.sp_Briefing_Prueba FROM [briefing_app];
```
La clave nueva va solo en `backend\.env.production` (paso 4.3).

## Etapa 4 — Servidor

**4.1 Carpeta y repo**
```powershell
New-Item -ItemType Directory -Force C:\apps | Out-Null
git clone https://github.com/rafatroarauz/briefingREQ.git C:\apps\briefingREQ
```

**4.2 Python para todos los usuarios, venv y build.** Python 3.13.14 (la versión de la prueba) desde el paquete
oficial de NuGet de python.org, extraído en `C:\Python313`. **No usar el instalador `.exe`**: con un Python de la misma
versión ya instalado para un usuario (el de `OPCWEB`), intenta moverlo a «todos los usuarios», falla (`0x80070643`) y
deja los dos incompletos (pasó el 2026-10-20).
```powershell
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Invoke-WebRequest https://www.nuget.org/api/v2/package/python/3.13.14 -OutFile $env:TEMP\python.zip -UseBasicParsing
Expand-Archive $env:TEMP\python.zip $env:TEMP\python-nuget -Force
Copy-Item $env:TEMP\python-nuget\tools C:\Python313 -Recurse
icacls C:\Python313 /grant "NT AUTHORITY\LocalService:(OI)(CI)RX"
C:\Python313\python.exe --version   # Python 3.13.14
cd C:\apps\briefingREQ\backend
C:\Python313\python.exe -m venv .venv
.venv\Scripts\python -m pip install -r requirements.txt
cd C:\apps\briefingREQ
npm run install:all
npm run build
```

**4.3 `.env.production`**
```powershell
Copy-Item backend\.env.production.example backend\.env.production
C:\Python313\python.exe -c "import secrets; print(secrets.token_urlsafe(64))"   # -> JWT_SECRET
notepad backend\.env.production
```
Completar estos valores:
- `JWT_SECRET`: el que imprimió el comando de arriba;
- `DB_PASSWORD`: la clave del paso 3.4;
- `FRONTEND_ORIGIN=https://briefingreq.duckdns.org`.

Lo demás ya trae los objetos reales y `SP_TIMEOUT_SECONDS=300`. Si SQL Server no tiene un certificado válido,
poner `DB_TRUST_SERVER_CERTIFICATE=yes` (la prueba ya conectaba así). No copiar el `.env` de pruebas.

**4.4 Parar el uvicorn de prueba**: cerrar su ventana o
```powershell
Get-NetTCPConnection -LocalPort 8001 -State Listen | ForEach-Object { Stop-Process -Id $_.OwningProcess -Force }
```

**4.5 Servicio con NSSM**: descargar `https://nssm.cc/release/nssm-2.24.zip` y extraer `win64\nssm.exe` en
`C:\nssm\`. Si nssm.cc da 503 (pasó el 2026-10-20), el mismo zip está en
`https://web.archive.org/web/2024id_/https://nssm.cc/release/nssm-2.24.zip`
(SHA-256 `727D1E42275C605E0F04ABA98095C38A8E1E46DEF453CDFFCE42869428AA6743`).
```powershell
powershell -ExecutionPolicy Bypass -File C:\apps\briefingREQ\scripts\servicio_nssm.ps1 -Carpeta C:\apps\briefingREQ -Nssm C:\nssm\nssm.exe
```
Debe terminar con `/api/health -> 200 {"ok":true}`. Si no, revisar `C:\apps\briefingREQ\logs\briefing.log`.

**4.6 Limpieza diaria de logs**
```powershell
schtasks /Create /TN "Briefing limpiar logs" /SC DAILY /ST 03:00 /RU SYSTEM /F /TR "powershell -NoProfile -ExecutionPolicy Bypass -File C:\apps\briefingREQ\scripts\limpiar_logs.ps1 -Dias 30"
```

## Etapa 5 — Dominio y HTTPS

**5.0 Comprobaciones previas (solo lectura; pegar el resultado antes de seguir)**
```powershell
$ac = "$env:windir\system32\inetsrv\appcmd.exe"
& $ac list site
& $ac list config -section:system.webServer/rewrite/globalRules
& $ac list config -section:webFarms
Get-ChildItem C:\ProgramData\win-acme -Recurse -Filter *.renewal.json | Select-Object FullName, LastWriteTime
Get-ScheduledTask | Where-Object TaskName -like "win-acme*" | Select-Object TaskName, State
Get-ChildItem C:\win-acme -Filter settings*.json | Select-Object Name
Select-String C:\win-acme\settings.json -Pattern 'ClientName|ConfigurationPath'
```
Resultado del 2026-10-20: sin reglas globales ni granjas; REQ tiene `http/*:80:`, `https/*:443:` y
`https/*:443:pickupec.duckdns.org` (los bindings con host de Briefing tienen prioridad sobre los comodines); no hay
renovaciones en `C:\ProgramData\win-acme` ni tareas `win-acme*`.

Qué se busca:
- **Reglas globales de rewrite** (`globalRules`): se aplican a todos los sitios **antes** que las del sitio. Si REQ
  tiene una sin condición de `{HTTP_HOST}`, mandaría el tráfico de Briefing a REQ: no seguir hasta revisarla.
- **Renovaciones de win-acme**: si ya existe la de `pickupec.duckdns.org`, una tarea de renovación de esa instalación
  renovaría también el certificado de REQ y le cambiaría el binding. Por eso Briefing usa su propia copia de win-acme
  (paso 5.2).

**5.1 Sitio de IIS y granja de ARR.** Se hace por `appcmd` para que IIS no ofrezca la regla global de la granja.
```powershell
$ac = "$env:windir\system32\inetsrv\appcmd.exe"
New-Item -ItemType Directory -Force C:\inetpub\briefing | Out-Null
Copy-Item C:\apps\briefingREQ\deploy\iis\web.config C:\inetpub\briefing\
& $ac set config -section:webFarms /+"[name='briefing']" /commit:apphost
& $ac set config -section:webFarms /+"[name='briefing'].[address='127.0.0.1']" /commit:apphost
& $ac set config -section:webFarms /"[name='briefing'].[address='127.0.0.1'].applicationRequestRouting.httpPort:8001" /commit:apphost
& $ac set config -section:webFarms /"[name='briefing'].applicationRequestRouting.protocol.timeout:00:05:00" /commit:apphost
& $ac add apppool /name:briefing /managedRuntimeVersion:""
& $ac add site /name:briefing /physicalPath:C:\inetpub\briefing /bindings:"http/*:80:briefingreq.duckdns.org"
& $ac set app "briefing/" /applicationPool:briefing
& $ac list site briefing   # anotar el id del sitio para el paso 5.2
```
Probar `http://briefingreq.duckdns.org/api/health` desde fuera: debe redirigir a HTTPS, que todavía falla. Es
lo esperado hasta el 5.2.

**5.2 Certificado con win-acme y renovación** (hecho el 2026-10-20). Copia propia de win-acme con otro
`ClientName`: guarda sus renovaciones en `C:\ProgramData\win-acme-briefing` y su tarea programada se llama
`win-acme-briefing renew (...)`, así que solo renueva Briefing. `ConfigurationPath` tiene que quedar en `null` o vacío
(en `C:\win-acme` está en `null`, revisado el 2026-10-20): si la copia trae una ruta, seguiría usando la carpeta de REQ.
La instalación `C:\win-acme` de REQ no se usa ni se toca.

**Dominio propio y validación por DNS (DNS-01).** Lo que pasó el 2026-10-20:
- **HTTP-01 falló.** Let's Encrypt valida desde varios países, y el puerto 80 del servidor (también el de REQ) solo
  responde desde América y España; desde el resto da timeout (comprobado con check-host.net). Por DNS, Let's Encrypt
  consulta a DuckDNS y no llega al servidor.
- **Cambio de nombre.** El TXT tiene que publicarse con el token de la cuenta de DuckDNS dueña del dominio, y
  `pickupec` no está en la cuenta del responsable. Por eso Briefing pasó de `briefing.pickupec.duckdns.org` a un
  dominio propio, **`briefingreq.duckdns.org`** (cuenta de DuckDNS del responsable, IP `190.56.16.75`). REQ no se toca.
- **Script.** `scripts\duckdns_txt.ps1` publica y borra el TXT con la API de DuckDNS. El token se guarda solo en el
  servidor, en un archivo que solo leen Administradores y SYSTEM (la tarea de renovación corre como SYSTEM).
- **Ajuste en `settings.json`.** DuckDNS no responde consultas NS ni CNAME, y win-acme busca un CNAME antes de validar.
  Por eso la copia lleva `"AllowDnsSubstitution": false`.

Pegar los comandos **de a uno**: las líneas largas se cortan al pegarlas en la consola, y un texto que no es comando
deja PowerShell esperando con `>>` (salir con Ctrl+C).
```powershell
# 0. En duckdns.org (cuenta del responsable): crear "briefingreq" con IP 190.56.16.75, no la IP del navegador
$dom = "briefingreq.duckdns.org"
$dns = "C:\apps\briefingREQ\scripts\duckdns_txt.ps1"
$ac = "$env:windir\system32\inetsrv\appcmd.exe"

# 1. Copia de win-acme con ClientName propio y sin sustitución de DNS (re-ejecutable)
if (-not (Test-Path C:\win-acme-briefing)) { Copy-Item C:\win-acme C:\win-acme-briefing -Recurse }
cd C:\win-acme-briefing
$cfg = Get-Content settings.json -Raw
$cfg = $cfg -replace '"ClientName":\s*"win-acme"', '"ClientName": "win-acme-briefing"'
$cfg = $cfg -replace '"AllowDnsSubstitution":\s*true', '"AllowDnsSubstitution": false'
[IO.File]::WriteAllText("C:\win-acme-briefing\settings.json", $cfg)
Select-String settings.json -Pattern 'ClientName|ConfigurationPath|AllowDnsSubstitution' | ForEach-Object Line

# 2. Token de DuckDNS: pegarlo en el Bloc de notas, guardar y cerrar; debe dar 8,4,4,4,12
$tok = "C:\ProgramData\win-acme-briefing\duckdns_token.txt"
notepad $tok
icacls $tok /inheritance:r /grant:r "*S-1-5-32-544:F" "*S-1-5-18:F"
((Get-Content $tok -Raw).Trim() -split '-' | ForEach-Object Length) -join ','

# 3. Prueba del script sin Let's Encrypt: create OK, TXT "prueba-briefing", delete OK
powershell -ExecutionPolicy Bypass -File $dns create $dom "_acme-challenge.$dom" prueba-briefing
nslookup -type=TXT "_acme-challenge.$dom" 8.8.8.8
powershell -ExecutionPolicy Bypass -File $dns delete $dom "_acme-challenge.$dom" prueba-briefing

# 4. Certificado y renovación (si el paso 3 no dio OK, parar)
$id = & $ac list site briefing /text:id
$a = @("--source", "iis", "--siteid", $id, "--host", $dom)
$a += @("--validationmode", "dns-01", "--validation", "script")
$a += @("--dnsscript", $dns, "--installation", "iis", "--accepttos")
.\wacs.exe @a
.\wacs.exe --setuptaskscheduler
Get-ScheduledTask | Where-Object TaskName -like "win-acme*" | Select-Object TaskName, State
Get-ChildItem C:\ProgramData\win-acme-briefing -Recurse | Where-Object { $_.Name.EndsWith('renewal.json') } | ForEach-Object FullName
& $ac list site briefing   # http y https de briefingreq.duckdns.org
```
La cuenta ACME de `win-acme-briefing` ya existe (2026-10-20, con el correo del responsable). En una instalación nueva
se agrega `--emailaddress` con un correo real. Si en la primera línea de salida de `wacs.exe` no aparece
`win-acme-briefing`, parar: está usando la configuración de REQ. win-acme ejecuta el script con `create`/`delete` y el
nombre y valor del registro, y crea el binding 443 con SNI en el sitio `briefing`. La redirección 80 → 443, HSTS y el
límite de subida ya vienen en el `web.config` (pasos 5.2 y 5.3).

Resultado del 2026-10-20: certificado emitido para `briefingreq.duckdns.org` (store `WebHosting`), binding
`https/*:443:briefingreq.duckdns.org` en el sitio `briefing`, renovación guardada (la próxima, después del
2026-12-14) y tarea `win-acme-briefing renew (...)` en Ready. Desde fuera respondieron http → https, `/api/health` y
REQ; la carga de `Book1.xlsx` con `prueba` quedó OK.

**Si se cambia el dominio** (como el paso de `briefing.pickupec` a `briefingreq` del 2026-10-20), en el sitio y en la app:
```powershell
& $ac set site /site.name:briefing "/-bindings.[protocol='http',bindingInformation='*:80:<dominio viejo>']"
& $ac set site /site.name:briefing "/+bindings.[protocol='http',bindingInformation='*:80:$dom']"
$envf = "C:\apps\briefingREQ\backend\.env.production"
[IO.File]::WriteAllLines($envf, [string[]]((Get-Content $envf) -replace '^FRONTEND_ORIGIN=.*', "FRONTEND_ORIGIN=https://$dom"))
C:\nssm\nssm.exe restart briefingREQ
```
Después se repiten los pasos 3 y 4.

**Verificación**. El servidor está detrás de NAT y no llega a su propia IP pública: con el nombre público, `curl` da
timeout desde el servidor (también con REQ). Estos tres se corren **desde fuera** (otro equipo o un celular con datos).
Desde el servidor se prueba contra `127.0.0.1`, por ejemplo
`curl.exe -sI -H "Host: briefingreq.duckdns.org" http://127.0.0.1/` o, para el 443,
`curl.exe -s --resolve briefingreq.duckdns.org:443:127.0.0.1 https://briefingreq.duckdns.org/api/health`.
```powershell
curl.exe -sI http://briefingreq.duckdns.org/            # 301 hacia https
curl.exe -s https://briefingreq.duckdns.org/api/health  # {"ok":true}
curl.exe -s -o NUL -w "%{http_code}" https://pickupec.duckdns.org/   # REQ sigue respondiendo como antes
```

## Etapa 6 — Puesta en marcha
1. **6.1** Ejecutar `backend\sql\pruebas\006_limpiar_prueba.sql`. Los objetos `Briefing_Prueba_*` se pueden dejar
   (no estorban) o borrar más adelante.
2. **6.2** Usuarios reales:
   ```powershell
   cd C:\apps\briefingREQ\backend
   $env:ENV_FILE = ".env.production"
   .venv\Scripts\python -m scripts.create_user <usuario>
   ```
   El usuario `prueba` se borra en SSMS (como `sa`) con `DELETE dbo.AppUsuarios WHERE Username = N'prueba';`.
   Su historial queda en `AppCargas`.
3. **6.3** Prueba de humo en `https://briefingreq.duckdns.org`: login → vista previa → carga → historial OK.
4. **6.4** Piloto con SMART LEGAL (que esa agencia no cargue por REQ mientras dure) y después
   `backend\sql\consultas\revision_piloto.sql`. Pegar el resultado.
5. **6.5** Monitoreo:
   - `backend\sql\consultas\monitoreo_cargas.sql` a diario la primera semana;
   - `logs\briefing.log` las primeras 24 h;
   - tarea que avise si `/api/health` no da 200:
   ```powershell
   schtasks /Create /TN "Briefing health" /SC MINUTE /MO 5 /RU SYSTEM /F /TR "powershell -NoProfile -Command \"try { Invoke-WebRequest http://127.0.0.1:8001/api/health -UseBasicParsing -TimeoutSec 10 | Out-Null } catch { Write-EventLog -LogName Application -Source 'Briefing REQ' -EventId 1 -EntryType Error -Message 'Briefing no responde en /api/health' }\""
   New-EventLog -LogName Application -Source "Briefing REQ"   # una sola vez, antes de la tarea
   ```

## Reversa
- **App**: `C:\nssm\nssm.exe stop briefingREQ` deja Briefing sin efecto. El sitio de IIS se puede parar con
  `appcmd stop site briefing`. Ninguno de los dos toca REQ.
- **Piloto**: SMART LEGAL vuelve a cargar su último Excel por REQ. La carga de REQ reemplaza la agencia completa y
  reaplica `Usp_Aplicar_Rebaja`, así que no hace falta SQL.
- **Prueba controlada (`009`)**: reversa comentada al final del script, desde `Briefing_Prueba_Respaldo_*`.
- **Último recurso**: restaurar el `.bak` del 3.1 **con otro nombre** (`RESTORE DATABASE [Asignacion_Retiro_eq_resp]
  ... WITH MOVE ...`) y copiar desde ahí las tablas afectadas, con REQ. Nunca restaurar sobre la BD en uso.
