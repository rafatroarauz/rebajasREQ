# Preguntas abiertas para salir a producción (rebajasREQ)

Decisiones que bloquean el paso a producción (etapa 2 del plan de [despliegue.md](despliegue.md)).
Cada pregunta trae su contexto, una recomendación y, cuando se pudo, una **propuesta** sacada de lo que se vio en el
servidor (2026-10-19).

**Respondidas el 2026-10-19 por el responsable**: en todas se adopta la recomendación, **siempre que no afecte a REQ**
(no se modifica su código, sus objetos, su configuración de IIS/ARR ni el mantenimiento de su BD). Lo que tocaría REQ
queda como aviso o en «Después de salir» de `despliegue.md`. A REQ se le pasa `resumen_req.md` (paso 2.1). Las respuestas
están en **Respuesta** y resumidas en `documentacion_proyectos.md` / `despliegue.md`.
Los datos medidos están en las secciones finales.

## 0. REQ ya carga rebajas: rebajasREQ convive con esa carga
**Aclarado el 2026-10-19 (Query Store).** La app de Retiro de Equipos (REQ, en uso diario) ya tiene una carga de rebajas.
Por cada agencia hace:
1. `DELETE FROM Tbl_Rebaja_Retiro_Equipos WHERE AGENCIA = @agencia`, que borra todas las rebajas de esa agencia;
2. `insert bulk` del Excel (`SqlBulkCopy`, como `sa`), con un `LoteId` por carga, `ArchivoOrigen` y `CargadoPorUsuario`;
3. `EXEC Usp_Aplicar_Rebaja`, que aplica las rebajas a `Tbl_Asignacion_Retiro_Equipo`.

La regla es la misma que la de la staging de rebajasREQ: **la última carga de una agencia reemplaza a la anterior**.
Así se cargaron, entre el 20/08 y el 17/10, 235 387 filas de 6 agencias. Hubo cargas de SMART LEGAL el 16/10 y el
17/10; la del 17/10 trajo 50 449 filas, las mismas que `Book1.xlsx`.

**Situación:** REQ no se puede modificar mientras rebajasREQ esté en pruebas. Hasta que rebajasREQ entre a producción, las
dos cargas **conviven**:
- **En pruebas no hay conflicto**: rebajasREQ escribe solo en `RebajasREQ_Prueba_*`.
- **En producción, si siguen conviviendo**, ninguna duplica ni rompe datos (las dos reemplazan por agencia), pero
  **gana la última**: si una agencia se carga por REQ y por rebajasREQ, la carga anterior se pierde sin aviso. Regla
  propuesta: **cada agencia se carga por una sola vía** y nunca las dos a la vez.
- Con rebajasREQ en producción se podrá cambiar REQ: por ejemplo, retirar su pantalla de carga.

**Datos (2026-10-19):** hubo 15 cargas por REQ entre el 18/09 y el 17/10 (Query Store). La carga vigente de cada
agencia en `Tbl_Rebaja_Retiro_Equipos` es:

| Agencia | Última carga | Quién cargó | Filas |
|---|---|---|---|
| SMART LEGAL | 17/10 | usuario de la agencia | 50 449 |
| SICOSA | 09/10 | usuario personal (no de agencia) | 65 181 |
| COMSATESA | 09/10 | el mismo usuario personal | 6 991 |
| INVERCOBROSA | 17/09 | usuario de la agencia | 10 606 |
| EDATEL | 20/08, carga inicial sin archivo ni usuario | — | 70 000 |
| RESUELVA | 20/08, carga inicial sin archivo ni usuario | — | 32 160 |

EDATEL y RESUELVA no se volvieron a cargar, y la mitad de sus filas no cruza con la asignación actual (ver P3).

**Propuesta de piloto:** SMART LEGAL. Ya se probó con su Excel real (`Book1.xlsx`). Mientras dure el piloto, esa
agencia deja de cargarse por REQ.

**Pendiente:** ¿qué agencias pasan a rebajasREQ y cuándo se deja de usar la carga de REQ?
**Respuesta (2026-10-19):** piloto con SMART LEGAL y **una sola vía por agencia**: mientras dure el piloto, SMART
LEGAL no se carga por REQ (acuerdo operativo, sin tocar REQ). Las demás agencias pasan después del piloto. Retirar la
pantalla de carga de REQ queda fuera (afecta a REQ).

## Para REQ y el negocio

