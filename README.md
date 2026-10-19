# briefingREQ

Las **agencias suben el Excel con sus rebajas actualizadas**; los datos caen en una tabla de staging de SQL Server, se
ejecuta un SP y este actualiza la base de **otra aplicación que usan las agencias**, para que tenga la información al día.
Complementa a [asigREQ](../Front_Asig_REQ) (mismo stack y mismo patrón de login).

## Flujo
1. Login con un usuario de la app (`dbo.AppUsuarios`); el usuario ya **no** está ligado a una agencia.
2. Subir `.xlsx` → **vista previa**: cómo se emparejan las columnas (por nombre, sin importar mayúsculas/acentos/espacios),
   agencias y filas por agencia, advertencias y primeras 20 filas. No escribe nada.
3. Confirmar → en una transacción se borran en staging **solo las filas de las agencias que trae el Excel** y se insertan
   las nuevas, tal cual vienen → por cada agencia `EXEC SP_RETIRO @Agencia = ...`. Queda en `dbo.AppCargas`
   (con la(s) agencia(s) del archivo).
4. Si el SP falla, los datos quedan en staging y se puede **reintentar** (el SP se ejecuta de nuevo por cada agencia que
   haya en staging).

## Reglas
- La agencia sale de la **columna `AGENCIA` del Excel** (`STAGING_COLUMNA_AGENCIA`): es obligatoria y ninguna fila puede
  dejarla vacía. Un archivo puede traer varias agencias. Cualquier usuario puede cargar cualquier agencia y el historial
  es común (decisión del 2026-10-16; antes la agencia la fijaba el usuario). `AppUsuarios.Agencia` ya no se usa.
- Una carga a la vez en todo el sistema (`409`): el SP escribe en la BD de otra app. Un solo worker de uvicorn.
- Columnas flexibles: las del Excel que no existen en staging se ignoran (con aviso); las de staging `NOT NULL` sin
  default que falten bloquean la carga; las opcionales ausentes quedan en `NULL`. Tipos y reglas de negocio viven en el SP.
- La staging necesita la columna de agencia y el SP recibe la agencia como parámetro (`SP_RETIRO_PARAM_AGENCIA`; vacío si
  no lo recibe).

## Formato del Excel
`.xlsx`, primera hoja, títulos en la fila 1. Obligatorias (contra el staging de prueba): `CONTRATO`, `NUMERO_SERIE`, `TIPO`,
`APLICA` y `AGENCIA` (en todas las filas). Opcionales: `IDPERIODO`, `CANAL`, `ESTADO_PRODUCTO`, `TIPO_MORA`, `SALDO`, `PAGO`,
`FECHA_PAGO`, `Abono`, `Gestion_Agencia`, `OBS_FINAL`. El estado de la prueba en el servidor de REQ, las decisiones y lo
pendiente están en [documentacion_proyectos.md](documentacion_proyectos.md).

## Puesta en marcha
```bash
cp backend/.env.example backend/.env      # BD, STAGING_TABLA, SP_RETIRO, JWT_SECRET
# en la base, en orden: backend/sql/001_usuarios.sql, 002_bitacora_carga.sql, 004_agencia.sql
# (003_prueba_local.sql es SOLO para una base de pruebas: recrea staging y un SP de ejemplo)
# Prueba contra la BD de REQ (objetos Briefing_Prueba_*): 000_login_briefing_app.sql (login de mínimo privilegio, se
# ejecuta antes y después de crear los objetos), 005_prueba_remoto.sql (staging/destino/SP de prueba, re-ejecutable) y
# 006_limpiar_prueba.sql (vacía los datos de la prueba). Los ejecuta un admin; la app corre con el login de la 000.
cd backend && python -m venv .venv && .venv/Scripts/python -m pip install -r requirements.txt
.venv/Scripts/python -m scripts.create_user <usuario>
cd .. && npm run install:all
npm run dev:back     # :8001
npm run dev:front    # :5174
```
Producción: `npm run build && npm start` (FastAPI sirve el front en :8001), detrás de HTTPS, `APP_ENV=production`.

Despliegue y mejoras pendientes: [despliegue.md](despliegue.md).
