# Despliegue y mejoras pendientes de Briefing

Resultado de la auditoría técnica, actualizado con la prueba en el servidor y las decisiones del 2026-10-16 (la agencia
sale de la columna `AGENCIA` del Excel). Marca cada casilla al completarla. Contexto del ecosistema y estado de la prueba
en [documentacion_proyectos.md](documentacion_proyectos.md); funcionamiento en [README.md](README.md).

## Ya hecho (prueba en `OPERACIONES-WEB`, 2026-10-16)
- [x] App corriendo con `npm start` en `:8001` contra la BD `Asignacion_Retiro_eq`, sobre objetos `Briefing_Prueba_*`.
- [x] Login SQL de mínimo privilegio `briefing_app` (`000_login_briefing_app.sql`), sin permisos sobre objetos de REQ.
- [x] `001`, `002`, `004` y `005_prueba_remoto.sql` ejecutados; carga real de 50 449 filas en estado OK.
- [x] Git del servidor por HTTPS con Git Credential Manager (el puerto 22 está bloqueado).
- [x] Verificado en Destino el resultado de la carga grande (2026-10-19): 50 449 filas, tipos convertidos, SP de 714 ms.

## Decisiones de negocio pendientes (bloquean producción)
Preguntas detalladas, con contexto y recomendación, en [preguntas_req.md](preguntas_req.md).

- [ ] **SP real de producción**: aún no existe (`sp_Briefing_Prueba` es solo de prueba). Acordar con REQ el contrato:
      recibe `@Agencia`, procesa solo esa agencia, es **idempotente** (el reintento vuelve a ejecutarlo para *todas* las
      agencias que haya en staging, no solo la que falló) y usa `TRY/CATCH` con `THROW`. Medir su duración.
- [ ] **Staging real**: nombre, columnas y tipos; columna de agencia (`STAGING_COLUMNA_AGENCIA`).
- [ ] `IDPERIODO`, `CANAL` y `Abono`: ¿se agregan a `Tbl_Rebaja_Retiro_Equipos` o el SP los descarta?
- [ ] `LoteId`: ¿uno por fila (hoy, `NEWID()`) o uno por carga?
- [ ] Datos sucios (`TIPO_MORA = #N/D`, `SALDO` vacío) y archivos con varios `IDPERIODO`: ¿los trata el SP o la app
      debe rechazarlos o avisar?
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
  - Fallo del SP en la 2.ª agencia → carga en `ERROR`; `reintentar-sp` reprocesa las agencias de staging; staging vacía → 409.
  - Una carga a la vez (409), login bloqueado (429), POST sin `X-Requested-With` (403).
- [x] Revisar `npm audit` del front: 7 altas, todas en el CLI de `shadcn` (no llegan al navegador); el arreglo rompe compatibilidad, no se aplicó.

## Ruta de despliegue

### A) Producción (servidor `OPERACIONES-WEB`, `C:\apps\briefingREQ`)
- [ ] Respaldo de la BD y confirmación con REQ antes de crear objetos reales.
- [ ] Staging y SP reales creados por REQ (ver decisiones pendientes).
- [ ] Ajustar `000_login_briefing_app.sql` a los objetos reales (EXECUTE del SP real; SELECT/INSERT/DELETE en la staging
      real) y **rotar la contraseña** de `briefing_app`.
- [ ] `backend/.env.production` en el servidor: `APP_ENV=production`, `COOKIE_SECURE=true`, `JWT_SECRET` nuevo
      (`python -c "import secrets; print(secrets.token_urlsafe(64))"`), `FRONTEND_ORIGIN` real, nombres reales de staging/SP.
      Nunca copiar el `.env` de pruebas ni subirlo a git.
- [ ] Vaciar los datos de prueba (`006_limpiar_prueba.sql`) y decidir si se borran los objetos `Briefing_Prueba_*`.
- [ ] `git pull`; `pip install -r requirements.txt`; `npm run install:all`; `npm run build`.
- [ ] Servicio con NSSM: `uvicorn app.main:app --host 127.0.0.1 --port 8001`, **un solo worker**, reinicio automático,
      logs a archivo con rotación.
- [ ] Prueba de humo: `/api/health` → login → vista previa → carga → SP → historial, más un fallo del SP y su reintento.
- [ ] Crear los usuarios de la app: `python -m scripts.create_user <usuario>`. Borrar el usuario `prueba`.

### B) Dominio web
- [ ] Elegir el nombre (p. ej. `briefing.<dominio-corporativo>`) y pedir a TI el registro DNS hacia el servidor.
- [ ] Proxy inverso (IIS con URL Rewrite + ARR) hacia `127.0.0.1:8001`; exponer solo el 443.
- [ ] Certificado TLS (PKI interna o de la empresa). Redirigir 80 → 443 y activar HSTS.
- [ ] Ajustar `FRONTEND_ORIGIN` al dominio final y mantener `COOKIE_SECURE=true`.
- [ ] Subir los límites del proxy: tamaño (`MAX_UPLOAD_MB`; el Excel real pesa ~4 MB) y espera (duración del SP × agencias).
- [ ] Restringir el acceso por IP o VPN si solo Cobranza/agencias deben entrar.

### C) Puesta en marcha
- [ ] Piloto con una sola agencia en una ventana acordada; revisar el resultado en `Tbl_Rebaja_Retiro_Equipos`.
- [ ] Monitoreo: tarea programada contra `/api/health`; alerta si `AppCargas` tiene `ERROR` o cargas `EN_PROCESO`
      demasiado tiempo; revisar logs las primeras 24 h; respaldo de las tablas `App*`.
- [ ] Plan de reversa: parar el servicio y reglas claras para restaurar staging/destino.

## Después de salir
- [ ] Bloqueo de «una carga a la vez» en la BD (`sp_getapplock`) en vez de `threading.Lock`.
- [ ] Carga asíncrona con estado en BD y polling si el SP tarda (evita timeouts del proxy).
- [ ] Política de contraseñas y expiración de usuarios.
- [ ] Quitar la columna `AppUsuarios.Agencia` (sin uso desde el 2026-10-16) o reutilizarla si se restringe por agencia.

### Flujo de trabajo (git)
- [ ] Ramas + Pull Requests (la protección de `main` queda para más adelante).
- [ ] CI con GitHub Actions: lint, tests y build.
- [ ] Tags de versión (`v0.1.0`) y `CHANGELOG`.
- [ ] Dependabot y escaneo de secretos (`gitleaks`).