### 1. SP real de producción
Hoy solo existe `sp_RebajasREQ_Prueba`, que se usa para probar. rebajasREQ ejecuta `EXEC <SP> @Agencia = ?` una vez por cada agencia del
Excel. Si el SP falla, el botón *Reintentar* lo vuelve a ejecutar para la agencia que falló y las que no llegaron a correr
de esa carga, con su archivo original. Desde el 2026-10-19 ya no reprocesa toda la staging: con un SP que reemplaza la
agencia en el destino, eso pisaría cargas hechas después por REQ.
- ¿Quién lo escribe y para cuándo?
- ¿Procesa solo la agencia del parámetro?
- ¿Se puede ejecutar dos veces con los mismos datos sin duplicar ni romper nada (idempotente)?
- ¿Usa `TRY/CATCH` con `THROW`, para que un error llegue a la app?
- Duración del SP de prueba con 50 449 filas: **714 ms** (carga completa ~3,7 s). ¿Cuánto se espera del real?

**Datos (2026-10-19, Query Store):** hoy la carga de REQ tarda unos 8 s por agencia:
- el `DELETE` de la agencia, de 0,4 a 8 s (unos 2 s lo normal);
- el `insert bulk`, unos 4 s (51 lotes de ~78 ms);
- `Usp_Aplicar_Rebaja`, unos 2 s (0,4 s el `APLICA` y 1,6 s el `saldo`).

El SP real debería tardar parecido, porque el `INSERT` desde la staging reemplaza al `insert bulk`. Ninguna de las dos
tablas tiene triggers.

⚠️ Hasta el 09/10 a las 19:00 (UTC) corría otra versión de `Usp_Aplicar_Rebaja`: tardaba **~117 s** y además copiaba
`TIPO_MORA` y `ESTADO_PRODUCTO` a la asignación. REQ puede cambiarla sin aviso, así que el timeout del SP en la app
(`SP_TIMEOUT_SECONDS`) y el del proxy deben tener margen (~300 s). La lentitud se explica porque
`Tbl_Asignacion_Retiro_Equipo` **no tiene índice por `NUMERO_SERIE`**, que es la columna del cruce.

**Propuesta:** que el SP de rebajasREQ **copie lo que ya hace REQ** (P0), en una transacción y con `TRY/CATCH` + `THROW`:
1. `DELETE` de las filas de `@Agencia` en `Tbl_Rebaja_Retiro_Equipos`;
2. `INSERT` desde la staging de rebajasREQ, con la conversión de tipos de `sp_RebajasREQ_Prueba`, un `LoteId` (`NEWID()`)
   por ejecución, `ArchivoOrigen` y `CargadoPorUsuario`;
3. `EXEC dbo.Usp_Aplicar_Rebaja`.

Así es idempotente: el reintento vuelve a reemplazar la agencia. Para llenar `ArchivoOrigen` y `CargadoPorUsuario`, la
app le pasa el archivo y el usuario como parámetros: ya está hecho, con `SP_RETIRO_PARAM_ARCHIVO` y
`SP_RETIRO_PARAM_USUARIO`, vacíos por defecto (el SP de prueba no los recibe).

⚠️ **REQ cambió `Usp_Aplicar_Rebaja` el 2026-10-20** (definición revisada el 2026-12-04): recibe `@Agencia` y `@LoteId`
(opcionales; sin ellos recorre todas las agencias), cruza por agencia, contrato y serie, y un `saldo` vacío ya no borra
el de la asignación. Sigue sin devolver `APLICA` a 1. Lo de abajo describe la versión anterior.

Lo que hacía `dbo.Usp_Aplicar_Rebaja` al 2026-10-19 (sin parámetros; es de REQ, no se toca):
1. Pasa `APLICA` a 0 en `Tbl_Asignacion_Retiro_Equipo` cuando la rebaja trae `APLICA = 0`.
2. Copia `saldo` de la rebaja a la asignación en las filas con `APLICA = 1`. Esto se agregó el 2026-10-16 a las 20:10.

Definición revisada el 2026-10-19 (`sp_helptext`). Son solo esos dos `UPDATE`, con SQL estático y sin transacción ni
`TRY/CATCH` propios. Por eso el SP real (`008_sp_real.sql`) puede llamarlo dentro de su transacción y ejecutarlo
por encadenamiento de propiedad.

Confirmado en el código: el segundo `UPDATE` copia `rg.saldo` aunque venga vacío.

