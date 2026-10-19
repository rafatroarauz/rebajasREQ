# Despliegue y mejoras pendientes de Briefing

Resultado de la auditoría técnica, actualizado con la prueba en el servidor y las decisiones del 2026-10-16 (la agencia
sale de la columna `AGENCIA` del Excel). Marca cada casilla al completarla. Contexto del ecosistema y estado de la prueba
en [documentacion_proyectos.md](documentacion_proyectos.md); funcionamiento en [README.md](README.md).

## Orden de trabajo (fases)
Ruta crítica: 0 → 1 → 3 → 4 → 5. La fase 2 avanza en paralelo con la 3, y la parte de TI de la fase 1 en paralelo con la 4.

| Fase | Qué | Estado (2026-10-19) |
|---|---|---|
| 0 | Datos del servidor en solo lectura (duración del SP, Destino, conteos) | ✅ Hecha |
| 1 | Decisiones de REQ y TI ([preguntas_req.md](preguntas_req.md)) | 🔶 P0 aclarada; P2–P5 con datos de la BD (2026-10-19) que respaldan las propuestas; faltan las respuestas |
| 2 | Código: archivo y usuario al SP, reintento solo de la carga que falló, timeouts con margen (~300 s), logs con fecha y rotación, script de NSSM | ✅ Hecha (2026-10-19); se ajusta si REQ responde distinto |
| 3 | Objetos SQL reales (respaldo, staging y SP reales, ajuste del `000`, prueba controlada, rotar la clave) | 🔶 Scripts escritos (`007`, `008`, `000`, `pruebas/009`); sin ejecutar: falta respaldo y OK de REQ |
| 4 | Servidor: `.env.production`, servicio NSSM, sitio de IIS, certificado con win-acme | 🔶 Script del servicio escrito; lo demás pendiente |
| 5 | Puesta en marcha: limpieza, usuarios, prueba de humo, piloto con una agencia, monitoreo | Pendiente |
| 6 | Después de salir (sección final) | Pendiente |

### Avance al 2026-10-19 (estimado)
Cada fase pesa según el esfuerzo y el riesgo hasta el resultado final (piloto en producción); la fase 6 no cuenta.

| Fase | Peso | Hecho | Qué falta |
|---|---|---|---|
| 1 Decisiones | 15 % | ~50 % | Respuestas de REQ (P0, OK al SP y la staging reales, P6) y de TI (P7–P10) |
| 2 Código | 20 % | 100 % | Nada, salvo que REQ responda distinto (p. ej. limitar usuarios por agencia) |
| 3 SQL real | 20 % | ~40 % | Respaldo de la BD, OK de REQ, correr `007`/`008`/`000`, prueba `009`, rotar la clave |
| 4 Servidor | 25 % | ~15 % | Python para todos los usuarios, NSSM, `C:\apps\briefingREQ`, `.env.production`, sitio de IIS, certificado |
| 5 Puesta en marcha | 20 % | 0 % | Limpieza, usuarios, prueba de humo, piloto con SMART LEGAL, monitoreo |
| **Total** | | **~40 %** | **Falta ~60 %**, casi todo depende de REQ, TI y del responsable |

Ruta crítica: **respaldo completo de la BD → OK de REQ → `007`, `008` y otra vez `000` → `pruebas/009`**.

Notas de la sesión del 2026-10-19:
- Se probó el `009` y se detuvo en la primera comprobación: no hay respaldo completo de menos de 24 h (el último es
  del 2026-07-28). No escribió nada.
- Respaldo sugerido (el admin, como `sa`): primero revisar la edición (`SERVERPROPERTY('Edition')`; Express no
  comprime) y el espacio en disco. Después
  `BACKUP DATABASE [Asignacion_Retiro_eq] TO DISK = N'<carpeta>\Asignacion_Retiro_eq_AAAAMMDD_full.bak' WITH COPY_ONLY, CHECKSUM, COMPRESSION, STATS = 10;`
  y `RESTORE VERIFYONLY ... WITH CHECKSUM`. Copiar el `.bak` fuera del servidor. Este respaldo no reduce el log de
  14,7 GB: eso lo resuelven los respaldos del log.
