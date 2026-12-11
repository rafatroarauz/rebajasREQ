# Guía del servidor (etapas 3 a 6 de despliegue.md)

Comandos para el responsable en `OPERACIONES-WEB`, en orden. SQL en SSMS como `sa`, PowerShell **como
administrador**. Lo que pide pegar el resultado se pega en el chat para revisarlo. Nada de esto modifica objetos,
código ni configuración de REQ.

## Paso R — Renombrar a rebajasREQ (hecho el 2026-12-03)
El 2026-11-26 la app pasó de llamarse **Briefing** a **rebajasREQ**. En el servidor seguían los nombres viejos,
montados el 2026-10-20: servicio `briefingREQ`, carpeta `C:\apps\briefingREQ`, sitio/pool/granja `briefing`,
`C:\win-acme-briefing`, login `briefing_app`, tablas `Briefing_Prueba_*` y dominio `briefingreq.duckdns.org`. Este
paso los cambió el 2026-12-03 (resultado al final del paso). La app quedó caída unas 2 h 15 min (de 17:50 a
20:04), por los tropiezos que se cuentan en «Resultado del 2026-12-03». Pegar los comandos **de a uno**. Los comandos
de abajo ya incluyen lo que se corrigió ese día.

| Viejo | Nuevo |
|---|---|
| `briefingreq.duckdns.org` | `rebajasreq.duckdns.org` |
| servicio `briefingREQ`, carpeta `C:\apps\briefingREQ` | servicio `rebajasREQ`, carpeta `C:\apps\rebajasREQ` |
| sitio, pool y granja `briefing`, `C:\inetpub\briefing` | `rebajasreq`, `C:\inetpub\rebajasreq` |
| `C:\win-acme-briefing`, `C:\ProgramData\win-acme-briefing` | `C:\win-acme-rebajasreq`, `C:\ProgramData\win-acme-rebajasreq` |
| login `briefing_app` | login `rebajasreq_app` (clave nueva) |
| `Briefing_Prueba_Staging`, `Briefing_Prueba_Destino`, `sp_Briefing_Prueba` | `RebajasREQ_Prueba_*`, `sp_RebajasREQ_Prueba` |
| tarea «Briefing limpiar logs», `logs\briefing.log` | «rebajasREQ limpiar logs», `logs\rebajasreq.log` |

**R.1 DuckDNS**: en duckdns.org (cuenta del responsable), crear `rebajasreq` con IP `190.56.16.75`.

**R.2 Parar lo viejo** (PowerShell como administrador):
```powershell
git -C C:\apps\briefingREQ pull   # trae los scripts nuevos (GitHub redirige el nombre viejo del repo)
C:\nssm\nssm.exe stop briefingREQ
C:\nssm\nssm.exe remove briefingREQ confirm
schtasks /Delete /TN "Briefing limpiar logs" /F
```

**R.3 Base de datos** (SSMS como `sa`, con el servicio ya parado), en este orden:
1. `backend\sql\010_renombrar_a_rebajasreq.sql`: renombra las tablas de prueba y borra el SP, el usuario y el login viejos.
   Los scripts están en `C:\apps\briefingREQ\backend\sql` (traídos con el `git pull` del R.2). La última consulta debe mostrar solo objetos `RebajasREQ_*` y,
   en principals, nada todavía.
