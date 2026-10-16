# briefingREQ

Las **agencias suben el Excel con sus rebajas actualizadas**; los datos caen en una tabla de staging de SQL Server, se
ejecuta un SP y este actualiza la base de **otra aplicación que usan las agencias**, para que tenga la información al día.
Complementa a [asigREQ](../Front_Asig_REQ) (mismo stack y mismo patrón de login).

## Flujo
1. Login: cada usuario pertenece a **una agencia** (`dbo.AppUsuarios.Agencia`). Sin agencia no puede cargar (403).
2. Subir `.xlsx` → **vista previa**: cómo se emparejan las columnas (por nombre, sin importar mayúsculas/acentos/espacios),
   advertencias y primeras 20 filas. No escribe nada.
3. Confirmar → en una transacción se borran **solo las filas de esa agencia** en staging y se insertan las nuevas →
   `EXEC SP_RETIRO @Agencia = ...`. Queda en `dbo.AppCargas` (con la agencia).
4. Si el SP falla, los datos quedan en staging y se puede **reintentar** (solo para esa agencia).

## Reglas
- La agencia la pone **el servidor** desde el usuario; una columna «Agencia» en el Excel se ignora. Una agencia no puede
  cargar ni ver lo de otra (historial incluido).
- Una carga a la vez en todo el sistema (`409`): el SP escribe en la BD de otra app. Un solo worker de uvicorn.
- Columnas flexibles: las del Excel que no existen en staging se ignoran; las de staging `NOT NULL` sin default que falten
  bloquean la carga; las opcionales ausentes quedan en `NULL`. Tipos y reglas de negocio viven en el SP.
- La staging necesita una columna de agencia (`STAGING_COLUMNA_AGENCIA`) y el SP recibe la agencia como parámetro
  (`SP_RETIRO_PARAM_AGENCIA`; vacío si no lo recibe).

## Puesta en marcha
```bash
cp backend/.env.example backend/.env      # BD, STAGING_TABLA, SP_RETIRO, JWT_SECRET
# en la base, en orden: backend/sql/001_usuarios.sql, 002_bitacora_carga.sql, 004_agencia.sql
# (003_prueba_local.sql es SOLO para una base de pruebas: recrea staging y un SP de ejemplo)
cd backend && python -m venv .venv && .venv/Scripts/python -m pip install -r requirements.txt
.venv/Scripts/python -m scripts.create_user <usuario> <agencia>
cd .. && npm run install:all
npm run dev:back     # :8001
npm run dev:front    # :5174
```
Producción: `npm run build && npm start` (FastAPI sirve el front en :8001), detrás de HTTPS, `APP_ENV=production`.
