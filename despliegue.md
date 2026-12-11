# Despliegue y mejoras pendientes de rebajasREQ

Plan único de lo que falta para salir a producción, en orden. Marca cada casilla al completarla. Contexto del ecosistema
y estado de la prueba en [documentacion_proyectos.md](documentacion_proyectos.md); funcionamiento en
[README.md](README.md); preguntas abiertas en [preguntas_req.md](preguntas_req.md).

## Forma de trabajo (desde el 2026-10-19)
- El proyecto se termina **desde el repo local**. Claude ya no trabaja en el servidor `OPERACIONES-WEB`.
- Lo que se hace en el servidor lo ejecuta el **responsable**, con los comandos y scripts que deja Claude en el repo.
- Para revisar la BD, Claude entrega queries **de solo lectura**; el responsable las corre como `sa` en SSMS y pega el
  resultado en el chat. Los scripts que escriben (DDL, `009`) los revisa REQ y los ejecuta un admin.

Quién hace cada paso: **Claude** (repo local), **Responsable** (servidor, dominio, certificado y red), **REQ** (dueños
de la app y la BD de Retiro de Equipos). Los comandos del servidor están en [guia_servidor.md](guia_servidor.md).

**Excepción del 2026-12-03**: el responsable autorizó a Claude a trabajar directamente en el servidor (paso R, gestión
de usuarios y etapa 3). Lo aprendido ese día, por si se repite:
- en el servidor, el modo auto de Claude Code bloquea borrados, `nssm remove` y `schtasks /Create`: el responsable los
  corre con `!`, que usa **bash** (rutas `C:/...`, `MSYS_NO_PATHCONV=1` si hay argumentos `/X`, cmdlets dentro de
  `powershell -NoProfile -Command '...'`), de a uno;
- `git push`/`pull`/`fetch` los corre siempre el responsable con `!` (necesitan sus credenciales);
- en PowerShell 5.1, un mensaje de commit con comillas dobles rompe `git commit -m`: usar `git commit -F <archivo>`;
- git no tiene usuario configurado en el servidor: commitear con
  `-c user.name="Rafael" -c user.email="239631214+rafatroarauz@users.noreply.github.com"`.

## En producción desde el 2026-12-11 (21:27 UTC): estado y pendientes
**rebajasREQ ya escribe en REQ.** `.env.production` apunta a `RebajasREQ_Staging_Rebaja` y
`sp_RebajasREQ_Aplicar_Rebaja` (con `@Archivo` y `@Usuario`); la versión en modo prueba quedó en
`backend\.env.production.prueba` (fuera de git; su clave ya no sirve tras el 3.4). Lo que se hizo ese día, en orden:
1. SSMS: el SP real de la BD es el `008` corregido; `Usp_Aplicar_Rebaja` sin cambios desde el 2026-10-20 (el ensayo
   valía); COMSATESA sin cargas por REQ desde el 2026-10-20.
2. Respaldo COPY_ONLY `Asignacion_Retiro_eq_20261211_full.bak` (posiciones 1 y 2, la 2 verificada, 20:45 UTC).
3. Tarea «rebajasREQ monitor» (6.5) creada y probada.
4. OK del DBA de REQ (Enmanuel), que siguió la carga en vivo. `prueba` desactivado, `.env.production` a los objetos
   reales y reinicio (6.0).
5. Carga real con `admin`: `COMSATESA_Rebaja_Retiro_equipos_20261209.xlsx`, 5 782 filas, OK, SP de 787 ms
   (`AppCargas` 14). En `Tbl_Rebaja_Retiro_Equipos`: un lote (`5977A86C-11B4-4E0F-8E54-81CDDBAC5E5B`), `FilaNumero`
   de 2 a 5 783, archivo y usuario `admin`; reemplazó las 6 991 filas del 2026-10-20. Asignación de COMSATESA: 5 782
   equipos, 5 754 con `APLICA = 1`, saldo 12 189 293,77. El DBA aprobó el resultado (6.3 y arranque del 6.4).