2. `backend\sql\pruebas\005_prueba_remoto.sql`: crea `dbo.sp_RebajasREQ_Prueba` (las tablas ya existen y se saltan).
3. `backend\sql\000_login_rebajasreq_app.sql`, con una **clave nueva** en lugar de `CAMBIA_ESTA_CLAVE` (en una copia
   que no se commitea). Solo deben quedar «Pendiente» los objetos reales `007` y `008`.
   - El login se crea con `CHECK_POLICY = ON`: la clave tiene que cumplir la política de Windows (12 caracteres o más,
     con mayúsculas, minúsculas, números y símbolos). Si no, falla con `Msg 15118` y no se crea nada; el script se puede
     repetir.
   - Evitar `'` `"` `}` `;` `#` `=` `$`, espacios y `\`: rompen el SQL, el `.env` o el `PWD={...}` de la conexión.
   - Con la misma política, **unos pocos intentos fallidos bloquean el login** (en el log de SQL: «The account is
     currently locked out»). Para desbloquearlo y dejar la clave igual a la del `.env`, copiar el valor de
     `DB_PASSWORD` y correr `ALTER LOGIN [rebajasreq_app] WITH PASSWORD = N'<clave del .env>' UNLOCK;`.

**R.4 Carpeta, repo y build**
```powershell
Move-Item C:\apps\briefingREQ C:\apps\rebajasREQ
cd C:\apps\rebajasREQ
git remote set-url origin https://github.com/rafatroarauz/rebajasREQ.git
git fetch
Remove-Item backend\.venv -Recurse -Force
C:\Python313\python.exe -m venv backend\.venv
backend\.venv\Scripts\python -m pip install -r backend\requirements.txt
npm run build
Remove-Item logs\briefing*.log
```
Si `git` dice `dubious ownership`, correr `git config --global --add safe.directory C:/apps/rebajasREQ` y repetir.
El venv se recrea porque guarda la ruta de la carpeta.

**R.5 `.env.production`**: login, objetos de prueba y dominio nuevos.
```powershell
$envf = "C:\apps\rebajasREQ\backend\.env.production"
$c = (Get-Content $envf) -replace '^DB_USER=.*', 'DB_USER=rebajasreq_app' -replace '^STAGING_TABLA=.*', 'STAGING_TABLA=dbo.RebajasREQ_Prueba_Staging' -replace '^SP_RETIRO=.*', 'SP_RETIRO=dbo.sp_RebajasREQ_Prueba' -replace '^FRONTEND_ORIGIN=.*', 'FRONTEND_ORIGIN=https://rebajasreq.duckdns.org'
[IO.File]::WriteAllLines($envf, [string[]]$c)
notepad $envf   # DB_PASSWORD = la clave nueva del R.3; guardar y cerrar
Select-String $envf -Pattern '^(DB_USER|STAGING_TABLA|SP_RETIRO|FRONTEND_ORIGIN)='
```

**R.6 Servicio y limpieza de logs**
```powershell
powershell -ExecutionPolicy Bypass -File C:\apps\rebajasREQ\scripts\servicio_nssm.ps1 -Nssm C:\nssm\nssm.exe
schtasks /Create /TN "rebajasREQ limpiar logs" /SC DAILY /ST 03:00 /RU SYSTEM /F /TR "powershell -NoProfile -ExecutionPolicy Bypass -File C:\apps\rebajasREQ\scripts\limpiar_logs.ps1 -Dias 30"
```
Debe terminar con `/api/health -> 200 {"ok":true}`. Si no, revisar `C:\apps\rebajasREQ\logs\rebajasreq.log`.

**R.7 Sitio de IIS y granja nuevos, y quitar los viejos**
```powershell
$ac = "$env:windir\system32\inetsrv\appcmd.exe"
New-Item -ItemType Directory -Force C:\inetpub\rebajasreq | Out-Null
Copy-Item C:\apps\rebajasREQ\deploy\iis\web.config C:\inetpub\rebajasreq\
& $ac set config -section:webFarms /+"[name='rebajasreq']" /commit:apphost
& $ac set config -section:webFarms /+"[name='rebajasreq'].[address='127.0.0.1']" /commit:apphost
& $ac set config -section:webFarms /"[name='rebajasreq'].[address='127.0.0.1'].applicationRequestRouting.httpPort:8001" /commit:apphost
& $ac set config -section:webFarms /"[name='rebajasreq'].applicationRequestRouting.protocol.timeout:00:05:00" /commit:apphost
& $ac add apppool /name:rebajasreq /managedRuntimeVersion:""
& $ac add site /name:rebajasreq /physicalPath:C:\inetpub\rebajasreq /bindings:"http/*:80:rebajasreq.duckdns.org"
& $ac set app "rebajasreq/" /applicationPool:rebajasreq
& $ac delete site briefing
& $ac delete apppool briefing
& $ac set config -section:webFarms /-"[name='briefing']" /commit:apphost
Remove-Item C:\inetpub\briefing -Recurse -Force
& $ac list site
```
Debe quedar el `Default Web Site` de REQ igual y el sitio `rebajasreq` con el binding http.

**R.8 Certificado nuevo y quitar la renovación vieja.** Igual que el 5.2, con otra copia de win-acme. La cuenta ACME
es nueva y se crea **sin correo** (decisión del 2026-12-03): Let's Encrypt ya no avisa de vencimientos por correo, así
que el aviso de una renovación fallida va en el monitoreo (6.5). Si se quiere un correo, agregar
`"--emailaddress", "<correo>"` a `$a`. La copia excluye `duckdns-token.txt`, una copia suelta del token que había en la
carpeta del programa, legible por todos los usuarios (robocopy devuelve 1 cuando copia bien).
```powershell
robocopy C:\win-acme-briefing C:\win-acme-rebajasreq /E /XF duckdns-token.txt
cd C:\win-acme-rebajasreq
$cfg = (Get-Content settings.json -Raw) -replace '"ClientName":\s*"win-acme-briefing"', '"ClientName": "win-acme-rebajasreq"'
[IO.File]::WriteAllText("C:\win-acme-rebajasreq\settings.json", $cfg)
Select-String settings.json -Pattern 'ClientName|ConfigurationPath|AllowDnsSubstitution' | ForEach-Object Line
New-Item -ItemType Directory -Force C:\ProgramData\win-acme-rebajasreq | Out-Null
$tok = "C:\ProgramData\win-acme-rebajasreq\duckdns_token.txt"
Copy-Item C:\ProgramData\win-acme-briefing\duckdns_token.txt $tok
icacls $tok /inheritance:r /grant:r "*S-1-5-32-544:F" "*S-1-5-18:F"
$dom = "rebajasreq.duckdns.org"
$dns = "C:\apps\rebajasREQ\scripts\duckdns_txt.ps1"
powershell -ExecutionPolicy Bypass -File $dns create $dom "_acme-challenge.$dom" prueba-rebajasreq
nslookup -type=TXT "_acme-challenge.$dom" 8.8.8.8
powershell -ExecutionPolicy Bypass -File $dns delete $dom "_acme-challenge.$dom" prueba-rebajasreq
$id = & $ac list site rebajasreq /text:id
$a = @("--source", "iis", "--siteid", $id, "--host", $dom)
$a += @("--validationmode", "dns-01", "--validation", "script")
$a += @("--dnsscript", $dns, "--installation", "iis", "--accepttos")
.\wacs.exe @a
cd C:\apps
```
Si la salida de `wacs.exe` no menciona `C:\ProgramData\win-acme-rebajasreq` y la tarea `win-acme-rebajasreq renew`,
parar. `wacs.exe` crea la tarea de renovación solo: no hace falta `--setuptaskscheduler`. Con el certificado ya
emitido, quitar lo viejo. El enlace SSL de `briefingreq` queda en http.sys aunque se borre el sitio, así que se quita
antes que el certificado:
```powershell
netsh http delete sslcert hostnameport=briefingreq.duckdns.org:443
Get-ScheduledTask | Where-Object TaskName -like "win-acme-briefing*" | Unregister-ScheduledTask -Confirm:$false
Remove-Item C:\win-acme-briefing, C:\ProgramData\win-acme-briefing -Recurse -Force
Get-ChildItem Cert:\LocalMachine\WebHosting | Where-Object Subject -like "*briefingreq*" | Remove-Item
Get-ScheduledTask | Where-Object TaskName -like "win-acme*" | Select-Object TaskName, State   # solo win-acme-rebajasreq
& $ac list site rebajasreq   # http y https de rebajasreq.duckdns.org
```

**R.9 Verificación desde fuera** (otro equipo o un celular con datos):
```powershell
curl.exe -sI http://rebajasreq.duckdns.org/            # 301 hacia https
curl.exe -s https://rebajasreq.duckdns.org/api/health  # {"ok":true}
curl.exe -s -o NUL -w "%{http_code}" https://pickupec.duckdns.org/   # REQ sigue respondiendo como antes
```
Entrar a `https://rebajasreq.duckdns.org` con `prueba` y cargar `Book1.xlsx`: el historial anterior sigue y la carga
nueva da OK. Pegar el resultado en el chat.

