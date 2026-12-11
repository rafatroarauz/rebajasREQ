# Ecosistema Asignación + rebajasREQ

Documento de contexto de los dos proyectos que conectan **Cobranza** con la app de **Retiro de Equipos**.
Se mantiene actualizado junto con los README de cada proyecto.

| Proyecto | Carpeta | Documentación |
|---|---|---|
| Asignación | `Front_Asig_REQ/` | `Front_Asig_REQ/README.md` |
| rebajasREQ | `rebajasREQ/` | `rebajasREQ/README.md` |

Ambos usan el mismo stack (FastAPI + pyodbc + SQL Server, React + Vite + Tailwind + shadcn) y el mismo patrón de login.
**Todo el intercambio de archivos es en Excel (`.xlsx`)**; no hay CSV en ningún punto.

## Contexto y problema

Por seguridad, la base de datos del servidor de **Cobranza** está aislada y **no puede comunicarse directamente** con el
servidor que aloja la aplicación de **Retiro de Equipos**. Esta última es una aplicación externa, ajena a estos dos
proyectos; solo se le toca su base de datos desde rebajasREQ.

Al no haber canal directo, la información viaja de forma manual: un usuario de Cobranza extrae un Excel, lo comparte con
las agencias, y las agencias devuelven un Excel con las actualizaciones. Asignación cubre el viaje de ida y rebajasREQ el de
vuelta.

> **Terminología**: en Asignación, **«Bajas»** es un insumo propio (viene de una BD externa y alimenta la asignación
> mensual). En rebajasREQ se habla de **«rebajas»**: las actualizaciones que las agencias envían. No son lo mismo.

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

## Aplicación rebajasREQ

**Objetivo**: aplicar rebajas y actualizaciones (p. ej. un cliente ya pagó y hay que cancelar el retiro de su equipo).
A las agencias se les envía un Excel con estas actualizaciones; ellas lo suben en formato **`.xlsx`** a rebajasREQ, y la
app actualiza directamente la base de datos de **Retiro de Equipos**.

- La agencia sale de la **columna `AGENCIA` del propio Excel** (obligatoria en todas las filas; un archivo puede traer
  varias). Los usuarios ya no están ligados a una agencia: cualquiera puede cargar cualquier agencia y el historial es
  común (decisión del 2026-10-16; `dbo.AppUsuarios.Agencia` quedó sin uso).
- Los usuarios los gestiona solo el usuario `admin`, desde la pantalla **Usuarios**: crear, cambiar la clave,
  desactivar y reactivar; no se borran (decisión del 2026-12-03). El `admin` se crea una vez con
  `scripts.create_user admin` en el servidor.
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
                                      Agencia sube el .xlsx en rebajasREQ (la agencia va en el Excel)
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
4. La agencia inicia sesión en **rebajasREQ** y sube el `.xlsx`; revisa los avisos y confirma.
5. rebajasREQ reemplaza en staging las filas de las agencias del Excel y ejecuta el SP por cada una.
6. El SP actualiza la base de **Retiro de Equipos**; el resultado queda en la bitácora y, si falla, se reintenta.

## Repositorio y despliegue de rebajasREQ

- Repo propio de `rebajasREQ/` (solo rebajasREQ): https://github.com/rafatroarauz/rebajasREQ.git, rama `main`. El git de
  `Documents\Claro` es aparte y no se sube. En este repo el email de commit es el noreply de GitHub (GitHub bloquea
  pushes que expongan el correo real).
- Destino: servidor **Windows Server** que aloja REQ, en carpeta propia (`C:\apps\rebajasREQ`). No se toca código ni
  infraestructura de REQ. El `.env` vive solo en el servidor (nunca en git).
- Pruebas contra la BD de REQ sobre objetos ficticios con nombres propios (`RebajasREQ_Prueba_*`), con un login propio de
  mínimo privilegio (`rebajasreq_app`), no con `sa`. No ejecutar `sql/pruebas/003_prueba_local.sql` tal cual en esa BD (hace
  `DROP TABLE`). Los scripts 001/002/004 crean `AppUsuarios`/`AppCargas` en la BD: confirmar antes de correrlos.
