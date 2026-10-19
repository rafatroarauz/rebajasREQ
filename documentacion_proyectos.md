# Ecosistema Asignación + Briefing

Documento de contexto de los dos proyectos que conectan **Cobranza** con la app de **Retiro de Equipos**.
Se mantiene actualizado junto con los README de cada proyecto.

| Proyecto | Carpeta | Documentación |
|---|---|---|
| Asignación | `Front_Asig_REQ/` | `Front_Asig_REQ/README.md` |
| Briefing | `briefingREQ/` | `briefingREQ/README.md` |

Ambos usan el mismo stack (FastAPI + pyodbc + SQL Server, React + Vite + Tailwind + shadcn) y el mismo patrón de login.
**Todo el intercambio de archivos es en Excel (`.xlsx`)**; no hay CSV en ningún punto.

## Contexto y problema

Por seguridad, la base de datos del servidor de **Cobranza** está aislada y **no puede comunicarse directamente** con el
servidor que aloja la aplicación de **Retiro de Equipos**. Esta última es una aplicación externa, ajena a estos dos
proyectos; solo se le toca su base de datos desde Briefing.

Al no haber canal directo, la información viaja de forma manual: un usuario de Cobranza extrae un Excel, lo comparte con
las agencias, y las agencias devuelven un Excel con las actualizaciones. Asignación cubre el viaje de ida y Briefing el de
vuelta.

> **Terminología**: en Asignación, **«Bajas»** es un insumo propio (viene de una BD externa y alimenta la asignación
> mensual). En Briefing se habla de **«rebajas»**: las actualizaciones que las agencias envían. No son lo mismo.

## Aplicación Asignación

**Objetivo**: resolver la desconexión inicial. Permite a un agente de cobranza generar y extraer las asignaciones en un
Excel para compartirlas manualmente con las agencias.

- La **asignación** es la base mensual de equipos a retirar; se genera con el SP `SP_ASIGNACION` en SQL Server.
- Depende de 3 insumos: **Bajas**, **Cambio de tecnología** y **Mora**.
- Periodos con formato `YYYYMM`: periodo de la asignación = mes en curso; periodo de los insumos = mes anterior.

Flujo:
1. Extraer los insumos del periodo (a la vez) y validar que sean del mes correcto.
2. Generar la asignación (automática si Bajas y Mora están OK).
3. Equipos sin agencia: el usuario les asigna una agencia a mano.
4. Exportar a Excel (`Asignacion_YYYYMM.xlsx`); al exportar se completa el periodo. Ese archivo es el que se comparte con
   las agencias.

## Aplicación Briefing

**Objetivo**: aplicar rebajas y actualizaciones (p. ej. un cliente ya pagó y hay que cancelar el retiro de su equipo).
A las agencias se les envía un Excel con estas actualizaciones; ellas lo suben en formato **`.xlsx`** a Briefing, y la
app actualiza directamente la base de datos de **Retiro de Equipos**.

- La agencia sale de la **columna `AGENCIA` del propio Excel** (obligatoria en todas las filas; un archivo puede traer
  varias). Los usuarios ya no están ligados a una agencia: cualquiera puede cargar cualquier agencia y el historial es
  común (decisión del 2026-10-16; `dbo.AppUsuarios.Agencia` quedó sin uso).
- Al elegir el archivo se analiza (sin escribir nada): las columnas se emparejan por nombre (sin importar mayúsculas,
  acentos ni espacios) y se muestran errores, advertencias y las agencias del archivo.
- Al confirmar, en una transacción se borran **solo las filas de las agencias del Excel** en la tabla de staging
  (`STAGING_TABLA`) y se insertan las nuevas tal cual vienen; después se ejecuta el SP (`SP_RETIRO`, con la agencia como
  parámetro) una vez por agencia, que actualiza la BD de Retiro de Equipos.