**R.10 Restos** (hecho el 2026-12-03): en duckdns.org borrar `briefingreq`. Borrar también `C:\briefREQ`, la prueba
vieja, que ya no arranca y guarda en su `.env` la clave del login borrado. El Excel de prueba quedó en
`C:\apps\Book1.xlsx`. Borrar también `C:\apps\rebajasREQ\logs\briefing.log`.

**R.11 Token de DuckDNS** (no se rota, decisión del responsable del 2026-12-03): la copia suelta
`C:\win-acme-briefing\duckdns-token.txt` era legible por todos los usuarios del servidor (se borró con la carpeta).
No se rota porque solo el responsable usa el servidor y nada fuera de él usa el token; en el servidor solo lo usa
la renovación de win-acme. Si cambia quién entra al servidor, rotarlo: en duckdns.org generar un token nuevo,
pegarlo en `C:\ProgramData\win-acme-rebajasreq\duckdns_token.txt` (Bloc de notas, como administrador) y repetir la
prueba del TXT (los tres comandos `create` / `nslookup` / `delete` del R.8).

**Resultado del 2026-12-03** (R.1 a R.9):
- Servicio `rebajasREQ` (`LocalService`, `127.0.0.1:8001`) desde `C:\apps\rebajasREQ`; `/api/health` → 200; tarea
  «rebajasREQ limpiar logs» en Ready.