- Git desde el servidor: el puerto 22 hacia GitHub está bloqueado, así que el remoto `origin` es **HTTPS** y el push
  usa el Git Credential Manager de Windows (login de GitHub o token personal). El repo es privado.

## Estado de la prueba en el servidor de REQ (2026-10-16)

> **Cambio de nombre (2026-11-26)**: la app pasó de **Briefing** a **rebajasREQ**. En el servidor se renombró el
> 2026-12-03 (paso R de `guia_servidor.md`): servicio, carpeta, IIS, win-acme, login, objetos de prueba y dominio
> usan ya los nombres nuevos. Los restos (`briefingreq` en DuckDNS y `C:\briefREQ`) se borraron el mismo día (R.10).

Montada en `OPERACIONES-WEB` (Windows Server 2019; SQL Server 2022, 16.0.1000.6, instancia por defecto; BD
`Asignacion_Retiro_eq`). **Nada de REQ se modificó**: solo se crearon objetos nuevos.

**App** (desde el 2026-10-20; nombres nuevos desde el 2026-12-03): servicio de Windows `rebajasREQ` (NSSM, cuenta
`LocalService`, un worker, `127.0.0.1:8001`) desde `C:\apps\rebajasREQ`, con Python 3.13.14 en `C:\Python313` y
`backend\.env.production` **en modo prueba** (APP_ENV=production, `COOKIE_SECURE=true`,
`FRONTEND_ORIGIN=https://rebajasreq.duckdns.org`, login `rebajasreq_app`, pero staging y SP `RebajasREQ_Prueba_*`).
Detrás del sitio de IIS `rebajasreq` y la granja de ARR `rebajasreq`, en **`https://rebajasreq.duckdns.org`**, con
certificado de Let's Encrypt validado por DNS con DuckDNS y renovación programada propia (`win-acme-rebajasreq`,
cuenta ACME sin correo). Detalle en los pasos 5.2 y R de `guia_servidor.md`. La prueba anterior, que corría con
`npm start` desde `C:\briefREQ\briefingREQ-main`, está parada y ya no arranca, porque el instalador de Python dañó el
Python del perfil de `OPCWEB`; se borró el 2026-12-03 (R.10). Su `backend/.env` (solo en el servidor, fuera de git) era, con los
nombres de entonces:
`DB_SERVER=OPERACIONES-WEB`, `DB_NAME=Asignacion_Retiro_eq`, `DB_USER=briefing_app`, `STAGING_TABLA=dbo.Briefing_Prueba_Staging`,
`SP_RETIRO=dbo.sp_Briefing_Prueba`, `STAGING_COLUMNA_AGENCIA=AGENCIA`, `SP_RETIRO_PARAM_AGENCIA=@Agencia`,
`APP_ENV=development`, `COOKIE_SECURE=false`, `FRONTEND_ORIGIN=http://localhost:8001`. Usuario de la app: `prueba`.

**Scripts SQL** (los ejecuta un admin en SSMS; la app nunca crea objetos):