Observaciones para cuando se pueda cambiar REQ:
- Cruza solo por `NUMERO_SERIE` y recorre todas las rebajas en cada ejecución.
- Nunca devuelve `APLICA` a 1: si una agencia corrige su Excel, la asignación sigue en 0.
- Un `saldo` vacío deja el saldo de la asignación en `NULL` (en el Excel de SMART LEGAL son 11 406 filas).
- Si una serie aparece en varias filas, el saldo que gana es arbitrario. SICOSA tiene 601 series repetidas con saldos
  distintos; SMART LEGAL, 66; COMSATESA, 2.
- **3 695 series aparecen en más de una agencia.** Como no filtra por agencia, la rebaja de una agencia puede cambiar
  la asignación de otra.
- **Un `saldo` vacío pisa el saldo de la asignación.** El `UPDATE ... SET SALDO = rg.saldo` no filtra los vacíos y
  recorre todas las rebajas en cada ejecución, así que cualquier carga deja en `NULL` el saldo de las series que
  vienen sin saldo en alguna rebaja. EDATEL, RESUELVA e INVERCOBROSA lo traen vacío en el 100 % de sus filas.
  En la asignación hay 67 919 filas con `APLICA = 1` y `SALDO` en `NULL` (consulta del 2026-10-19). De ellas,
  **56 858 (84 %)** tienen una rebaja sin saldo para la misma serie.

  | Agencia de la rebaja | Series |
  |---|---|
  | COMSATESA | 1 621 |
  | EDATEL | 12 250 |
  | INVERCOBROSA | 9 752 |
  | RESUELVA | 9 892 |
  | SICOSA | 12 971 |
  | SMART LEGAL | 10 169 |

  Una serie puede contar en más de una agencia. Esto es coherente con que el `UPDATE` vacíe el saldo, pero **no lo
  demuestra**: como el Excel sale de la asignación, el saldo pudo venir vacío porque ya lo estaba. Para confirmarlo
  haría falta el saldo de antes del 2026-10-16 (un respaldo de la asignación).
- `Tbl_Asignacion_Retiro_Equipo` no tiene índice por `NUMERO_SERIE`.
- No usa `PAGO` ni `FECHA_PAGO`, ni transacción ni `TRY/CATCH`.

**Respuesta (2026-10-19):** se adopta la propuesta: el SP real es `008_sp_real.sql` (`dbo.sp_RebajasREQ_Aplicar_Rebaja`),
un objeto **nuevo** que copia el flujo de REQ y llama a `Usp_Aplicar_Rebaja` sin cambiarlo. Lo ejecuta un admin con
respaldo previo (paso 3.2). Las mejoras a `Usp_Aplicar_Rebaja` y el índice en `Tbl_Asignacion_Retiro_Equipo` quedan
fuera (afectan a REQ).

### 2. Staging real
¿Cuál es el nombre de la tabla, qué columnas y tipos tiene, y cómo se llama la columna de agencia? rebajasREQ empareja las
columnas del Excel por nombre, y las `NOT NULL` sin valor por defecto pasan a ser obligatorias en el Excel.

**Recomendación:** una copia de `RebajasREQ_Prueba_Staging`, con las columnas en NVARCHAR, dejando que el SP convierta los tipos.
El esquema real del destino coincide con el documentado: `Fecha_Carga_UTC` es `datetime2(7)` (en la prueba, `(3)`).

**Propuesta (con el esquema real, 2026-10-19):** la staging real es una **copia exacta de `RebajasREQ_Prueba_Staging`**.
Esa tabla ya está en NVARCHAR y con los largos del destino (verificado), así que un valor demasiado largo falla al
cargar la staging (error claro en la app) y no dentro del SP:

| Columna | Largo |
|---|---|
| `CONTRATO` | 50 |
| `NUMERO_SERIE` | 100 |
| `TIPO` | 200 |
| `ESTADO_PRODUCTO` | 200 |
| `TIPO_MORA` | 50 |
| `Gestion_Agencia` | 200 |
| `AGENCIA` | 100 |
| `OBS_FINAL` | 500 |

La collation es `Modern_Spanish_CI_AS` y la columna de agencia es `AGENCIA`. Las columnas bit, fecha y número también
van en NVARCHAR y las convierte el SP.
**Respuesta (2026-10-19):** se adopta: la staging real es `007_staging_real.sql` (`dbo.RebajasREQ_Staging_Rebaja`),
copia de `RebajasREQ_Prueba_Staging`. Objeto nuevo, no toca tablas de REQ.

### 3. `IDPERIODO`, `CANAL` y `Abono`
Vienen en el Excel, pero no existen en `Tbl_Rebaja_Retiro_Equipos`. ¿Se agregan al destino o el SP los descarta?