- BD: `RebajasREQ_Prueba_Staging`, `RebajasREQ_Prueba_Destino`, `sp_RebajasREQ_Prueba` y el login `rebajasreq_app`;
  `briefing_app` borrado. Las PK automáticas de las dos tablas siguen llamándose `PK__Briefing__*` (renombrar una tabla
  no las cambia; nada las usa y se dejaron así).
- IIS: sitio `rebajasreq` (id 3), pool y granja `rebajasreq`; sin reglas globales; `briefing` borrado. REQ igual.
- Certificado `rebajasreq.duckdns.org` (vence el 2027-03-03, próxima renovación después del 2027-01-27), tarea
  `win-acme-rebajasreq renew (...)` en Ready. El certificado, la tarea, las carpetas y el enlace SSL de `briefingreq`
  se borraron.
- Desde fuera: 80 → 301, `/api/health` → `{"ok":true}`, REQ → 200, y `X-Forwarded-For` llega a la app. Con `prueba`
  (clave cambiada ese día con `create_user`): historial anterior intacto y carga de `Book1.xlsx` en OK.

Tropiezos y cómo se resolvieron:
- El `000` falló por una clave que no cumplía la política; al repetirlo, la clave del `.env` no coincidió y el login
  quedó bloqueado. Se resolvió con `ALTER LOGIN ... UNLOCK` (ver R.3).
- `git pull`/`git fetch` desde una sesión sin consola interactiva fallan por credenciales (`terminal prompts
  disabled`): correrlos en una consola normal.
- Desde una sesión dentro del servidor el nombre público no carga (NAT): la prueba del R.9 va desde fuera.

## Montar el hosting ya, en modo prueba (no espera a REQ)
El hosting (servicio + IIS + HTTPS) no depende de la etapa 3. Se monta ahora apuntando a los objetos
`RebajasREQ_Prueba_*`, que ya existen y no tocan REQ:
1. Hacer los pasos **4.1 a 4.6**. En el 4.3 cambiar estas líneas por los valores de prueba:
   ```
   STAGING_TABLA=dbo.RebajasREQ_Prueba_Staging
   SP_RETIRO=dbo.sp_RebajasREQ_Prueba
   SP_RETIRO_PARAM_ARCHIVO=
   SP_RETIRO_PARAM_USUARIO=
   ```
   `DB_PASSWORD` es la clave actual de `rebajasreq_app` (la del paso R.3). Si SQL Server no tiene un certificado
   válido, `DB_TRUST_SERVER_CERTIFICATE=yes` (así está en el servidor).
2. Hacer los pasos **5.1 y 5.2**, y probar como en «Verificación» del 5.2.
3. Entrar a `https://rebajasreq.duckdns.org` con el usuario `prueba` y cargar `Book1.xlsx`. El historial debe
   mostrar OK.

No hacer el **3.4** todavía: quita los permisos de prueba que la app usa en este modo.

**Pasar a los objetos reales** (después de los pasos 3.1 a 3.3, con el OK de REQ): en `backend\.env.production`
volver esas cuatro líneas a los valores de `backend\.env.production.example`:
- `STAGING_TABLA=dbo.RebajasREQ_Staging_Rebaja`;
- `SP_RETIRO=dbo.sp_RebajasREQ_Aplicar_Rebaja`;
- `SP_RETIRO_PARAM_ARCHIVO=@Archivo`;
- `SP_RETIRO_PARAM_USUARIO=@Usuario`.

Después hacer el 3.4, poner la clave nueva en `DB_PASSWORD` y reiniciar con
`C:\nssm\nssm.exe restart rebajasREQ`.

## Etapa 3 — Base de datos (en la ventana acordada con REQ)