- Cada carga queda en `dbo.AppCargas`. Si el SP falla, los datos quedan en staging y se puede **reintentar**: el SP se
  vuelve a ejecutar solo para las agencias de la carga que falló, con su archivo original. Las demás agencias de
  staging no se tocan, para no pisar cargas hechas después por REQ. Lo pendiente vive en memoria: si el servicio se
  reinicia, hay que volver a subir el archivo.
- Una carga a la vez en todo el sistema (`409`) y un solo worker de uvicorn.
- Tipos y reglas de negocio viven en el SP, no en la app.

## Flujo de operación

```
Cobranza (BD aislada)
   │ 1. Asignación extrae insumos y genera la asignación
   ▼
Asignación ──► Excel (.xlsx) ──► [entrega manual] ──► Agencias
                                                         │ 2. Cobranza envía a cada agencia el Excel
                                                         │    con las rebajas/actualizaciones
                                                         ▼
                                      Agencia sube el .xlsx en Briefing (la agencia va en el Excel)
                                                         │ 3. Vista previa → confirmar
                                                         ▼
                                      Staging (reemplaza solo las agencias del Excel)
                                                         │ 4. EXEC SP_RETIRO @Agencia (por agencia)
                                                         ▼
                                      BD de Retiro de Equipos actualizada
```

1. Cobranza (vía **Asignación**) extrae los insumos, genera la asignación y la exporta a Excel.
2. El Excel se comparte manualmente con las agencias (único puente entre servidores).
3. Cuando hay rebajas o actualizaciones, se envía a cada agencia su Excel.
4. La agencia inicia sesión en **Briefing** y sube el `.xlsx`; revisa los avisos y confirma.
5. Briefing reemplaza en staging las filas de las agencias del Excel y ejecuta el SP por cada una.
6. El SP actualiza la base de **Retiro de Equipos**; el resultado queda en la bitácora y, si falla, se reintenta.

## Repositorio y despliegue de Briefing

- Repo propio de `briefingREQ/` (solo Briefing): https://github.com/rafatroarauz/briefingREQ.git, rama `main`. El git de
  `Documents\Claro` es aparte y no se sube. En este repo el email de commit es el noreply de GitHub (GitHub bloquea
  pushes que expongan el correo real).
- Destino: servidor **Windows Server** que aloja REQ, en carpeta propia (`C:\apps\briefingREQ`). No se toca código ni
  infraestructura de REQ. El `.env` vive solo en el servidor (nunca en git).
- Pruebas contra la BD de REQ sobre objetos ficticios con nombres propios (`Briefing_Prueba_*`), con un login propio de
  mínimo privilegio (`briefing_app`), no con `sa`. No ejecutar `sql/pruebas/003_prueba_local.sql` tal cual en esa BD (hace
  `DROP TABLE`). Los scripts 001/002/004 crean `AppUsuarios`/`AppCargas` en la BD: confirmar antes de correrlos.
- Git desde el servidor: el puerto 22 hacia GitHub está bloqueado, así que el remoto `origin` es **HTTPS** y el push
  usa el Git Credential Manager de Windows (login de GitHub o token personal). El repo es privado.

## Estado de la prueba en el servidor de REQ (2026-10-16)

Montada en `OPERACIONES-WEB` (Windows Server 2019; SQL Server 2022, 16.0.1000.6, instancia por defecto; BD
`Asignacion_Retiro_eq`). **Nada de REQ se modificó**: solo se crearon objetos nuevos.

**App**: corre con `npm start` en `:8001` (aún **no** es servicio). `backend/.env` (solo en el servidor, fuera de git):
`DB_SERVER=OPERACIONES-WEB`, `DB_NAME=Asignacion_Retiro_eq`, `DB_USER=briefing_app`, `STAGING_TABLA=dbo.Briefing_Prueba_Staging`,
`SP_RETIRO=dbo.sp_Briefing_Prueba`, `STAGING_COLUMNA_AGENCIA=AGENCIA`, `SP_RETIRO_PARAM_AGENCIA=@Agencia`,
`APP_ENV=development`, `COOKIE_SECURE=false`, `FRONTEND_ORIGIN=http://localhost:8001`. Usuario de la app: `prueba`.