**Propuesta:** que el SP los descarte. Son columnas de la asignación (`Tbl_Asignacion_Retiro_Equipo` ya las tiene), la
carga de REQ funciona sin ellas y se recuperan cruzando por `CONTRATO` + `NUMERO_SERIE`. En la staging pueden quedar.

**Datos (2026-10-19):** la asignación tiene 205 427 filas y **los mismos 33 periodos que el Excel** (202401–202609):
el Excel es un extracto de ella. Rebajas que cruzan con la asignación por `CONTRATO` + `NUMERO_SERIE`:

| Agencia | Cruzan | De | % |
|---|---|---|---|
| COMSATESA | 6 991 | 6 991 | 100 |
| SICOSA | 65 163 | 65 181 | 99,97 |
| SMART LEGAL | 50 441 | 50 449 | 99,98 |
| INVERCOBROSA | 10 047 | 10 606 | 94,7 |
| RESUELVA | 16 033 | 32 160 | 49,9 |
| EDATEL | 31 489 | 70 000 | 45,0 |

En las agencias que cargan por REQ, descartarlas no pierde nada.
**Respuesta (2026-10-19):** el SP los descarta; quedan solo en la staging. Agregarlos a `Tbl_Rebaja_Retiro_Equipos`
queda fuera (afecta a REQ).

### 4. `LoteId`
¿El negocio espera un identificador por carga, para poder rastrear o revertir una carga completa?

**Propuesta:** uno por carga, como hace REQ. SMART LEGAL tiene un solo `LoteId` para sus 50 449 filas; solo las filas
iniciales de RESUELVA (2026-08-20, sin archivo ni usuario) tienen uno por fila. Lo genera el SP con un `NEWID()` por
ejecución, sin cambios en la app. El SP de prueba genera uno por fila; el real no debe hacerlo.
Confirmado el 2026-10-19: las 4 agencias que cargan por REQ tienen un solo `LoteId` cada una. Solo EDATEL (70 000) y
RESUELVA (32 160) tienen uno por fila, de la carga inicial del 20/08.
**Respuesta (2026-10-19):** uno por carga, como REQ: el SP genera un `NEWID()` por ejecución (ya está así en el `008`).

### 5. Datos sucios y periodos mezclados
En el Excel real hay:
- `TIPO_MORA = #N/D`: 1 406 filas;
- `SALDO` vacío: 11 406 filas;
- 33 `IDPERIODO` distintos en un mismo archivo (de `202401` a `202609`).

Cifras confirmadas en staging el 2026-10-19. Hoy el SP de prueba deja `#N/D` tal cual y el `SALDO` vacío como `NULL`.
- ¿Los limpia el SP (por ejemplo `#N/D` → `NULL`) o la app debe rechazar el archivo o avisar?
- ¿Un archivo debe traer un solo periodo?
- Ojo: con `Usp_Aplicar_Rebaja` tal como está, un `SALDO` vacío **borra** el saldo de la asignación (ver P1). Pasa
  igual con la carga de REQ.

**Datos (2026-10-19), lo que REQ ya acepta hoy en el destino:**

| Agencia | Filas | `TIPO_MORA = #N/D` | `saldo` vacío |
|---|---|---|---|
| COMSATESA | 6 991 | 120 | 1 693 |
| EDATEL | 70 000 | 12 028 | 70 000 |
| INVERCOBROSA | 10 606 | 1 338 | 10 606 |
| RESUELVA | 32 160 | 3 574 | 32 160 |
| SICOSA | 65 181 | 1 037 | 14 704 |
| SMART LEGAL | 50 449 | 1 404 | 11 406 |

Los periodos mezclados son lo normal: la asignación misma tiene 33 (ver P3).

**Recomendación (actualizada):**
- que el SP guarde los datos **tal cual, igual que REQ**, mientras las dos cargas convivan (`Usp_Aplicar_Rebaja` hoy
  no usa `TIPO_MORA`);
- que la app **no** avise por varios `IDPERIODO`.

Limpiar `#N/D` y no pisar el saldo con vacíos queda como mejora de `Usp_Aplicar_Rebaja` (ver P1).
**Respuesta (2026-10-19):** el SP guarda los datos tal cual, igual que REQ, y la app no avisa por varios `IDPERIODO`.
Limpiar `#N/D` o no pisar el saldo en `Usp_Aplicar_Rebaja` queda fuera (afecta a REQ).