6. 6.1: `006` ejecutado y borrada la carga 13 de `AppCargas` (`admin`, hecha en modo prueba el 2026-12-04, nunca llegó
   a REQ). Solo queda la 14.
7. 3.4: clave nueva y REVOKE de prueba. **Incidente**: el `ALTER LOGIN` no se ejecutó, la app arrancó con la clave
   nueva y el login se **bloqueó** a los 3 intentos (`CHECK_POLICY`). Se paró el servicio, se aplicó en SQL la clave
   del `.env` con `ALTER LOGIN ... WITH PASSWORD = N'...' UNLOCK` y se volvió a arrancar. Para otra rotación: primero
   el `ALTER LOGIN` (comprobar `LOGINPROPERTY(..., 'PasswordLastSetTime')`) y recién después el `.env` y el reinicio.
   Permisos finales de `rebajasreq_app` (10): `AppCargas` y `AppUsuarios` (SELECT, INSERT, UPDATE),
   `RebajasREQ_Staging_Rebaja` (SELECT, INSERT, DELETE) y EXECUTE en `sp_RebajasREQ_Aplicar_Rebaja`.

**Pendientes**:
- **6.2** usuarios reales: solo Cobranza carga (confirmado el 2026-12-11; no se restringe por agencia). El encargado,
  con `admin`, creará dos usuarios más desde la pantalla Usuarios.
- **6.4** piloto: COMSATESA solo se carga por rebajasREQ (el DBA no la carga a mano). Decidir con el DBA cuándo se suma
  otra agencia.
- **6.5** a mano: `logsebajasreq.log` las primeras 24 h y `consultas/monitoreo_cargas.sql` a diario la primera semana.
- Copiar fuera del servidor los `.bak` del 2026-12-04 y del 2026-12-11.
- `git push` pendiente: el 2026-12-11 GitHub respondió «Repository not found» (credencial vencida del Git Credential
  Manager; borrarla con `git credential reject` y volver a iniciar sesión).

**Ensayo del 2026-12-04** (`pruebas/011_ensayo_sin_guardar.sql`, siempre hace ROLLBACK): 5 845 filas, un lote, sin
diferencias con el SP de prueba; solo cambiaba COMSATESA. El primer intento también cambiaba EDATEL, RESUELVA y SICOSA:
REQ le agregó `@Agencia` y `@LoteId` a `Usp_Aplicar_Rebaja` el 2026-10-20 y el `008` lo llamaba sin ellos (corregido).

## Avance al 2026-10-20 (estimado; al 2026-12-03 ver «Próxima sesión»)
Cada etapa pesa según el esfuerzo y el riesgo hasta el piloto en producción; «Después de salir» no cuenta.

| Etapa | Peso | Hecho | Qué falta |
|---|---|---|---|
| Código | 15 % | 100 % | Nada, salvo que REQ responda distinto (p. ej. limitar usuarios por agencia) |
| 1 Preparar desde local | 5 % | 100 % | Nada |
| 2 Decisiones | 15 % | ~90 % | Decididas (2026-10-19); falta pasarle a REQ el resumen y acordar la ventana del `009` y del piloto |
| 3 Base de datos | 20 % | ~40 % | Scripts escritos; falta respaldo, OK de REQ, ejecutarlos, `009`, rotar la clave |
| 4 Servidor | 20 % | 100 % | Hecho (2026-10-20), en modo prueba: servicio `rebajasREQ` en marcha |
| 5 Dominio y HTTPS | 10 % | ~90 % | 5.0 a 5.3 hechos (certificado el 2026-10-20); falta el 5.5 |
| 6 Puesta en marcha | 15 % | 0 % | Limpieza, usuarios, prueba de humo, piloto, monitoreo |
| **Total** | | **~70 %** | Lo que falta es casi todo trabajo en el servidor (responsable) |