**Scripts SQL** (los ejecuta un admin en SSMS; la app nunca crea objetos):

| Script | Qué hace |
|---|---|
| `000_login_briefing_app.sql` | Login/usuario `briefing_app` con permisos mínimos. Se corre antes y **otra vez después** de crear los objetos (los GRANT se saltan lo que aún no existe). En el repo la clave es el placeholder `CAMBIA_ESTA_CLAVE`: se cambia al ejecutarlo, nunca se commitea. |
| `001`, `002`, `004` | `dbo.AppUsuarios`, `dbo.AppCargas` (bitácora) y su columna `Agencia`. |
| `pruebas/003_prueba_local.sql` | Solo bases locales (hace `DROP TABLE`). **No** correr en la BD de REQ. |
| `pruebas/005_prueba_remoto.sql` | `Briefing_Prueba_Staging`, `Briefing_Prueba_Destino`, `sp_Briefing_Prueba`. Con guardas, re-ejecutable, sin `DROP`. |
| `pruebas/006_limpiar_prueba.sql` | Vacía staging, destino y el historial del usuario `prueba` (DELETE; para repetir la demo). |
| `pruebas/009_prueba_controlada.sql` | Prueba del SP real (fase 3.4): reaplica a SMART LEGAL las filas de `Book1.xlsx` (las mismas que cargó REQ el 17/10) y compara el destino y la asignación con un respaldo propio (`Briefing_Prueba_Respaldo_*`); deben quedar iguales salvo lote, archivo y usuario. **Escribe en tablas de REQ** a través del SP real: solo en una ventana acordada, con respaldo de menos de 24 h (lo comprueba). Trae la reversa comentada. |
| `007_staging_real.sql` | **Borrador, sin ejecutar.** `dbo.Briefing_Staging_Rebaja`: copia de la staging de prueba, con índice por `AGENCIA`. |
| `008_sp_real.sql` | **Borrador, sin ejecutar.** `dbo.sp_Briefing_Aplicar_Rebaja @Agencia, @Archivo, @Usuario`: en una transacción, `DELETE` de la agencia, `INSERT` en `Tbl_Rebaja_Retiro_Equipos` (un `LoteId` por carga) y `EXEC Usp_Aplicar_Rebaja`. Requiere respaldo y el OK de REQ. |

**Permisos de `briefing_app`**: `AppUsuarios` y `AppCargas` (SELECT/INSERT/UPDATE), `Briefing_Prueba_Staging`
(SELECT/INSERT/DELETE) y EXECUTE en `sp_Briefing_Prueba`. A `Briefing_Prueba_Destino` no tiene acceso directo: lo escribe
el SP por encadenamiento de propiedad. No tiene permisos sobre ningún objeto de REQ.

**Destino real** (referencia, no se toca): `dbo.Tbl_Rebaja_Retiro_Equipos` — `Id` (identity), `CONTRATO`, `NUMERO_SERIE`,
`TIPO` (NOT NULL), `ESTADO_PRODUCTO`, `TIPO_MORA`, `APLICA` (bit, NOT NULL), `PAGO` (bit), `FECHA_PAGO` (date),
`Gestion_Agencia`, `AGENCIA` (NOT NULL), `OBS_FINAL`, `Fecha_Carga_UTC` y `LoteId` (con default), `ArchivoOrigen`,
`FilaNumero`, `CargadoPorUsuario`, `saldo` (float). Las tablas `Briefing_Prueba_*` la imitan; el staging usa NVARCHAR
para los campos bit/fecha/float y el SP hace la conversión.