- Los scripts están en `backend\sql\` (`007_staging_real.sql`, `008_sp_real.sql`, `000_login_briefing_app.sql`) y en
  `backend\sql\pruebas\` (`009_prueba_controlada.sql`).
- Lo siguiente que puede preparar Claude sin esperar a nadie: la guía del sitio de IIS y el certificado con win-acme,
  y un resumen de `preguntas_req.md` para mandarle a REQ y TI.

## Ya hecho (prueba en `OPERACIONES-WEB`, 2026-10-16)
- [x] App corriendo con `npm start` en `:8001` contra la BD `Asignacion_Retiro_eq`, sobre objetos `Briefing_Prueba_*`.
- [x] Login SQL de mínimo privilegio `briefing_app` (`000_login_briefing_app.sql`), sin permisos sobre objetos de REQ.
- [x] `001`, `002`, `004` y `005_prueba_remoto.sql` ejecutados; carga real de 50 449 filas en estado OK.
- [x] Git del servidor por HTTPS con Git Credential Manager (el puerto 22 está bloqueado).
- [x] Verificado en Destino el resultado de la carga grande (2026-10-19): 50 449 filas, tipos convertidos, SP de 714 ms.
- [x] Relevamiento del servidor y de REQ (2026-10-19, solo lectura): carga de rebajas existente, `Usp_Aplicar_Rebaja`,
      IIS/ARR, win-acme, firewall y respaldos. Propuestas en [preguntas_req.md](preguntas_req.md).

## Decisiones de negocio pendientes (bloquean producción)
Preguntas detalladas, con contexto y recomendación, en [preguntas_req.md](preguntas_req.md).

- [x] Pregunta 0 aclarada (2026-10-19): REQ ya carga rebajas (borra la agencia, inserta y ejecuta `Usp_Aplicar_Rebaja`).
      Mientras Briefing esté en pruebas, REQ no se toca y las dos cargas conviven.
- [ ] Qué agencias pasan a Briefing y cuándo se deja de usar la carga de REQ. En producción gana la última carga de cada
      agencia: **una sola vía por agencia**.
- [ ] **SP real de producción**: aún no existe (`sp_Briefing_Prueba` es solo de prueba). Propuesta: copiar lo que hace
      REQ (`DELETE` de la agencia + `INSERT` con un `LoteId` por ejecución + `EXEC Usp_Aplicar_Rebaja`). La app ya le
      puede pasar el archivo y el usuario (`SP_RETIRO_PARAM_ARCHIVO`/`_USUARIO`). Acordar con REQ el contrato:
      recibe `@Agencia`, procesa solo esa agencia, es **idempotente** (el reintento vuelve a ejecutarlo para las
      agencias de la carga que falló) y usa `TRY/CATCH` con `THROW`. Medir su duración.
- [ ] **Staging real**: nombre, columnas y tipos; columna de agencia (`STAGING_COLUMNA_AGENCIA`).
- [ ] `IDPERIODO`, `CANAL` y `Abono`: propuesta, que el SP los descarte (son de la asignación). A confirmar.
- [ ] `LoteId`: uno por carga, como REQ (propuesta). Lo genera el SP con un `NEWID()` por ejecución.
- [ ] Datos sucios (`TIPO_MORA = #N/D`, `SALDO` vacío): REQ ya los acepta en todas sus agencias. Propuesta: el SP
      los guarda tal cual, como REQ. Varios `IDPERIODO` en un archivo es lo normal (la asignación tiene 33), así que
      la app no avisa.
- [ ] **Quién carga qué**: hoy cualquier usuario puede escribir cualquier agencia y el historial es común. Decidir si
      basta (usuarios solo de Cobranza) o si hace falta restringir agencias por usuario.