**Cambio de nombre (2026-11-26)**: la app pasó de **Briefing** a **rebajasREQ**. En el servidor se renombró el
**2026-12-03** (paso R de [guia_servidor.md](guia_servidor.md), R.1 a R.11; resultado y desvíos en la guía).
- [x] **R** (2026-12-03) Renombrar en el servidor: DuckDNS, servicio, carpeta, `010` + `005` + `000` (login nuevo
      `rebajasreq_app`), IIS, certificado y verificación desde fuera (carga de `Book1.xlsx` en OK, historial intacto).
- [x] **R.10** (2026-12-03) Restos: borrados `briefingreq` en DuckDNS, `C:\briefREQ` y
      `C:\apps\rebajasREQ\logs\briefing.log`. El Excel de prueba quedó en `C:\apps\Book1.xlsx`.
- [x] **R.11** Token de DuckDNS: hubo una copia suelta (`C:\win-acme-briefing\duckdns-token.txt`, borrada el
      2026-12-03) legible por todos los usuarios del servidor. **No se rota** (decisión del responsable, 2026-12-03):
      solo él usa el servidor y nada fuera de él usa el token. Revisar si cambia quién entra al servidor.

**Dónde quedamos (2026-12-03, después del paso R)**: el hosting en modo prueba está terminado. rebajasREQ responde en
**`https://rebajasreq.duckdns.org`**, con su certificado y su renovación. La carga de `Book1.xlsx` con `prueba` dio
OK desde fuera. Lo siguiente es la ruta crítica (2.1 → etapa 3) y el 5.5. Estado del servidor:
- servicio `rebajasREQ` (NSSM, `LocalService`) en marcha en `127.0.0.1:8001`, desde `C:\apps\rebajasREQ`, con
  `.env.production` en modo prueba (`rebajasreq_app`, `RebajasREQ_Prueba_*`); `/api/health` → 200;
- Python 3.13.14 en `C:\Python313` (paquete NuGet) y NSSM en `C:\nssm`; tarea «rebajasREQ limpiar logs» creada;
- sitio de IIS `rebajasreq` (id 3, pool `rebajasreq`, `C:\inetpub\rebajasreq`) y granja de ARR `rebajasreq` →
  `127.0.0.1:8001`, timeout 5 min; bindings `http` y `https` de `rebajasreq.duckdns.org` (el 80 responde 301 hacia
  https). Sin reglas globales de rewrite. REQ sigue igual (200 en https);
- certificado de Let's Encrypt de `rebajasreq.duckdns.org` (vence el 2027-03-03), emitido con `C:\win-acme-rebajasreq`
  (`ClientName` `win-acme-rebajasreq`, `AllowDnsSubstitution` en `false`), con una cuenta ACME nueva **sin correo**.
  La validación es por DNS (DNS-01): `scripts\duckdns_txt.ps1` publica el TXT con el token guardado en
  `C:\ProgramData\win-acme-rebajasreq\duckdns_token.txt`. La tarea `win-acme-rebajasreq renew (...)` está en Ready y
  la próxima renovación es después del 2027-01-27. Let's Encrypt ya no avisa por correo de vencimientos: el aviso de
  una renovación fallida va en el monitoreo (6.5);
- el puerto 80 del servidor solo responde desde América y España (filtro de red delante), por eso no se usa HTTP-01;
- la prueba vieja (`C:\briefREQ\briefingREQ-main`, `npm start`) está parada y **no vuelve a arrancar**: el instalador de
  Python dejó incompleto el Python del perfil de `OPCWEB` (ver 4.2). Pendiente: desinstalar los restos de «Python
  3.13.14» de `C:\Program Files\Python313` y, si se quiere, reinstalar el de `OPCWEB`;
- el servidor está detrás de NAT (`192.168.10.3` → `190.56.16.75`) y no llega a su propia IP pública: las pruebas con el
  nombre público se hacen desde fuera (p. ej. un celular con datos), o desde el servidor contra `127.0.0.1` con `Host`.