| Script | Qué hace |
|---|---|
| `000_login_rebajasreq_app.sql` | Login/usuario `rebajasreq_app` con permisos mínimos. Se corre antes y **otra vez después** de crear los objetos (los GRANT se saltan lo que aún no existe). En el repo la clave es el placeholder `CAMBIA_ESTA_CLAVE`: se cambia al ejecutarlo, nunca se commitea. |
| `010_renombrar_a_rebajasreq.sql` | Una sola vez (paso R): renombra `Briefing_Prueba_*` a `RebajasREQ_Prueba_*` y borra `sp_Briefing_Prueba` y el login `briefing_app`. Con el servicio parado; después van el `005` y el `000`. Ejecutado el 2026-12-03. |
| `001`, `002`, `004` | `dbo.AppUsuarios`, `dbo.AppCargas` (bitácora) y su columna `Agencia`. |
| `pruebas/003_prueba_local.sql` | Solo bases locales (hace `DROP TABLE`). **No** correr en la BD de REQ. |
| `pruebas/005_prueba_remoto.sql` | `RebajasREQ_Prueba_Staging`, `RebajasREQ_Prueba_Destino`, `sp_RebajasREQ_Prueba`. Con guardas, re-ejecutable, sin `DROP`. |
| `pruebas/006_limpiar_prueba.sql` | Vacía staging, destino y el historial del usuario `prueba` (DELETE; para repetir la demo). |
| `pruebas/009_prueba_controlada.sql` | Prueba del SP real (paso 3.3 de `despliegue.md`): reaplica a SMART LEGAL las filas del último Excel que cargó REQ (subido antes a rebajasREQ en modo prueba; el script comprueba que el contenido coincida) y compara el destino y la asignación con un respaldo propio (`RebajasREQ_Prueba_Respaldo_*`); deben quedar iguales salvo lote, archivo y usuario. **Escribe en tablas de REQ** a través del SP real: solo en una ventana acordada, con respaldo de menos de 24 h (lo comprueba). Trae la reversa comentada. |
| `pruebas/011_ensayo_sin_guardar.sql` | **Ejecutado el 2026-12-04, OK.** Ensayo del SP real con el Excel de una agencia (COMSATESA) ya subido en modo prueba; compara con el destino de prueba y **siempre hace ROLLBACK**. Alternativa al `009` cuando REQ no tiene cargado ese mismo Excel. Bloquea tablas de REQ unos segundos: en ventana acordada y con respaldo de menos de 24 h. |
| `007_staging_real.sql` | **Ejecutado el 2026-12-04 (3.2).** `dbo.RebajasREQ_Staging_Rebaja`: copia de la staging de prueba, con índice por `AGENCIA`. |
| `008_sp_real.sql` | **Ejecutado el 2026-12-04 (3.2): SP creado, la app aún no lo usa (modo prueba).** `dbo.sp_RebajasREQ_Aplicar_Rebaja @Agencia, @Archivo, @Usuario`: en una transacción, `DELETE` de la agencia, `INSERT` en `Tbl_Rebaja_Retiro_Equipos` (un `LoteId` por carga) y `EXEC Usp_Aplicar_Rebaja` solo para esa agencia y ese lote. Requiere respaldo y el OK de REQ. |

**Permisos de `rebajasreq_app`**: `AppUsuarios` y `AppCargas` (SELECT/INSERT/UPDATE), `RebajasREQ_Prueba_Staging`
(SELECT/INSERT/DELETE) y EXECUTE en `sp_RebajasREQ_Prueba`; desde el 2026-12-04 (3.2), también
`RebajasREQ_Staging_Rebaja` (SELECT/INSERT/DELETE) y EXECUTE en `sp_RebajasREQ_Aplicar_Rebaja`. A `RebajasREQ_Prueba_Destino` no tiene acceso directo: lo escribe
el SP por encadenamiento de propiedad. No tiene permisos sobre ningún objeto de REQ.

**Destino real** (referencia, no se toca): `dbo.Tbl_Rebaja_Retiro_Equipos` — `Id` (identity), `CONTRATO`, `NUMERO_SERIE`,
`TIPO` (NOT NULL), `ESTADO_PRODUCTO`, `TIPO_MORA`, `APLICA` (bit, NOT NULL), `PAGO` (bit), `FECHA_PAGO` (date),
`Gestion_Agencia`, `AGENCIA` (NOT NULL), `OBS_FINAL`, `Fecha_Carga_UTC` y `LoteId` (con default), `ArchivoOrigen`,
`FilaNumero`, `CargadoPorUsuario`, `saldo` (float). Las tablas `RebajasREQ_Prueba_*` la imitan; el staging usa NVARCHAR
para los campos bit/fecha/float y el SP hace la conversión.

