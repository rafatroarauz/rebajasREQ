# Despliegue y mejoras pendientes de Briefing

Resultado de la auditoría técnica. Marca cada casilla al completarla. Contexto del ecosistema en
[documentacion_proyectos.md](documentacion_proyectos.md) y funcionamiento en [README.md](README.md).

## Ruta de despliegue

### A) Producción (servidor Windows de REQ, `C:\apps\briefingREQ`)
- [ ] Resolver antes los puntos «Antes de producción» de la sección de mejoras (tests, usuario SQL acotado, SP que filtre por agencia).
- [ ] Crear `backend/.env.production` en el servidor: `APP_ENV=production`, `COOKIE_SECURE=true`, `JWT_SECRET` nuevo
      (`python -c "import secrets; print(secrets.token_urlsafe(64))"`), `FRONTEND_ORIGIN` real. Nunca copiar el `.env` de pruebas ni subirlo a git.
- [ ] Respaldo de la BD de REQ y confirmación con su equipo antes de crear objetos.
- [ ] Ejecutar en la BD solo `001_usuarios.sql`, `002_bitacora_carga.sql` y `004_agencia.sql`. **Nunca `003_prueba_local.sql`** (hace `DROP TABLE`).
- [ ] `git clone` en `C:\apps\briefingREQ`; `python -m venv .venv`; `pip install -r requirements.txt`; `npm run install:all`; `npm run build`.
- [ ] Instalar ODBC Driver 18 y abrir el puerto hacia SQL Server (o usar `DB_CONNECTION_STRING`; certificado válido con `DB_TRUST_SERVER_CERTIFICATE=no`).
- [ ] Registrar el servicio con NSSM: `uvicorn app.main:app --host 127.0.0.1 --port 8001`, **un solo worker**, reinicio automático, logs a archivo con rotación.
- [ ] Prueba de humo con una staging ficticia (`Briefing_Prueba_*`): vista previa → carga → SP → historial, más un caso de fallo del SP y su reintento.
- [ ] Crear los usuarios de cada agencia: `python -m scripts.create_user <usuario> <agencia>`.

### B) Dominio web
- [ ] Elegir el nombre (p. ej. `briefing.<dominio-corporativo>`) y pedir a TI el registro DNS hacia el servidor.
- [ ] Proxy inverso (IIS con URL Rewrite + ARR, o nginx) hacia `127.0.0.1:8001`; exponer solo el 443.
- [ ] Certificado TLS (PKI interna o de la empresa; Let's Encrypt si el servidor es público). Redirigir 80 → 443 y activar HSTS.
- [ ] Ajustar `FRONTEND_ORIGIN` al dominio final y mantener `COOKIE_SECURE=true`.
- [ ] Subir los límites de tamaño y de espera del proxy según `MAX_UPLOAD_MB` y la duración del SP.
- [ ] Restringir el acceso por IP o VPN si solo las agencias deben entrar.

### C) Integración segura con la BD de REQ
- [ ] Login SQL dedicado y mínimo: `INSERT/DELETE` en staging, `EXEC` del SP, `SELECT/INSERT/UPDATE` en `AppUsuarios` y `AppCargas`. Sin `db_owner`.
- [ ] Revisar con REQ el SP: filtra por `@Agencia`, es idempotente y usa `TRY/CATCH` con `THROW`. Documentar el contrato.
- [ ] Piloto con una sola agencia en una ventana acordada.
- [ ] Monitoreo: alerta si `AppCargas` tiene `ERROR` o cargas `EN_PROCESO` demasiado tiempo; revisar logs las primeras 24 h; respaldo de las tablas `App*`.
- [ ] Plan de reversa: parar el servicio y reglas claras para restaurar staging.

## Mejoras pendientes

### Antes de producción
- [ ] Tests: `excel.analizar`, aislamiento por agencia (una agencia no ve ni pisa lo de otra) y fallo del SP con reintento.
- [ ] Usuario SQL de mínimos privilegios (ver C).
- [ ] Verificar que el SP filtre por `@Agencia` y sea idempotente (la staging es compartida entre agencias).
- [ ] Límite de intentos en el login (no se vio en el código revisado).

### Después de salir
- [ ] Bloqueo de «una carga a la vez» en la BD (`sp_getapplock` o `Estado='EN_PROCESO'`) en vez de `threading.Lock`, para no depender del worker único.
- [ ] Endpoint `/health`.
- [ ] Logs con rotación y alertas sobre `AppCargas`.
- [ ] Fijar versiones de `requirements.txt` y auditar dependencias.
- [ ] Política de contraseñas y expiración de usuarios.
- [ ] Separar `003_prueba_local.sql` de los scripts de producción (carpeta aparte).
- [ ] Carga asíncrona con estado en BD y polling si el SP tarda (como en Asignación), para evitar timeouts del proxy.

### Flujo de trabajo (git)
- [ ] Ramas + Pull Requests y protección de `main`.
- [ ] Commits pequeños y por tema.
- [ ] CI con GitHub Actions: lint, tests y build.
- [ ] Tags de versión (`v0.1.0`) y `CHANGELOG`.
- [ ] Dependabot y escaneo de secretos (`gitleaks`).
- [ ] Ordenar el repo padre `Documents\Claro` (repos independientes, sin anidar) e integrar la rama `enma` de Asignación con `rafa`.