Ruta crítica: **2.1 (resumen a REQ y ventana) → etapa 3 → 6.0 → etapa 6**. Las etapas 4 y 5 (hosting) **no esperan
a la 3**: se montan ya en modo prueba, contra los objetos `RebajasREQ_Prueba_*` (sección «Montar el hosting ya» de
[guia_servidor.md](guia_servidor.md)). No se usa Vercel: el backend tiene que llegar al SQL Server del servidor, que
no está abierto a Internet, y la app guarda estado en memoria con un solo worker.

## Etapa 1 — Preparar desde local (Claude; no espera a nadie)
- [x] **1.1** Resumen para REQ: [resumen_req.md](resumen_req.md) (qué se crea, qué se pide y avisos).
- [x] **1.2** Guía del servidor con los comandos exactos de las etapas 3 a 6: [guia_servidor.md](guia_servidor.md),
      más el `web.config` del sitio en `deploy/iis/` (rewrite a la granja, 80 → 443, HSTS, límite de subida).
- [x] **1.3** `scripts/limpiar_logs.ps1` (borra los logs rotados de más de 30 días; se programa en el paso 4.6).
- [x] **1.4** Queries de solo lectura en `backend/sql/consultas/`: `revision_piloto.sql` y `monitoreo_cargas.sql`.
      El `009` ya trae su propia verificación (tablas a–d).
- [x] **1.5** Reversa: sección «Reversa» de [guia_servidor.md](guia_servidor.md).

## Etapa 2 — Decisiones
Decididas el 2026-10-19 por el responsable: se adoptan las recomendaciones de [preguntas_req.md](preguntas_req.md),
**siempre que no afecten a REQ**. Lo que tocaría REQ queda como aviso o en «Después de salir».
- [x] P0 aclarada: REQ ya carga rebajas; mientras rebajasREQ esté en pruebas, REQ no se toca y las dos cargas conviven.
- [x] **2.2** Piloto con SMART LEGAL y una sola vía por agencia (mientras dure, SMART LEGAL no se carga por REQ).
- [x] **2.3** SP real = `008_sp_real.sql` (objeto nuevo; llama a `Usp_Aplicar_Rebaja` sin cambiarlo).
- [x] **2.4** Staging real = `007_staging_real.sql`.
- [x] **2.5** El SP descarta `IDPERIODO`/`CANAL`/`Abono`; un `LoteId` por carga; datos tal cual, como REQ; la app no
      avisa por varios `IDPERIODO`.
- [x] **2.6** Quién carga: se deja como está (cualquier usuario de la app, creados por el responsable).
- [x] **2.7** Dominio `briefing.pickupec.duckdns.org`, que el 2026-10-20 pasó a `briefingreq.duckdns.org` (ver 5.2) y el 2026-11-26 a **`rebajasreq.duckdns.org`** (paso R); Let's Encrypt con win-acme solo para rebajasREQ; sitio nuevo de
      IIS con granja de ARR propia; acceso público con el límite de login.
- [x] **2.1** (2026-12-03) Pasarle a REQ [resumen_req.md](resumen_req.md) y acordar la ventana del `009` y del
      piloto, y que SMART LEGAL no cargue por REQ mientras dure. REQ dio el OK para la etapa 3 el mismo día.

## Etapa 3 — Base de datos (Responsable en el servidor, en la ventana acordada con REQ)
- [x] **3.1** (2026-12-03 16:31, COPY_ONLY verificado; vale para el `009` hasta el 2026-12-04 16:31) Respaldo
      completo. Primero revisar la edición (`SERVERPROPERTY('Edition')`; Express no comprime) y el
      espacio en disco. Después
      `BACKUP DATABASE [Asignacion_Retiro_eq] TO DISK = N'<carpeta>\Asignacion_Retiro_eq_AAAAMMDD_full.bak' WITH COPY_ONLY, CHECKSUM, COMPRESSION, STATS = 10;`
      y `RESTORE VERIFYONLY ... WITH CHECKSUM`. Copiar el `.bak` fuera del servidor. ⚠️ El último completo es del
      2026-07-28 y el log (modelo FULL sin respaldos de log) ocupa 14,7 GB: este respaldo no lo reduce; avisar a
      quien administre la BD.