### 6. Quién carga qué agencia
Desde el 16/10, la agencia sale de la columna `AGENCIA` del Excel: cualquier usuario puede cargar cualquier agencia y el
historial es común. ¿Quiénes van a usar rebajasREQ: solo personal de Cobranza o cada agencia con su propio usuario?
En la carga de REQ cargan tanto las agencias (`CargadoPorUsuario` = nombre de la agencia) como Cobranza.
Hoy (2026-10-19): SMART LEGAL e INVERCOBROSA cargan con su propio usuario; SICOSA y COMSATESA las carga un usuario
personal. El esquema `APP` (`APP.Usuario`, con `Rol` y `Agencia`) no es de REQ, sino de la app de gestiones del
compañero (ver `gestionesREQ.md`); esa app sí asocia cada usuario a una agencia. `dbo.Usuarios` y `CatalogoGestoresAgencia` parecen de los gestores de las agencias.

**Recomendación:** si solo carga Cobranza, dejarlo así. Si entran las agencias, limitar cada usuario a sus agencias,
igual que REQ (se puede reutilizar `AppUsuarios.Agencia`). Mientras convivan (P0), definir qué agencias se cargan por cada vía.
**Respuesta (2026-10-19):** se deja como está, sin cambios de código: cualquier usuario de la app carga cualquier
agencia. Los usuarios los crea el responsable. Si más adelante se da usuario a las agencias, antes se limita cada
usuario a sus agencias.

## Infraestructura (decide el responsable)

### 7. Dominio
¿Qué nombre usamos y quién crea el registro DNS hacia `OPERACIONES-WEB`?

**Propuesta:** `briefing.pickupec.duckdns.org`. REQ ya se publica en `pickupec.duckdns.org` y DuckDNS resuelve cualquier
subdominio: el nombre **ya apunta** a la IP pública del servidor, sin tocar DNS.
**Respuesta (2026-10-19):** `briefing.pickupec.duckdns.org`.
**Cambio (2026-10-20):** `briefingreq.duckdns.org` (desde el 2026-11-26, **`rebajasreq.duckdns.org`**), un dominio propio en la cuenta de DuckDNS del responsable,
apuntando a la misma IP. Para validar por DNS hay que publicar el TXT con el token de la cuenta dueña del dominio, y
`pickupec` es de otra cuenta.

### 8. Certificado TLS
¿Viene de la PKI interna o de un certificado de la empresa? ¿Quién lo renueva?

**Propuesta:** Let's Encrypt con win-acme, que ya está instalado (`C:\win-acme`). El servidor no está en un dominio
(`WORKGROUP`), así que no hay PKI interna. El puerto 80 está abierto, así que la validación HTTP-01 funciona.
Al pedirlo hay que dejar guardada la renovación y su tarea programada.
⚠️ El certificado de REQ (`pickupec.duckdns.org`, vence el **2027-01-12**) **no tiene renovación programada**: no hay
`*.renewal.json` ni tarea de win-acme. Avisar a quien administre REQ.
**Respuesta (2026-10-19):** Let's Encrypt con win-acme **solo para el host de rebajasREQ**, con la renovación y su tarea
programada. El certificado de REQ no se toca: solo se avisa de su vencimiento.
**Cambio (2026-10-20):** la validación HTTP-01 falló, porque el 80 solo responde desde América y España. El certificado
se emitió por **DNS-01** con DuckDNS (`scripts/duckdns_txt.ps1`); ver el paso 5.2 de `guia_servidor.md`.

### 9. Proxy inverso en `OPERACIONES-WEB`
Necesita:
- enviar `X-Forwarded-For`, porque el límite de intentos del login se cuenta por IP;
- aceptar archivos de hasta 25 MB;
- un timeout mayor que lo que tarda el SP multiplicado por el número de agencias (el de prueba tarda 714 ms con
  50 449 filas; con el real habrá que medirlo, pero el timeout por defecto del proxy debería bastar).