## Mejoras de código antes de producción
- [x] Límite de intentos en el login (`429` tras N fallos por usuario+IP).
- [x] Endpoint `/api/health` (`SELECT 1`), registrado antes de la ruta del SPA.
- [x] Con `APP_ENV=production`, desactivar `/docs` y `/openapi.json`.
- [x] `npm start` en `127.0.0.1` (detrás del proxy), no `0.0.0.0`.
- [x] `backend/.env.production.example` (el `.gitignore` ya lo permite, pero no existe).
- [x] Fijar versiones de `requirements.txt`.
- [x] Separar los scripts de prueba (`003_prueba_local`, `005_prueba_remoto`, `006_limpiar_prueba`) en `sql/pruebas/`.
- [x] Tests (`backend/tests/`, pytest, `repo` falso en memoria):
  - `excel.analizar` / `excel.leer`: emparejamiento flexible, duplicados, NOT NULL faltante, columnas ignoradas, archivo
    inválido, `MAX_FILAS`.
  - Agencia desde el Excel: fila sin `AGENCIA` → 422; varias agencias → `cargar_staging` recibe solo esas y el SP se
    ejecuta una vez por agencia.
  - Fallo del SP en la 2.ª agencia → carga en `ERROR`; `reintentar-sp` reprocesa solo las agencias pendientes de esa carga (no
    las de otras cargas que sigan en staging); sin nada pendiente → 409.
  - Una carga a la vez (409), login bloqueado (429), POST sin `X-Requested-With` (403).
- [x] El SP puede recibir el archivo y el usuario (`SP_RETIRO_PARAM_ARCHIVO`/`_USUARIO`, opcionales).
- [x] *Reintentar* procesa solo las agencias de la carga que falló, con su archivo original (en memoria).
- [x] Logs con fecha (app y uvicorn) y script del servicio `scripts/servicio_nssm.ps1` (rotación de logs con NSSM).
- [x] Revisar `npm audit` del front: 7 altas, todas en el CLI de `shadcn` (no llegan al navegador); el arreglo rompe compatibilidad, no se aplicó.

## Ruta de despliegue

### A) Producción (servidor `OPERACIONES-WEB`, `C:\apps\briefingREQ`)
- [ ] Respaldo de la BD y confirmación con REQ antes de crear objetos reales. ⚠️ El último completo es del 2026-07-28 y
      el log (modelo FULL sin respaldos de log) ocupa 14,7 GB: avisar a quien administre la BD.
- [ ] Staging y SP reales: borradores en `sql/007_staging_real.sql` (`dbo.Briefing_Staging_Rebaja`) y
      `sql/008_sp_real.sql` (`dbo.sp_Briefing_Aplicar_Rebaja`). Los revisa REQ y los ejecuta un admin.
- [x] `000_login_briefing_app.sql` ya incluye los GRANT de los objetos reales (EXECUTE del SP; SELECT/INSERT/DELETE de
      la staging) y los REVOKE de los de prueba, comentados.
- [ ] Prueba controlada del SP real: `sql/pruebas/009_prueba_controlada.sql`, en una ventana acordada con REQ y
      **antes** de vaciar la staging de prueba con el `006`. Lo que revisa:
      - que haya un respaldo completo de la BD de menos de 24 h;
      - que la agencia (SMART LEGAL) tenga las mismas filas en la staging de prueba que en el destino.

      Después hace un respaldo propio, ejecuta el SP como `briefing_app`, mide la duración y verifica:
      - destino y asignación sin diferencias;
      - un solo `LoteId`;
      - `FilaNumero` desde 2.
- [ ] Correr otra vez el `000` después del 007/008, **rotar la contraseña** de `briefing_app` y quitar los permisos de
      prueba.
- [ ] `backend/.env.production` en el servidor: `APP_ENV=production`, `COOKIE_SECURE=true`, `JWT_SECRET` nuevo
      (`python -c "import secrets; print(secrets.token_urlsafe(64))"`), `FRONTEND_ORIGIN` real, nombres reales de staging/SP.
      Nunca copiar el `.env` de pruebas ni subirlo a git.
- [ ] Vaciar los datos de prueba (`006_limpiar_prueba.sql`) y decidir si se borran los objetos `Briefing_Prueba_*`.
- [ ] `git pull`; `pip install -r requirements.txt`; `npm run install:all`; `npm run build`.
- [ ] Parar el uvicorn de prueba lanzado a mano con `--host 0.0.0.0` (hoy no está expuesto, porque el firewall no abre
      el 8001).
- [ ] Crear `C:\apps\briefingREQ` (hoy no existe: la prueba corre desde `C:\briefREQ\briefingREQ-main`).
- [ ] Instalar Python 3.13 **para todos los usuarios** (hoy está en el perfil de `OPCWEB`, que la cuenta del servicio
      no puede leer) y recrear `backend\.venv` con ese Python.