- [x] **3.2** (2026-12-04 01:03 UTC) Ejecutar `007_staging_real.sql`, `008_sp_real.sql` y otra vez
      `000_login_rebajasreq_app.sql` (ya trae los GRANT de los objetos reales). Los dos GRANT del
      bloque «Producción (007/008)» se aplicaron a mano (ver «Próxima sesión»).
- [x] **3.3** (2026-12-04, con `pruebas/011_ensayo_sin_guardar.sql` y COMSATESA; ver «Próxima sesión»). El `009` queda
      opcional, y solo se puede hacer antes del 6.0. Plan original: `pruebas/009_prueba_controlada.sql`, en una ventana acordada con REQ y **antes** de
      vaciar la staging de prueba con el `006`. Lo que revisa:
      - que haya un respaldo completo de menos de 24 h;
      - que SMART LEGAL tenga las mismas filas (cantidad y contenido) en la staging de prueba que en el destino.

      Al 2026-12-03 la última carga de REQ para SMART LEGAL es del 2026-12-02:
      `SMART LEGAL_Rebaja_Retiro_equipos_20261202.xlsx` (43 924 filas, un lote). Antes del `009` hay que subir a
      rebajasREQ, en modo prueba, el último Excel que haya cargado REQ en ese momento.

      Después hace un respaldo propio, ejecuta el SP como `rebajasreq_app`, mide la duración y verifica destino y
      asignación sin diferencias, un solo `LoteId` y `FilaNumero` desde 2. El responsable pega el resultado en el chat
      y Claude lo revisa.
- [x] **3.4** (2026-12-11; ver «En producción») Rotar la contraseña de `rebajasreq_app` y quitar los permisos de prueba (REVOKE comentados en el `000`).

## Etapa 4 — Servidor (Responsable, con la guía del paso 1.2)
- [x] **4.1** (2026-10-20) Crear `C:\apps\rebajasREQ` (hoy la prueba corre desde `C:\briefREQ\briefingREQ-main`) y clonar el repo
      por HTTPS.
- [x] **4.2** (2026-10-20) Python 3.13.14 **para todos los usuarios** en `C:\Python313`, desde el paquete NuGet de
      python.org (el instalador `.exe` chocó con el Python del perfil de `OPCWEB` y dejó los dos incompletos); crear
      `backend\.venv`, `pip install -r requirements.txt`, `npm run install:all` y `npm run build`.
- [x] **4.3** (2026-10-20, en modo prueba: staging y SP `RebajasREQ_Prueba_*`) `backend\.env.production` desde `backend\.env.production.example`: `APP_ENV=production`,
      `COOKIE_SECURE=true`, `JWT_SECRET` nuevo (`python -c "import secrets; print(secrets.token_urlsafe(64))"`),
      `FRONTEND_ORIGIN` final, staging y SP reales, `SP_RETIRO_PARAM_ARCHIVO`/`_USUARIO` y `SP_TIMEOUT_SECONDS` con
      margen (~300 s). Nunca copiar el `.env` de pruebas ni subirlo a git.
- [x] **4.4** (2026-10-20) Parar el uvicorn de prueba lanzado a mano con `--host 0.0.0.0` (el firewall no abre el 8001).
- [x] **4.5** (2026-10-20) Instalar NSSM (en `C:\nssm`) y correr, como administrador,
      `scripts\servicio_nssm.ps1 -Carpeta C:\apps\rebajasREQ -Nssm <ruta>\nssm.exe`. El script:
      - comprueba los requisitos;
      - crea el servicio `rebajasREQ` con `uvicorn app.main:app --host 127.0.0.1 --port 8001 --workers 1` y
        `ENV_FILE=.env.production`, con la cuenta `LocalService`, que solo puede leer la app y escribir en `logs`;
      - lo configura con reinicio automático, arranque diferido y log en `logs\rebajasreq.log`, rotado a los 10 MB;
      - al final prueba `/api/health`.