**Propuesta:** IIS ya corre con URL Rewrite y ARR instalados y el proxy de ARR ya está activo (`proxy enabled="true"`).
rebajasREQ va en un **sitio nuevo** de IIS con bindings de host `briefing.pickupec.duckdns.org` (desde el 2026-10-20, `briefingreq.duckdns.org`; desde el 2026-11-26, `rebajasreq.duckdns.org`) en 80 y 443 (SNI) y una
regla de rewrite hacia `127.0.0.1:8001`. El `Default Web Site` de REQ (`*:80`, `*:443`, `pickupec.duckdns.org:443`)
no se toca.
**Respuesta (2026-10-19):** sitio nuevo de IIS, como en la propuesta. Sin tocar nada de REQ:
- El límite de 25 MB va en el `web.config` **del sitio de rebajasREQ**.
- El timeout de ARR por defecto (120 s) es un ajuste de **todo el servidor**: cambiarlo afectaría a REQ, así que no se
  toca. rebajasREQ usa una **granja de ARR propia** (`rebajasreq`, servidor `127.0.0.1:8001`) con su propio timeout de
  300 s, y la regla del sitio apunta a esa granja. Al crear la granja, IIS ofrece crear una regla de rewrite global:
  **se rechaza** (afectaría a REQ).
- Plan B si no se usa granja: `SP_TIMEOUT_SECONDS` menor a 120 s en `.env.production` (el ejemplo trae 300).

### 10. Acceso
¿La app queda abierta en toda la red interna o se limita por IP o VPN? ¿Desde dónde entran los usuarios?

Contexto: REQ está publicado en Internet. Con la propuesta de P7–P9, rebajasREQ también queda en Internet. El firewall solo
abre 80 y 443; el 1433 (SQL) y el 8001 no tienen regla de entrada.
**Recomendación:** si las agencias entran desde fuera, dejarlo público con el límite de login. Si solo entra Cobranza,
restringir por IP en el sitio de IIS.
**Respuesta (2026-10-19):** público, como REQ, con el límite de intentos del login (el piloto es con una agencia,
que entra desde fuera). Se restringe por IP en el sitio de rebajasREQ si más adelante hace falta.

## Datos de la prueba de rebajasREQ (2026-10-19, solo lectura)
Carga `AppCargas.Id = 1` (`Book1.xlsx`, una agencia). `AppCargas` y staging se leyeron con `rebajasreq_app`; Destino lo
consultó un admin en SSMS (`rebajasreq_app` no tiene acceso a Destino ni a objetos de REQ).
1. **SP de prueba**: 714 ms (`DuracionSpMs`); carga completa de 3,7 s; estado OK.
2. **Destino** (`RebajasREQ_Prueba_Destino`): llegaron las 50 449 filas. `APLICA` 49 221 en 1 y 1 228 en 0; `PAGO` 1 101
   en 1 y el resto `NULL`; `FECHA_PAGO` 1 101 con fecha; `saldo` `NULL` en 11 406; `IDPERIODO` sin `NULL`; `Abono`
   `NULL` en 49 348 (solo viene con pago). Ningún valor de staging quedó sin convertir. `LoteId` es uno por fila (P4).
3. **Staging**: `TIPO_MORA = '#N/D'` 1 406, `SALDO` vacío 11 406, 33 `IDPERIODO` (202401–202609).

## Datos del servidor y de REQ (2026-10-19, solo lectura, consultas de un admin como `sa`)
- **Destino real**: esquema igual al documentado; 235 387 filas, 102 164 `LoteId`, 6 agencias (ver P0 y P4).
- **Carga de REQ** (Query Store, 16/10 15:10 y 17/10 15:16 UTC): `DELETE ... WHERE AGENCIA = @agencia`, luego 51 lotes
  de `insert bulk`, `Usp_Aplicar_Rebaja` y un `SELECT` de resumen por agencia y archivo. Query Store está activo en la BD.
- **Quién escribe**: ningún SP inserta en `Tbl_Rebaja_Retiro_Equipos`; solo `Usp_Aplicar_Rebaja` la referencia (lee de
  ahí y escribe en `Tbl_Asignacion_Retiro_Equipo`). No hay jobs del Agent.
- **`IDPERIODO`/`CANAL`/`Abono`**: existen en `Tbl_Asignacion_Retiro_Equipo` y en tablas de insumos y respaldos.
- **Respaldos**: ⚠️ el último completo es del **2026-07-28**. La BD está en modelo **FULL** sin respaldos de log: el log
  ocupa 14,7 GB y los datos 3,3 GB.
- **`rebajasreq_app`**: tiene exactamente los permisos documentados y ningún rol.
- **Conexiones**: todas locales. `sa` lo usan SSMS y la app de REQ (.NET, `Core Microsoft SqlClient Data Provider`).
- **Red e IIS**: servidor en `WORKGROUP`. IIS con un sitio (`Default Web Site`), URL Rewrite, ARR con el proxy activo
  y win-acme sin renovaciones. El firewall abre 80 y 443. Ver P7–P10.