**Excel real de ejemplo** (`book1.xlsx`, 50 449 filas, una sola agencia `SMART LEGAL`, 3.9 MB): columnas `IDPERIODO`,
`CANAL`, `CONTRATO`, `NUMERO_SERIE`, `TIPO`, `ESTADO_PRODUCTO`, `TIPO_MORA`, `SALDO`, `APLICA` (1/0), `PAGO` (1 o vacío),
`FECHA_PAGO`, `Abono`, `Gestion_Agencia`, `AGENCIA`, `OBS_FINAL`. Se subió completo (50 449 filas, estado OK en
`AppCargas`, con la agencia leída del Excel). La conversión de tipos hacia Destino se verificó con un archivo de 3 filas
(`SI`/`NO` → bit, texto → fecha/float, `FilaNumero`, `LoteId`) y, el 2026-10-19, con la carga grande: el SP tardó
714 ms, llegaron las 50 449 filas a Destino y ningún valor quedó sin convertir (detalle en `preguntas_req.md`).

**Hallazgos en el servidor** (2026-10-19, solo lectura; detalle en `preguntas_req.md`):
- **REQ ya carga rebajas**: la app de Retiro de Equipos (.NET, conectada como `sa`) hace lo mismo que Briefing (visto
  en Query Store):
  1. `DELETE ... WHERE AGENCIA = @agencia` en `Tbl_Rebaja_Retiro_Equipos`;
  2. `insert bulk` del Excel, con un `LoteId` por carga, `ArchivoOrigen` y `CargadoPorUsuario`;
  3. `EXEC dbo.Usp_Aplicar_Rebaja`, sin parámetros, que pasa `APLICA` a 0 y copia `saldo` hacia
     `Tbl_Asignacion_Retiro_Equipo`, cruzando por `NUMERO_SERIE`.

  La regla es «la última carga de una agencia reemplaza a la anterior». Por esa vía hay 235 387 filas de 6 agencias,
  del 2026-08-20 al 2026-10-17.
- **Convivencia** (decisión del responsable, 2026-10-19): REQ no se puede modificar mientras Briefing esté en pruebas,
  así que las dos cargas conviven. En pruebas no chocan, porque Briefing solo escribe en `Briefing_Prueba_*`. En
  producción gana la última carga de cada agencia, así que cada agencia debe cargarse por una sola vía. Cuando Briefing
  entre a producción se podrá cambiar REQ, por ejemplo para retirar su carga.
- **SP real propuesto**: copiar lo que hace REQ, en una transacción con `TRY/CATCH`:
  1. `DELETE` de `@Agencia`;
  2. `INSERT` desde la staging, con un `NEWID()` por ejecución como `LoteId`, archivo y usuario;
  3. `EXEC Usp_Aplicar_Rebaja`.

  Es idempotente. La app ya puede pasarle el archivo y el usuario (`SP_RETIRO_PARAM_ARCHIVO` y
  `SP_RETIRO_PARAM_USUARIO`, vacíos por defecto).
- `IDPERIODO`, `CANAL` y `Abono` son columnas de `Tbl_Asignacion_Retiro_Equipo`; la propuesta es que el SP real las descarte.
- **Infraestructura**:
  - servidor en `WORKGROUP`;
  - IIS con un solo sitio (`Default Web Site`, de REQ, con host `pickupec.duckdns.org`), URL Rewrite y ARR con el
    proxy ya activo;
  - certificado de Let's Encrypt emitido con win-acme, **sin renovación programada** (vence el 2027-01-12);
  - el firewall solo abre 80 y 443.
  Propuesta para Briefing: `briefing.pickupec.duckdns.org` (ya resuelve) en un sitio propio de IIS.
- **Riesgo de la BD**: último respaldo completo del 2026-07-28. Modelo FULL sin respaldos de log: el log ocupa 14,7 GB.
- El uvicorn de la prueba se lanzó a mano con `--host 0.0.0.0`. El 8001 no está abierto en el firewall; al cerrar la
  prueba se vuelve a `npm start` (`127.0.0.1`).