- [x] **4.6** (2026-10-20) Programar la limpieza de logs del paso 1.3.

## Etapa 5 — Dominio y HTTPS (Responsable)
- [x] **5.0** Comprobaciones previas de solo lectura (2026-10-20): sin reglas globales de rewrite ni granjas; REQ con
      bindings comodín en 80/443 más `pickupec.duckdns.org` con SNI; sin renovaciones ni tareas de win-acme. Falta ver
      `ClientName`/`ConfigurationPath` de `C:\win-acme\settings.json` antes del 5.2.
- [x] **5.1** (2026-10-20; el binding 443 lo creó win-acme en el 5.2) Sitio **nuevo** de IIS con bindings de host `rebajasreq.duckdns.org` (antes `briefing.pickupec.duckdns.org` y `briefingreq.duckdns.org`) en 80 y 443 (SNI). Granja de
      ARR propia (`rebajasreq`, servidor `127.0.0.1:8001`, timeout 300 s) y regla de rewrite **del sitio** hacia esa
      granja, enviando `X-Forwarded-For`. Al crear la granja, **rechazar** la regla global que ofrece IIS. URL Rewrite y
      ARR ya están instalados y el proxy activo. No se toca el `Default Web Site` de REQ ni los ajustes globales de ARR.
- [x] **5.2** (2026-10-20) Certificado de Let's Encrypt con una **copia propia** de win-acme (`C:\win-acme-rebajasreq`,
      con `ClientName` propio, para que su tarea no renueve también el certificado de REQ), con la renovación
      programada. Redirección 80 → 443 y HSTS desde el `web.config`. HTTP-01 falló, porque el 80 solo responde desde
      América y España. Se validó por **DNS-01** con DuckDNS (`scripts/duckdns_txt.ps1`), en un dominio propio,
      `briefingreq.duckdns.org` (hoy `rebajasreq.duckdns.org`, paso R): `pickupec` no está en la cuenta de DuckDNS del responsable.
- [x] **5.3** (2026-10-20, con el `web.config` del 5.1) Límite de subida en el `web.config` del sitio (30 MB en IIS; la app corta a 25 con `MAX_UPLOAD_MB`; el
      Excel real pesa ~4 MB). Ya viene en `deploy/iis/web.config`. El timeout lo da la granja (5.1); si no se usa granja, `SP_TIMEOUT_SECONDS` menor a 120 s en
      `.env.production`.
- [ ] **5.4** (Opcional) Restringir por IP en el sitio de rebajasREQ si más adelante hace falta (P10: hoy es público).
- [x] **5.5** (2026-12-03, avisado) Avisar a quien administre REQ que su certificado (`pickupec.duckdns.org`) vence el 2027-01-12 sin
      renovación programada.

## Etapa 6 — Puesta en marcha
- [x] **6.0** (2026-12-11 21:27 UTC) Pasar `.env.production` a los objetos reales y reiniciar el servicio (después de 3.1–3.3; ver
      [guia_servidor.md](guia_servidor.md)), y luego hacer el 3.4.
- [x] **6.1** (2026-12-11; los objetos `RebajasREQ_Prueba_*` se dejan) Vaciar los datos de prueba (`006_limpiar_prueba.sql`) y decidir si se borran los objetos `RebajasREQ_Prueba_*`.
- [ ] **6.2** Crear el usuario `admin` (`python -m scripts.create_user admin`, una vez; **hecho el 2026-12-03**) y,
      desde la pantalla **Usuarios** de la app, los usuarios reales; desactivar el usuario `prueba`.