**3.1 Respaldo completo**
```sql
SELECT SERVERPROPERTY('Edition') edicion, SERVERPROPERTY('InstanceDefaultBackupPath') carpeta_respaldos;
EXEC master.sys.xp_fixeddrives;   -- MB libres por disco; hacen falta unos 4 GB (los datos ocupan 3,3 GB)
```
Si la edición es Express, quitar `COMPRESSION`. `<carpeta>` es la de arriba u otra con espacio:
```sql
BACKUP DATABASE [Asignacion_Retiro_eq]
  TO DISK = N'<carpeta>\Asignacion_Retiro_eq_AAAAMMDD_full.bak'
  WITH COPY_ONLY, CHECKSUM, COMPRESSION, STATS = 10;
RESTORE VERIFYONLY FROM DISK = N'<carpeta>\Asignacion_Retiro_eq_AAAAMMDD_full.bak' WITH CHECKSUM;
```
Copiar el `.bak` fuera del servidor.

**3.2 Objetos reales**: ejecutar en orden `backend\sql\007_staging_real.sql`, `backend\sql\008_sp_real.sql` y
`backend\sql\000_login_rebajasreq_app.sql`. Antes de correr el `000`, cambiar en la copia local `CAMBIA_ESTA_CLAVE` por
la clave actual. Esa copia no se commitea. Ya no debe imprimir ningún «Pendiente».

**3.3 Prueba controlada**. Hecha el 2026-12-04 con `backend\sql\pruebas\011_ensayo_sin_guardar.sql` (COMSATESA; se
deshace solo). Lo que sigue es para el `009`, que queda opcional. Antes, subir a rebajasREQ (modo prueba, usuario `prueba`) el **último Excel que REQ cargó
para SMART LEGAL**. Al 2026-12-03 es `SMART LEGAL_Rebaja_Retiro_equipos_20261202.xlsx` (43 924 filas);
`Book1.xlsx` ya no coincide.
Si REQ vuelve a cargar la agencia, el `009` se detiene en el paso 0 y hay que subir el Excel nuevo.
Después, ejecutar `backend\sql\pruebas\009_prueba_controlada.sql` **antes** del `006`. El script
se verifica solo: pegar los mensajes y las tablas a) a d). Lo esperado:
- a) las filas de ese Excel (43 924 en el del 2026-12-02), 1 lote y `fila_min` = 2;
- b) 0 y 0;
- d) 0 y 0, o diferencias que se revisan con REQ.

Si sale mal, la reversa está comentada al final del script.

**3.4 Clave y permisos de prueba**
```sql
ALTER LOGIN [rebajasreq_app] WITH PASSWORD = N'<clave nueva>';
REVOKE SELECT, INSERT, DELETE ON dbo.RebajasREQ_Prueba_Staging FROM [rebajasreq_app];
REVOKE EXECUTE ON dbo.sp_RebajasREQ_Prueba FROM [rebajasreq_app];
```
La clave nueva va solo en `backend\.env.production` (paso 4.3).

## Etapa 4 — Servidor

**4.1 Carpeta y repo**
```powershell
New-Item -ItemType Directory -Force C:\apps | Out-Null
git clone https://github.com/rafatroarauz/rebajasREQ.git C:\apps\rebajasREQ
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
cd C:\apps\rebajasREQ\backend
C:\Python313\python.exe -m venv .venv
.venv\Scripts\python -m pip install -r requirements.txt
cd C:\apps\rebajasREQ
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
- `FRONTEND_ORIGIN=https://rebajasreq.duckdns.org`.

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
powershell -ExecutionPolicy Bypass -File C:\apps\rebajasREQ\scripts\servicio_nssm.ps1 -Carpeta C:\apps\rebajasREQ -Nssm C:\nssm\nssm.exe
```
Debe terminar con `/api/health -> 200 {"ok":true}`. Si no, revisar `C:\apps\rebajasREQ\logs\rebajasreq.log`.

**4.6 Limpieza diaria de logs**
```powershell
schtasks /Create /TN "rebajasREQ limpiar logs" /SC DAILY /ST 03:00 /RU SYSTEM /F /TR "powershell -NoProfile -ExecutionPolicy Bypass -File C:\apps\rebajasREQ\scripts\limpiar_logs.ps1 -Dias 30"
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
`https/*:443:pickupec.duckdns.org` (los bindings con host de rebajasREQ tienen prioridad sobre los comodines); no hay
renovaciones en `C:\ProgramData\win-acme` ni tareas `win-acme*`.

Qué se busca:
- **Reglas globales de rewrite** (`globalRules`): se aplican a todos los sitios **antes** que las del sitio. Si REQ
  tiene una sin condición de `{HTTP_HOST}`, mandaría el tráfico de rebajasREQ a REQ: no seguir hasta revisarla.
- **Renovaciones de win-acme**: si ya existe la de `pickupec.duckdns.org`, una tarea de renovación de esa instalación
  renovaría también el certificado de REQ y le cambiaría el binding. Por eso rebajasREQ usa su propia copia de win-acme
  (paso 5.2).