- **Cómo se consulta el servidor**: la cuenta de Windows `OPERACIONES-WEB\OPCWEB` no tiene login en SQL. Con
  `briefing_app` (`sqlcmd`, clave del `.env`) solo se leen `AppCargas`, `AppUsuarios` y la staging de prueba. Lo demás
  lo corre el responsable como `sa` en SSMS y deja el resultado en un `.txt` en `C:\briefREQ` (fuera del repo). Solo
  consultas de lectura.

**Decisiones tomadas** (2026-10-16, pedidas por el responsable):
- La agencia sale de la columna `AGENCIA` del Excel, no del usuario; un archivo puede traer varias; cualquier usuario
  carga cualquier agencia y el historial es común. `AppUsuarios.Agencia` quedó sin uso.
- Se carga todo tal cual viene el Excel, incluidas `IDPERIODO`, `CANAL` y `Abono`.
- (2026-10-19) No se modifica REQ mientras Briefing esté en pruebas: su carga de rebajas y Briefing conviven.

**Avance y siguiente paso** (2026-10-19): ~40 % del plan hecho. El código está terminado y los scripts SQL reales están
escritos, pero sin ejecutar. El siguiente paso es un respaldo completo de la BD y el OK de REQ. Detalle en
«Avance» de `despliegue.md`.

**Pendiente / a decidir**
- `IDPERIODO`, `CANAL` y `Abono` no existen en `Tbl_Rebaja_Retiro_Equipos`: confirmar si se agregan al destino real o
  si el SP real los descarta. El SP real de producción aún no está definido (`sp_Briefing_Prueba` es solo de prueba).
- `LoteId` se genera por fila (default `NEWID()`) en la prueba; las cargas de REQ usan **uno por carga**, así que el SP
  real debe hacer lo mismo (un `NEWID()` por ejecución, sin cambios en la app).
- Qué agencias pasan a Briefing y cuándo se deja de usar la carga de REQ (pregunta 0 de `preguntas_req.md`).
- `TIPO_MORA` trae `#N/D` (1 406 filas) y `SALDO` va vacío en 11 406: REQ ya acepta ambos en todas sus agencias, y la
  propuesta es que el SP los guarde tal cual. El archivo mezcla 33 periodos (`IDPERIODO`), igual que la asignación,
  así que es lo normal y la app no lo valida.
- Timeouts con margen (~300 s) en `SP_TIMEOUT_SECONDS` y en el proxy: la versión anterior de `Usp_Aplicar_Rebaja`
  (hasta el 2026-10-09) tardaba ~117 s; la actual, ~2 s. Datos de la carga de REQ en `preguntas_req.md`.
- Convertir en **servicio** con `scripts/servicio_nssm.ps1` (ya escrito; NSSM, un solo worker, `127.0.0.1:8001`,
  cuenta `LocalService`). Antes hay que instalar NSSM y Python para todos los usuarios (hoy está en el perfil de
  `OPCWEB`), y crear `C:\apps\briefingREQ`, que aún no existe: la prueba corre desde `C:\briefREQ\briefingREQ-main`.
  Falta además HTTPS con `APP_ENV=production` y `COOKIE_SECURE=true`.
- Seguridad: ahora cualquier usuario puede escribir datos de cualquier agencia; evaluar si hace falta restringirlo.
- Pasar de `briefing_app` de prueba a permisos sobre el SP/staging reales (solo EXECUTE y SELECT/INSERT/DELETE, nada más)
  y rotar la contraseña del login al cerrar la prueba.
- `npm audit` reporta vulnerabilidades en dependencias del front sin revisar.

**Fuera de git (por diseño)**: `backend/.env`, la copia local del `000` con la clave real, los Excel de prueba
(`*.xlsx`) y `.claude/` (reporte regenerado por la herramienta de Claude Code).

## Despliegue y mejoras

Ruta de despliegue y lista de mejoras pendientes: [despliegue.md](despliegue.md).