- [x] **6.3** (2026-12-11, con la carga real de COMSATESA; el fallo del SP y su reintento no se
      probaron en producción; los cubren los tests) Prueba de humo: `/api/health` → login → vista previa → carga → SP → historial, más un fallo del SP y su
      reintento.
- [ ] **6.4** (en curso desde el 2026-12-11, con **COMSATESA**) Piloto con SMART LEGAL en una ventana acordada; esa agencia deja de cargarse por REQ mientras dure.
      Revisar destino y asignación con las queries del paso 1.4.
- [ ] **6.5** Monitoreo: tarea «rebajasREQ monitor» con `scripts/monitor.ps1` (**creada y probada el 2026-12-11**:
      servicio, `/api/health` directo y por IIS, certificado y win-acme), queries de `AppCargas`, logs las primeras 24 h,
      respaldo de las tablas `App*` y aviso si falla la renovación del certificado (la cuenta ACME no tiene correo y
      Let's Encrypt ya no avisa de vencimientos).

## Ya hecho
- [x] Código terminado (2026-10-19): agencia desde el Excel, límite de login, `/api/health`, sin `/docs` en producción,
      `npm start` en `127.0.0.1`, `.env.production.example`, versiones fijadas, scripts de prueba en `sql/pruebas/`,
      tests, archivo y usuario al SP, reintento solo de la carga que falló, timeouts con margen, logs con fecha y
      script de NSSM. `npm audit`: 7 altas en el CLI de `shadcn` (no llegan al navegador); el arreglo rompe
      compatibilidad, no se aplicó.
- [x] Prueba en `OPERACIONES-WEB` (2026-10-16): app en `:8001` contra `Asignacion_Retiro_eq`, sobre objetos
      `RebajasREQ_Prueba_*`, con el login `rebajasreq_app`; `001`, `002`, `004` y `005` ejecutados; carga real de 50 449
      filas en estado OK. Git del servidor por HTTPS (el puerto 22 está bloqueado).
- [x] Destino de la carga grande verificado (2026-10-19): 50 449 filas, tipos convertidos, SP de 714 ms.
- [x] Relevamiento del servidor y de REQ (2026-10-19, solo lectura): carga de rebajas existente, `Usp_Aplicar_Rebaja`,
      IIS/ARR, win-acme, firewall y respaldos. Detalle en [preguntas_req.md](preguntas_req.md).
- [x] Scripts SQL reales escritos, sin ejecutar: `007`, `008`, `000` actualizado y `pruebas/009`. El `009` se intentó y
      se detuvo en la primera comprobación por falta de respaldo; no escribió nada.

## Después de salir
- [ ] Bloqueo de «una carga a la vez» en la BD (`sp_getapplock`) en vez de `threading.Lock`.
- [ ] Carga asíncrona con estado en BD y polling si el SP tarda (evita timeouts del proxy).
- [ ] Política de contraseñas y expiración de usuarios (hoy: mínimo 10 caracteres; la gestión de usuarios por el
      `admin` está desde el 2026-12-03).
- [ ] Quitar la columna `AppUsuarios.Agencia` (sin uso desde el 2026-10-16) o reutilizarla si se restringe por agencia.
- [ ] Ya con REQ modificable: retirar su carga de rebajas o coordinarla con rebajasREQ. Proponer a REQ las mejoras a
      `Usp_Aplicar_Rebaja` (detalle en la pregunta 1 de [preguntas_req.md](preguntas_req.md)): que devuelva `APLICA` a 1,
      que no borre el saldo con vacíos, que cruce también por `CONTRATO` (y por agencia: 3 695 series están en más de
      una) y un índice por `NUMERO_SERIE` en `Tbl_Asignacion_Retiro_Equipo`.

### Flujo de trabajo (git)
- [ ] Ramas + Pull Requests (la protección de `main` queda para más adelante).
- [ ] CI con GitHub Actions: lint, tests y build.
- [ ] Tags de versión (`v0.1.0`) y `CHANGELOG`.
- [ ] Dependabot y escaneo de secretos (`gitleaks`).