**5.1 Sitio de IIS y granja de ARR.** Se hace por `appcmd` para que IIS no ofrezca la regla global de la granja.
```powershell
$ac = "$env:windir\system32\inetsrv\appcmd.exe"
New-Item -ItemType Directory -Force C:\inetpub\rebajasreq | Out-Null
Copy-Item C:\apps\rebajasREQ\deploy\iis\web.config C:\inetpub\rebajasreq\
& $ac set config -section:webFarms /+"[name='rebajasreq']" /commit:apphost
& $ac set config -section:webFarms /+"[name='rebajasreq'].[address='127.0.0.1']" /commit:apphost
& $ac set config -section:webFarms /"[name='rebajasreq'].[address='127.0.0.1'].applicationRequestRouting.httpPort:8001" /commit:apphost
& $ac set config -section:webFarms /"[name='rebajasreq'].applicationRequestRouting.protocol.timeout:00:05:00" /commit:apphost
& $ac add apppool /name:rebajasreq /managedRuntimeVersion:""
& $ac add site /name:rebajasreq /physicalPath:C:\inetpub\rebajasreq /bindings:"http/*:80:rebajasreq.duckdns.org"
& $ac set app "rebajasreq/" /applicationPool:rebajasreq
& $ac list site rebajasreq   # anotar el id del sitio para el paso 5.2
```
Probar `http://rebajasreq.duckdns.org/api/health` desde fuera: debe redirigir a HTTPS, que todavía falla. Es
lo esperado hasta el 5.2.

**5.2 Certificado con win-acme y renovación** (hecho el 2026-10-20 con los nombres viejos; el paso R lo rehace). Copia propia de win-acme con otro
`ClientName`: guarda sus renovaciones en `C:\ProgramData\win-acme-rebajasreq` y su tarea programada se llama
`win-acme-rebajasreq renew (...)`, así que solo renueva rebajasREQ. `ConfigurationPath` tiene que quedar en `null` o vacío
(en `C:\win-acme` está en `null`, revisado el 2026-10-20): si la copia trae una ruta, seguiría usando la carpeta de REQ.
La instalación `C:\win-acme` de REQ no se usa ni se toca.

**Dominio propio y validación por DNS (DNS-01).** Lo que pasó el 2026-10-20:
- **HTTP-01 falló.** Let's Encrypt valida desde varios países, y el puerto 80 del servidor (también el de REQ) solo
  responde desde América y España; desde el resto da timeout (comprobado con check-host.net). Por DNS, Let's Encrypt
  consulta a DuckDNS y no llega al servidor.
- **Cambio de nombre.** El TXT tiene que publicarse con el token de la cuenta de DuckDNS dueña del dominio, y
  `pickupec` no está en la cuenta del responsable. Por eso la app pasó de `briefing.pickupec.duckdns.org` a un
  dominio propio, `briefingreq.duckdns.org`, y el 2026-11-26 a **`rebajasreq.duckdns.org`** (cuenta de DuckDNS del responsable, IP `190.56.16.75`). REQ no se toca.
- **Script.** `scripts\duckdns_txt.ps1` publica y borra el TXT con la API de DuckDNS. El token se guarda solo en el
  servidor, en un archivo que solo leen Administradores y SYSTEM (la tarea de renovación corre como SYSTEM).
- **Ajuste en `settings.json`.** DuckDNS no responde consultas NS ni CNAME, y win-acme busca un CNAME antes de validar.
  Por eso la copia lleva `"AllowDnsSubstitution": false`.