**Excel real de ejemplo** (`book1.xlsx`, 50 449 filas, una sola agencia `SMART LEGAL`, 3.9 MB): columnas `IDPERIODO`,
`CANAL`, `CONTRATO`, `NUMERO_SERIE`, `TIPO`, `ESTADO_PRODUCTO`, `TIPO_MORA`, `SALDO`, `APLICA` (1/0), `PAGO` (1 o vacío),
`FECHA_PAGO`, `Abono`, `Gestion_Agencia`, `AGENCIA`, `OBS_FINAL`. Se subió completo (50 449 filas, estado OK en
`AppCargas`, con la agencia leída del Excel). La conversión de tipos hacia Destino se verificó con un archivo de 3 filas
(`SI`/`NO` → bit, texto → fecha/float, `FilaNumero`, `LoteId`) y, el 2026-10-19, con la carga grande: el SP tardó
714 ms, llegaron las 50 449 filas a Destino y ningún valor quedó sin convertir (detalle en `preguntas_req.md`).

**Hallazgos en el servidor** (2026-10-19, solo lectura; detalle en `preguntas_req.md`):
- **REQ ya carga rebajas**: la app de Retiro de Equipos (.NET, conectada como `sa`) hace lo mismo que rebajasREQ (visto
  en Query Store):
  1. `DELETE ... WHERE AGENCIA = @agencia` en `Tbl_Rebaja_Retiro_Equipos`;
  2. `insert bulk` del Excel, con un `LoteId` por carga, `ArchivoOrigen` y `CargadoPorUsuario`;
  3. `EXEC dbo.Usp_Aplicar_Rebaja`, sin parámetros, que pasa `APLICA` a 0 y copia `saldo` hacia
     `Tbl_Asignacion_Retiro_Equipo`, cruzando por `NUMERO_SERIE`.

  La regla es «la última carga de una agencia reemplaza a la anterior». Por esa vía hay 235 387 filas de 6 agencias,
  del 2026-08-20 al 2026-10-17.
- **Convivencia** (decisión del responsable, 2026-10-19): REQ no se puede modificar mientras rebajasREQ esté en pruebas,
  así que las dos cargas conviven. En pruebas no chocan, porque rebajasREQ solo escribe en `RebajasREQ_Prueba_*`. En
  producción gana la última carga de cada agencia, así que cada agencia debe cargarse por una sola vía. Cuando rebajasREQ
  entre a producción se podrá cambiar REQ, por ejemplo para retirar su carga.
- **SP real propuesto**: copiar lo que hace REQ, en una transacción con `TRY/CATCH`:
  1. `DELETE` de `@Agencia`;
  2. `INSERT` desde la staging, con un `NEWID()` por ejecución como `LoteId`, archivo y usuario;
  3. `EXEC Usp_Aplicar_Rebaja @Agencia, @LoteId` (parámetros que REQ agregó el 2026-10-20; sin ellos aplica las
     rebajas guardadas de todas las agencias).

  Es idempotente. La app ya puede pasarle el archivo y el usuario (`SP_RETIRO_PARAM_ARCHIVO` y
  `SP_RETIRO_PARAM_USUARIO`, vacíos por defecto).
- `IDPERIODO`, `CANAL` y `Abono` son columnas de `Tbl_Asignacion_Retiro_Equipo`; la propuesta es que el SP real las descarte.
- **Infraestructura**:
  - servidor en `WORKGROUP`;
  - IIS con un solo sitio (`Default Web Site`, de REQ, con host `pickupec.duckdns.org`), URL Rewrite y ARR con el
    proxy ya activo;
  - certificado de Let's Encrypt emitido con win-acme, **sin renovación programada** (vence el 2027-01-12);
  - el firewall solo abre 80 y 443.
  rebajasREQ está en un sitio propio de IIS, con el dominio `rebajasreq.duckdns.org`. Al principio se pensó en
  `briefing.pickupec.duckdns.org`, pero `pickupec` es de otra cuenta de DuckDNS; del 2026-10-20 al 2026-12-03 (en el
  servidor) fue `briefingreq.duckdns.org`.
  El puerto 80 solo responde desde América y España, así que el certificado se valida por DNS (DNS-01) y no por HTTP.
  Hosting (2026-10-19): en este mismo servidor, montado ya en modo prueba (contra `RebajasREQ_Prueba_*`); no en
  Vercel, que no llegaría a la BD (1433 cerrado) ni conserva el estado en memoria de la app.