- [ ] Instalar NSSM (no está instalado) y correr, como administrador,
      `scripts\servicio_nssm.ps1 -Carpeta C:\apps\briefingREQ -Nssm <ruta>\nssm.exe`. El script:
      - comprueba los requisitos;
      - crea el servicio `briefingREQ` con `uvicorn app.main:app --host 127.0.0.1 --port 8001 --workers 1` y
        `ENV_FILE=.env.production`, con la cuenta `LocalService`, que solo puede leer la app y escribir en `logs`;
      - lo configura con reinicio automático, arranque diferido y log en `logs\briefing.log`, rotado a los 10 MB;
      - al final prueba `/api/health`.
- [ ] Tarea programada que borre los logs rotados viejos (NSSM no los borra).
- [ ] Prueba de humo: `/api/health` → login → vista previa → carga → SP → historial, más un fallo del SP y su reintento.
- [ ] Crear los usuarios de la app: `python -m scripts.create_user <usuario>`. Borrar el usuario `prueba`.

### B) Dominio web
- [ ] Nombre: propuesta `briefing.pickupec.duckdns.org`; ya resuelve a la IP del servidor, sin tocar DNS (a confirmar).
- [ ] Sitio **nuevo** de IIS con bindings de host `briefing.pickupec.duckdns.org` en 80 y 443 (SNI) y regla de rewrite
      hacia `127.0.0.1:8001`. URL Rewrite y ARR ya están instalados y el proxy ya está activo. No se toca el
      `Default Web Site` de REQ.
- [ ] Certificado de Let's Encrypt con win-acme (`C:\win-acme`, validación HTTP-01 por el 80), **dejando la renovación
      programada**. Redirigir 80 → 443 y activar HSTS.
- [ ] Avisar a quien administre REQ que su certificado (`pickupec.duckdns.org`) vence el 2027-01-12 sin renovación
      programada.
- [ ] Ajustar `FRONTEND_ORIGIN` al dominio final y mantener `COOKIE_SECURE=true`.
- [ ] Subir los límites del proxy: tamaño (`MAX_UPLOAD_MB`; el Excel real pesa ~4 MB) y espera (duración del SP × agencias).
- [ ] Restringir el acceso por IP o VPN si solo Cobranza/agencias deben entrar.

### C) Puesta en marcha
- [ ] Piloto con una sola agencia en una ventana acordada, que deje de cargarse por REQ mientras dure; revisar el
      resultado en `Tbl_Rebaja_Retiro_Equipos` y en `Tbl_Asignacion_Retiro_Equipo`.
- [ ] Monitoreo: tarea programada contra `/api/health`; alerta si `AppCargas` tiene `ERROR` o cargas `EN_PROCESO`
      demasiado tiempo; revisar logs las primeras 24 h; respaldo de las tablas `App*`.
- [ ] Plan de reversa: parar el servicio y reglas claras para restaurar staging/destino.

## Después de salir
- [ ] Bloqueo de «una carga a la vez» en la BD (`sp_getapplock`) en vez de `threading.Lock`.
- [ ] Carga asíncrona con estado en BD y polling si el SP tarda (evita timeouts del proxy).
- [ ] Política de contraseñas y expiración de usuarios.
- [ ] Quitar la columna `AppUsuarios.Agencia` (sin uso desde el 2026-10-16) o reutilizarla si se restringe por agencia.
- [ ] Ya con REQ modificable: retirar su carga de rebajas o coordinarla con Briefing. Proponer a REQ las mejoras a
      `Usp_Aplicar_Rebaja` (detalle en la pregunta 1 de [preguntas_req.md](preguntas_req.md)): que devuelva `APLICA` a 1,
      que no borre el saldo con vacíos, que cruce también por `CONTRATO` (y por agencia: 3 695 series están en más de
      una) y un índice por `NUMERO_SERIE` en `Tbl_Asignacion_Retiro_Equipo`.

### Flujo de trabajo (git)
- [ ] Ramas + Pull Requests (la protección de `main` queda para más adelante).
- [ ] CI con GitHub Actions: lint, tests y build.
- [ ] Tags de versión (`v0.1.0`) y `CHANGELOG`.
- [ ] Dependabot y escaneo de secretos (`gitleaks`).