Pegar los comandos **de a uno**: las líneas largas se cortan al pegarlas en la consola, y un texto que no es comando
deja PowerShell esperando con `>>` (salir con Ctrl+C).
```powershell
# 0. En duckdns.org (cuenta del responsable): crear "rebajasreq" con IP 190.56.16.75, no la IP del navegador
$dom = "rebajasreq.duckdns.org"
$dns = "C:\apps\rebajasREQ\scripts\duckdns_txt.ps1"
$ac = "$env:windir\system32\inetsrv\appcmd.exe"

# 1. Copia de win-acme con ClientName propio y sin sustitución de DNS (re-ejecutable)
if (-not (Test-Path C:\win-acme-rebajasreq)) { Copy-Item C:\win-acme C:\win-acme-rebajasreq -Recurse }
cd C:\win-acme-rebajasreq
$cfg = Get-Content settings.json -Raw
$cfg = $cfg -replace '"ClientName":\s*"win-acme"', '"ClientName": "win-acme-rebajasreq"'
$cfg = $cfg -replace '"AllowDnsSubstitution":\s*true', '"AllowDnsSubstitution": false'
[IO.File]::WriteAllText("C:\win-acme-rebajasreq\settings.json", $cfg)
Select-String settings.json -Pattern 'ClientName|ConfigurationPath|AllowDnsSubstitution' | ForEach-Object Line

# 2. Token de DuckDNS: pegarlo en el Bloc de notas, guardar y cerrar; debe dar 8,4,4,4,12
$tok = "C:\ProgramData\win-acme-rebajasreq\duckdns_token.txt"
notepad $tok
icacls $tok /inheritance:r /grant:r "*S-1-5-32-544:F" "*S-1-5-18:F"
((Get-Content $tok -Raw).Trim() -split '-' | ForEach-Object Length) -join ','

# 3. Prueba del script sin Let's Encrypt: create OK, TXT "prueba-rebajasreq", delete OK
powershell -ExecutionPolicy Bypass -File $dns create $dom "_acme-challenge.$dom" prueba-rebajasreq
nslookup -type=TXT "_acme-challenge.$dom" 8.8.8.8
powershell -ExecutionPolicy Bypass -File $dns delete $dom "_acme-challenge.$dom" prueba-rebajasreq

# 4. Certificado y renovación (si el paso 3 no dio OK, parar)
$id = & $ac list site rebajasreq /text:id
$a = @("--source", "iis", "--siteid", $id, "--host", $dom)
$a += @("--validationmode", "dns-01", "--validation", "script")
$a += @("--dnsscript", $dns, "--installation", "iis", "--accepttos")
.\wacs.exe @a
.\wacs.exe --setuptaskscheduler
Get-ScheduledTask | Where-Object TaskName -like "win-acme*" | Select-Object TaskName, State
Get-ChildItem C:\ProgramData\win-acme-rebajasreq -Recurse | Where-Object { $_.Name.EndsWith('renewal.json') } | ForEach-Object FullName
& $ac list site rebajasreq   # http y https de rebajasreq.duckdns.org
```
La cuenta ACME de hoy es la que creó el paso R el 2026-12-03, sin correo. Para usar un correo en una instalación
nueva, agregar `--emailaddress`; Let's Encrypt ya no avisa de vencimientos por correo, así que el aviso de una
renovación fallida va en el monitoreo (6.5). Si la salida de `wacs.exe` no menciona `C:\ProgramData\win-acme-rebajasreq`,
parar: está usando la configuración de REQ. win-acme ejecuta el script con `create`/`delete` y el
nombre y valor del registro, y crea el binding 443 con SNI en el sitio `rebajasreq`. La redirección 80 → 443, HSTS y el
límite de subida ya vienen en el `web.config` (pasos 5.2 y 5.3).

Resultado del 2026-10-20 (con los nombres de entonces): certificado emitido para `briefingreq.duckdns.org` (store `WebHosting`), binding
`https/*:443:briefingreq.duckdns.org` en el sitio `briefing`, renovación guardada (la próxima, después del
2026-12-14) y tarea `win-acme-briefing renew (...)` en Ready. Desde fuera respondieron http → https, `/api/health` y
REQ; la carga de `Book1.xlsx` con `prueba` quedó OK. El 2026-12-03 el paso R lo rehízo con los nombres nuevos
(resultado al final del paso R).

**Si se cambia el dominio** (como el paso de `briefing.pickupec` a `briefingreq` del 2026-10-20), en el sitio y en la app:
```powershell
& $ac set site /site.name:rebajasreq "/-bindings.[protocol='http',bindingInformation='*:80:<dominio viejo>']"
& $ac set site /site.name:rebajasreq "/+bindings.[protocol='http',bindingInformation='*:80:$dom']"
$envf = "C:\apps\rebajasREQ\backend\.env.production"
[IO.File]::WriteAllLines($envf, [string[]]((Get-Content $envf) -replace '^FRONTEND_ORIGIN=.*', "FRONTEND_ORIGIN=https://$dom"))
C:\nssm\nssm.exe restart rebajasREQ
```
Después se repiten los pasos 3 y 4.

