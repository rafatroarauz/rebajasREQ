# rebajasREQ

> Hasta el 2026-11-26 se llamó **Briefing** (`briefingREQ`). En el servidor se renombró el 2026-12-03 (paso R de
> [guia_servidor.md](guia_servidor.md)).

Las **agencias suben el Excel con sus rebajas actualizadas**; los datos caen en una tabla de staging de SQL Server, se
ejecuta un SP y este actualiza la base de **otra aplicación que usan las agencias**, para que tenga la información al día.
Complementa a [asigREQ](../Front_Asig_REQ) (mismo stack y mismo patrón de login).

## Flujo
1. Login con un usuario de la app (`dbo.AppUsuarios`); el usuario ya **no** está ligado a una agencia. El usuario
   `admin` ve además la pantalla **Usuarios** (ver «Usuarios»).
2. Subir `.xlsx` → **vista previa**: cómo se emparejan las columnas (por nombre, sin importar mayúsculas/acentos/espacios),
   agencias y filas por agencia, advertencias y primeras 20 filas. No escribe nada.
3. Confirmar → en una transacción se borran en staging **solo las filas de las agencias que trae el Excel** y se insertan
   las nuevas, tal cual vienen → por cada agencia `EXEC SP_RETIRO @Agencia = ...`. Queda en `dbo.AppCargas`
   (con la(s) agencia(s) del archivo).
4. Si el SP falla, los datos quedan en staging y se puede **reintentar**: el SP se ejecuta de nuevo solo para la agencia
   que falló y las que no llegaron a correr de esa carga, con su archivo original. Otras agencias de staging no se
   tocan (las reaplicaría y pisaría cargas hechas después por REQ). Lo pendiente vive en memoria (un solo worker): si
   el servicio se reinicia, hay que volver a subir el archivo.

## Reglas
- La agencia sale de la **columna `AGENCIA` del Excel** (`STAGING_COLUMNA_AGENCIA`): es obligatoria y ninguna fila puede
  dejarla vacía. Un archivo puede traer varias agencias. Cualquier usuario puede cargar cualquier agencia y el historial
  es común (decisión del 2026-10-16; antes la agencia la fijaba el usuario). `AppUsuarios.Agencia` ya no se usa.
- Una carga a la vez en todo el sistema (`409`): el SP escribe en la BD de otra app. Un solo worker de uvicorn.
- Columnas flexibles: las del Excel que no existen en staging se ignoran (con aviso); las de staging `NOT NULL` sin
  default que falten bloquean la carga; las opcionales ausentes quedan en `NULL`. Tipos y reglas de negocio viven en el SP.
- La staging necesita la columna de agencia y el SP recibe la agencia como parámetro (`SP_RETIRO_PARAM_AGENCIA`; vacío si
  no lo recibe). Opcionalmente recibe también el nombre del archivo y el usuario (`SP_RETIRO_PARAM_ARCHIVO`,
  `SP_RETIRO_PARAM_USUARIO`; vacíos por defecto), para llenar `ArchivoOrigen` y `CargadoPorUsuario`. En un reintento, el
  archivo es el de la carga que falló y el usuario es quien reintenta.

## Usuarios
- Solo el usuario llamado **`admin`** (sin importar mayúsculas) gestiona usuarios, desde la pantalla **Usuarios**: crear
  (nombre de 3 a 50 caracteres: letras sin tilde, números, punto o guiones; clave de 10 caracteres o más), cambiar la
  clave, desactivar y reactivar. El backend lo valida en cada petición (`/api/usuarios`, `require_admin`).
- Los usuarios **no se borran**: se desactivan (el historial los nombra y `rebajasreq_app` no tiene DELETE). El `admin`
  no se puede desactivar.
- Cada petición comprueba en la BD que el usuario siga activo: desactivarlo cierra su sesión al instante. Cambiar la
  clave no cierra la sesión abierta.
- El `admin` se crea una sola vez desde el servidor con `scripts.create_user admin`. El script sirve también para
  recuperar el acceso si se pierde la clave del `admin`.

## Formato del Excel
`.xlsx`, primera hoja, títulos en la fila 1. Obligatorias (contra el staging de prueba): `CONTRATO`, `NUMERO_SERIE`, `TIPO`,
`APLICA` y `AGENCIA` (en todas las filas). Opcionales: `IDPERIODO`, `CANAL`, `ESTADO_PRODUCTO`, `TIPO_MORA`, `SALDO`, `PAGO`,
`FECHA_PAGO`, `Abono`, `Gestion_Agencia`, `OBS_FINAL`. El estado de la prueba en el servidor de REQ, las decisiones y lo
pendiente están en [documentacion_proyectos.md](documentacion_proyectos.md).