- **Riesgo de la BD**: último respaldo completo del 2026-07-28. Modelo FULL sin respaldos de log: el log ocupa 14,7 GB.
- El uvicorn de la prueba se lanzó a mano con `--host 0.0.0.0`; se paró el 2026-10-20 al instalar el servicio (que
  escucha solo en `127.0.0.1`). El 8001 no está abierto en el firewall.
- El servidor está detrás de NAT (`192.168.10.3` → `190.56.16.75`) y no llega a su propia IP pública: las pruebas con
  el nombre público se hacen desde fuera.
- **Cómo se consulta el servidor** (desde el 2026-10-19): el proyecto se termina desde el repo local y Claude no
  trabaja en el servidor. Claude entrega queries de solo lectura; el responsable las corre como `sa` en SSMS y pega el
  resultado en el chat. La cuenta de Windows `OPERACIONES-WEB\OPCWEB` no tiene login en SQL, y `rebajasreq_app` solo lee
  `AppCargas`, `AppUsuarios` y la staging de prueba.

**Decisiones tomadas** (2026-10-16, pedidas por el responsable):
- La agencia sale de la columna `AGENCIA` del Excel, no del usuario; un archivo puede traer varias; cualquier usuario
  carga cualquier agencia y el historial es común. `AppUsuarios.Agencia` quedó sin uso.
- Se carga todo tal cual viene el Excel, incluidas `IDPERIODO`, `CANAL` y `Abono`.
- (2026-10-19) No se modifica REQ mientras rebajasREQ esté en pruebas: su carga de rebajas y rebajasREQ conviven.

- (2026-10-19) El proyecto se termina desde el repo local; las consultas a la BD del servidor las corre el responsable.
- (2026-10-19) Preguntas de `preguntas_req.md`: se adoptan las recomendaciones, **siempre que no afecten a REQ** (no se
  modifica su código, sus objetos, su configuración de IIS/ARR ni el mantenimiento de su BD):
  - piloto con SMART LEGAL y una sola vía por agencia;
  - SP real `008` y staging real `007` (objetos nuevos; `Usp_Aplicar_Rebaja` se llama sin cambios);
  - el SP descarta `IDPERIODO`/`CANAL`/`Abono`, usa un `LoteId` por carga y guarda los datos tal cual, como REQ;
  - cualquier usuario de la app carga cualquier agencia (sin cambios de código);
  - dominio `rebajasreq.duckdns.org` (2026-11-26; antes `briefing.pickupec.duckdns.org` y `briefingreq.duckdns.org`), Let's Encrypt con win-acme solo para rebajasREQ, sitio nuevo de IIS con granja de
    ARR propia (el timeout global de ARR no se toca) y acceso público con el límite de login.

  Las mejoras a `Usp_Aplicar_Rebaja`, agregar columnas al destino y renovar el certificado de REQ quedan fuera.

**Avance y pendientes** (2026-10-20): ~70 % del plan hecho. El código está terminado y los scripts SQL reales están
escritos, pero sin ejecutar. Lo que falta, en orden y con quién lo hace, está en el plan de
[despliegue.md](despliegue.md) (etapas 1 a 6); las decisiones, en [preguntas_req.md](preguntas_req.md).
La etapa 1 (desde local) está hecha: [resumen_req.md](resumen_req.md) para REQ y [guia_servidor.md](guia_servidor.md)
con los comandos del servidor. Hosting (2026-10-20): en modo prueba está terminado (etapa 4 y pasos 5.0 a 5.3).
rebajasREQ responde en `https://rebajasreq.duckdns.org` y la carga de prueba dio OK. Sigue pendiente pasarle el resumen a REQ, acordar la ventana y hacer
el respaldo completo de la BD (paso 3.1 de la guía).

**Fuera de git (por diseño)**: `backend/.env`, la copia local del `000` con la clave real, los Excel de prueba
(`*.xlsx`) y `.claude/` (reporte regenerado por la herramienta de Claude Code).

## Despliegue y mejoras

Ruta de despliegue y lista de mejoras pendientes: [despliegue.md](despliegue.md).