**Verificación**. El servidor está detrás de NAT y no llega a su propia IP pública: con el nombre público, `curl` da
timeout desde el servidor (también con REQ). Estos tres se corren **desde fuera** (otro equipo o un celular con datos).
Desde el servidor se prueba contra `127.0.0.1`, por ejemplo
`curl.exe -sI -H "Host: rebajasreq.duckdns.org" http://127.0.0.1/` o, para el 443,
`curl.exe -s --resolve rebajasreq.duckdns.org:443:127.0.0.1 https://rebajasreq.duckdns.org/api/health`.
```powershell
curl.exe -sI http://rebajasreq.duckdns.org/            # 301 hacia https
curl.exe -s https://rebajasreq.duckdns.org/api/health  # {"ok":true}
curl.exe -s -o NUL -w "%{http_code}" https://pickupec.duckdns.org/   # REQ sigue respondiendo como antes
```

## Etapa 6 — Puesta en marcha
1. **6.1** Ejecutar `backend\sql\pruebas\006_limpiar_prueba.sql`. Los objetos `RebajasREQ_Prueba_*` se pueden dejar
   (no estorban) o borrar más adelante.
2. **6.2** Usuarios reales. Una sola vez, el usuario `admin` (pide la clave dos veces sin mostrarla):
   ```powershell
   cd C:\apps\rebajasREQ\backend
   $env:ENV_FILE = ".env.production"
   .venv\Scripts\python -m scripts.create_user admin
   ```
   El resto se crean, se desactivan y se les cambia la clave desde la pantalla **Usuarios** de la app, entrando como
   `admin`. El usuario `prueba` se **desactiva** desde esa pantalla (no se borra: su historial queda en `AppCargas`).
   Si se pierde la clave del `admin`, se vuelve a correr el script de arriba.
3. **6.3** Prueba de humo en `https://rebajasreq.duckdns.org`: login → vista previa → carga → historial OK.
4. **6.4** Piloto con SMART LEGAL (que esa agencia no cargue por REQ mientras dure) y después
   `backend\sql\consultas\revision_piloto.sql`. Pegar el resultado.
5. **6.5** Monitoreo:
   - `backend\sql\consultas\monitoreo_cargas.sql` a diario la primera semana;
   - `logs\rebajasreq.log` las primeras 24 h;
   - tarea **«rebajasREQ monitor»**, cada 5 minutos como SYSTEM, con `scripts\monitor.ps1`. Revisa el servicio,
     `/api/health` directo (8001) y por IIS con HTTPS (SNI de `rebajasreq.duckdns.org` contra `127.0.0.1:443`), el
     certificado que entrega IIS (válido y con 25 días o más: win-acme renueva unos 35 días antes) y el resultado de
     la tarea de win-acme. Avisa en el registro Application (origen `rebajasREQ`: Error 1 = problema, Información 2 =
     normalizado) y con un mensaje a quien tenga sesión abierta, solo cuando cambia el estado y cada 24 h mientras
     siga el problema. El estado queda en `C:\ProgramData\rebajasREQ\monitor_estado.json`.
   ```powershell
   # Probar a mano, sin avisar (debe decir «Sin problemas.»)
   powershell -NoProfile -ExecutionPolicy Bypass -File C:\apps\rebajasREQ\scripts\monitor.ps1 -Prueba
   # Crear la tarea (como administrador) y ejecutarla una vez
   schtasks /Create /TN "rebajasREQ monitor" /SC MINUTE /MO 5 /RU SYSTEM /RL HIGHEST /F /TR "powershell -NoProfile -ExecutionPolicy Bypass -File C:\apps\rebajasREQ\scripts\monitor.ps1"
   schtasks /Run /TN "rebajasREQ monitor"
   # Ver los avisos
   Get-EventLog -LogName Application -Source rebajasREQ -Newest 10 | Format-List TimeGenerated, EntryType, Message
   ```

## Reversa
- **App**: `C:\nssm\nssm.exe stop rebajasREQ` deja rebajasREQ sin efecto. El sitio de IIS se puede parar con
  `appcmd stop site rebajasreq`. Ninguno de los dos toca REQ.
- **Piloto**: SMART LEGAL vuelve a cargar su último Excel por REQ. La carga de REQ reemplaza la agencia completa y
  reaplica `Usp_Aplicar_Rebaja`, así que no hace falta SQL.
- **Prueba controlada (`009`)**: reversa comentada al final del script, desde `RebajasREQ_Prueba_Respaldo_*`.
- **Último recurso**: restaurar el `.bak` del 3.1 **con otro nombre** (`RESTORE DATABASE [Asignacion_Retiro_eq_resp]
  ... WITH MOVE ...`) y copiar desde ahí las tablas afectadas, con REQ. Nunca restaurar sobre la BD en uso.