## Puesta en marcha
```bash
cp backend/.env.example backend/.env      # BD, STAGING_TABLA, SP_RETIRO, JWT_SECRET
# en la base, en orden: backend/sql/001_usuarios.sql, 002_bitacora_carga.sql, 004_agencia.sql
# Los scripts de prueba viven aparte, en backend/sql/pruebas/ (NUNCA en producción):
#   003_prueba_local.sql: SOLO para una base local (hace DROP: recrea staging y un SP de ejemplo).
#   005_prueba_remoto.sql: staging, destino y SP de prueba en la BD de REQ (objetos RebajasREQ_Prueba_*, re-ejecutable).
#   006_limpiar_prueba.sql: vacía los datos de la prueba.
#   009_prueba_controlada.sql: prueba el SP real con una agencia y compara contra un respaldo (ESCRIBE en tablas de
#     REQ vía el SP; solo en una ventana acordada y con respaldo de la BD).
# Producción (borradores, a confirmar con REQ; solo con respaldo previo):
#   007_staging_real.sql: dbo.RebajasREQ_Staging_Rebaja (copia de la staging de prueba).
#   008_sp_real.sql: dbo.sp_RebajasREQ_Aplicar_Rebaja (DELETE de la agencia + INSERT en Tbl_Rebaja_Retiro_Equipos con un
#     LoteId por carga, archivo y usuario + EXEC Usp_Aplicar_Rebaja, todo en una transacción).
# 010_renombrar_a_rebajasreq.sql: una sola vez, paso R (renombra los objetos Briefing_* y borra el login briefing_app).
# Consultas de solo lectura para el servidor: backend/sql/consultas/ (revisión del piloto y monitoreo de AppCargas).
# 000_login_rebajasreq_app.sql crea el login de mínimo privilegio; se ejecuta antes y después de crear los objetos.
# Los scripts los ejecuta un admin; la app corre con el login de la 000.
cd backend && python -m venv .venv && .venv/Scripts/python -m pip install -r requirements.txt
.venv/Scripts/python -m scripts.create_user admin   # el resto de usuarios, desde la pantalla Usuarios
cd .. && npm run install:all
npm run dev:back     # :8001
npm run dev:front    # :5174
```
Producción: `npm run build && npm start`. FastAPI sirve el front en `127.0.0.1:8001` (solo local, detrás del proxy
HTTPS), con `ENV_FILE=.env.production` creado desde `backend/.env.production.example` y `APP_ENV=production`. En ese
modo no se publican `/docs` ni `/openapi.json`, y la app no arranca si `COOKIE_SECURE=false` o si `JWT_SECRET` es débil.
En el servidor corre como servicio de Windows: `scripts/servicio_nssm.ps1` lo instala con NSSM, con un solo worker en
`127.0.0.1:8001` y la cuenta `LocalService`. El log, con fecha en cada línea, va a `logs/rebajasreq.log` y NSSM lo rota a
los 10 MB; `scripts/limpiar_logs.ps1` borra los rotados viejos. Requisitos en la cabecera del script; el venv tiene
que usar un Python instalado para todos los usuarios. IIS: sitio propio con `deploy/iis/web.config` (granja de ARR
`rebajasreq`, 80 → 443, HSTS). Comandos paso a paso en [guia_servidor.md](guia_servidor.md).

- **Monitoreo**: `GET /api/health` es público y no devuelve datos. Responde 200 `{"ok": true}` si llega a la BD y 503 si no.
- **Login**: después de `LOGIN_MAX_INTENTOS` fallos (5) por usuario + IP en `LOGIN_BLOQUEO_MIN` minutos (15) responde
  `429` con `Retry-After`. El contador vive en memoria (un solo worker) y se reinicia al reiniciar el servicio. Detrás
  del proxy, uvicorn toma la IP real de `X-Forwarded-For` (confía en `127.0.0.1`); el proxy tiene que enviar ese header.

## Tests
```bash
cd backend && .venv/Scripts/python -m pip install -r requirements-dev.txt
.venv/Scripts/python -m pytest tests
```
No necesitan SQL Server ni `.env`: `tests/conftest.py` fija la configuración y reemplaza `app.repo` por un falso en
memoria. Cubren `excel.leer` y `excel.analizar`, la agencia tomada del Excel (filas sin agencia, varias agencias, SP por
agencia), el fallo del SP con su reintento, una carga a la vez, el límite de intentos del login, CSRF, `/api/health` y
que la documentación no se publique en producción.

`requirements.txt` fija las versiones exactas. Para actualizar una, se cambia, se corren los tests y se commitea.
`npm audit` del front reporta 7 vulnerabilidades altas (`braces`/`fast-glob`) dentro del CLI de `shadcn`. El front solo
importa su CSS, así que ese código no llega al navegador. El arreglo (`--force`) rompe compatibilidad: no se aplicó.

Despliegue y mejoras pendientes: [despliegue.md](despliegue.md).
