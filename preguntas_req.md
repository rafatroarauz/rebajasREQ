# Preguntas abiertas para salir a producción (Briefing)

Decisiones que bloquean el paso a producción (sección «Decisiones de negocio pendientes» de [despliegue.md](despliegue.md)).
Cada pregunta trae su contexto, una recomendación y, cuando se pudo, una **propuesta** sacada de lo que se vio en el
servidor (2026-10-19). Las propuestas **no son decisiones**: las confirma REQ o TI.
Cuando llegue una respuesta, se anota en **Respuesta** y se pasa a `documentacion_proyectos.md` / `despliegue.md`.
Los datos medidos están en las dos secciones finales.

## 0. Antes de todo: ya existe una carga de rebajas en REQ
En `Tbl_Rebaja_Retiro_Equipos` hay 235 387 filas de 6 agencias, del 2026-08-20 al 2026-10-17, con un `LoteId` por
carga, `ArchivoOrigen` del tipo `<AGENCIA>_Rebaja_Retiro_equipos_<YYYYMMDD>.xlsx` y `CargadoPorUsuario` (agencias y
personal de Cobranza). Ningún SP inserta en esa tabla: lo hace un programa externo (probablemente la app de REQ, que se
conecta como `sa`). Después, `dbo.Usp_Aplicar_Rebaja` aplica las rebajas a `Tbl_Asignacion_Retiro_Equipo`.
- ¿Briefing **reemplaza** esa carga o convive con ella? Si convive, ¿quién carga qué?
- ¿El destino final es `Tbl_Asignacion_Retiro_Equipo` (vía `Usp_Aplicar_Rebaja`) y no solo `Tbl_Rebaja_Retiro_Equipos`?

**Respuesta:**

## Para REQ y el negocio

### 1. SP real de producción
Hoy solo existe `sp_Briefing_Prueba`, que se usa para probar. Briefing ejecuta `EXEC <SP> @Agencia = ?` una vez por cada agencia del
Excel. Si el SP falla, el botón *Reintentar* lo vuelve a ejecutar para **todas** las agencias que haya en staging, no
solo para la que falló.
- ¿Quién lo escribe y para cuándo?
- ¿Procesa solo la agencia del parámetro?
- ¿Se puede ejecutar dos veces con los mismos datos sin duplicar ni romper nada (idempotente)?
- ¿Usa `TRY/CATCH` con `THROW`, para que un error llegue a la app?
- Duración del SP de prueba con 50 449 filas: **714 ms** (carga completa ~3,7 s). ¿Cuánto se espera del real?

Lo que hace hoy `dbo.Usp_Aplicar_Rebaja` (sin parámetros):
1. Pasa `APLICA` a 0 en `Tbl_Asignacion_Retiro_Equipo` cuando una rebaja trae `APLICA = 0` (nunca lo vuelve a 1).
2. Copia `saldo` de la rebaja a la asignación en todas las filas con `APLICA = 1`.

Observaciones (para REQ, no se toca):
- Cruza solo por `NUMERO_SERIE` y recorre **todas** las rebajas históricas en cada ejecución.
- Si la rebaja trae `saldo` vacío, deja el saldo de la asignación en `NULL`: en el Excel de SMART LEGAL pasa en 11 406 filas.
- Si una serie aparece en varias cargas, el saldo que gana es arbitrario.
- No usa `PAGO` ni `FECHA_PAGO`, ni transacción ni `TRY/CATCH`.

**Propuesta:** un SP propio de Briefing con `@Agencia`, `@LoteId`, `@Archivo` y `@Usuario`. En una transacción:
1. Borra las filas de ese `@LoteId`, para que el reintento no duplique.
2. Inserta en `Tbl_Rebaja_Retiro_Equipos` la staging de esa agencia, con la conversión de tipos de la prueba, un
   `LoteId` por carga y `ArchivoOrigen`/`CargadoPorUsuario`.
3. Ejecuta `Usp_Aplicar_Rebaja`.

Requiere un cambio chico en la app: generar el `LoteId` por carga, guardarlo en `AppCargas` y pasar archivo y usuario.

**Respuesta:**

### 2. Staging real
¿Cuál es el nombre de la tabla, qué columnas y tipos tiene, y cómo se llama la columna de agencia? Briefing empareja las
columnas del Excel por nombre, y las `NOT NULL` sin valor por defecto pasan a ser obligatorias en el Excel.

**Recomendación:** una copia de `Briefing_Prueba_Staging`, con las columnas en NVARCHAR, dejando que el SP convierta los tipos.
El esquema real del destino coincide con el documentado: `Fecha_Carga_UTC` es `datetime2(7)` (en la prueba, `(3)`).
**Respuesta:**

### 3. `IDPERIODO`, `CANAL` y `Abono`
Vienen en el Excel, pero no existen en `Tbl_Rebaja_Retiro_Equipos`. ¿Se agregan al destino o el SP los descarta?

**Propuesta:** que el SP los descarte. Son columnas de la asignación (`Tbl_Asignacion_Retiro_Equipo` ya las tiene), las
cargas actuales funcionan sin ellas y se recuperan cruzando por `CONTRATO` + `NUMERO_SERIE`.
**Respuesta:**

### 4. `LoteId`
¿El negocio espera un identificador por carga, para poder rastrear o revertir una carga completa?

**Propuesta:** uno por carga, porque es lo que ya hacen las cargas reales. SMART LEGAL tiene un solo `LoteId` para sus
50 449 filas. Solo las filas iniciales de RESUELVA (2026-08-20, sin archivo ni usuario) tienen uno por fila.
El SP de prueba genera uno por fila: el real no debe hacerlo.
**Respuesta:**

### 5. Datos sucios y periodos mezclados
En el Excel real hay:
- `TIPO_MORA = #N/D`: 1 406 filas;
- `SALDO` vacío: 11 406 filas;
- 33 `IDPERIODO` distintos en un mismo archivo (de `202401` a `202609`).

Cifras confirmadas en staging el 2026-10-19. Hoy el SP de prueba deja `#N/D` tal cual y el `SALDO` vacío como `NULL`.
- ¿Los limpia el SP (por ejemplo `#N/D` → `NULL`) o la app debe rechazar el archivo o avisar?
- ¿Un archivo debe traer un solo periodo?
- Ojo: con `Usp_Aplicar_Rebaja` tal como está, un `SALDO` vacío **borra** el saldo de la asignación (ver P1).

**Recomendación:** que el SP convierta `#N/D` y los vacíos en `NULL`. Que la app **avise** (sin bloquear) cuando
haya varios `IDPERIODO`, salvo que el negocio diga que deben rechazarse.
**Respuesta:**

### 6. Quién carga qué agencia
Desde el 16/10, la agencia sale de la columna `AGENCIA` del Excel: cualquier usuario puede cargar cualquier agencia y el
historial es común. ¿Quiénes van a usar Briefing: solo personal de Cobranza o cada agencia con su propio usuario?
Hoy, en la carga de REQ, cargan tanto las agencias (`CargadoPorUsuario` = nombre de la agencia) como Cobranza.

**Recomendación:** si solo carga Cobranza, dejarlo así. Si entran las agencias, limitar cada usuario a sus agencias
(se puede reutilizar `AppUsuarios.Agencia`).
**Respuesta:**

## Para TI

### 7. Dominio
¿Qué nombre usamos y quién crea el registro DNS hacia `OPERACIONES-WEB`?

**Propuesta:** `briefing.pickupec.duckdns.org`. REQ ya se publica en `pickupec.duckdns.org` y DuckDNS resuelve cualquier
subdominio: el nombre **ya apunta** a la IP pública del servidor, sin tocar DNS.
**Respuesta:**

### 8. Certificado TLS
¿Viene de la PKI interna o de un certificado de la empresa? ¿Quién lo renueva?

**Propuesta:** Let's Encrypt con win-acme, que ya está instalado (`C:\win-acme`). El servidor no está en un dominio
(`WORKGROUP`), así que no hay PKI interna. El puerto 80 está abierto, así que la validación HTTP-01 funciona.
Al pedirlo hay que dejar guardada la renovación y su tarea programada.
⚠️ El certificado de REQ (`pickupec.duckdns.org`, vence el **2027-01-12**) **no tiene renovación programada**: no hay
`*.renewal.json` ni tarea de win-acme. Avisar a quien administre REQ.
**Respuesta:**

### 9. Proxy inverso en `OPERACIONES-WEB`
Necesita:
- enviar `X-Forwarded-For`, porque el límite de intentos del login se cuenta por IP;
- aceptar archivos de hasta 25 MB;
- un timeout mayor que lo que tarda el SP multiplicado por el número de agencias (el de prueba tarda 714 ms con
  50 449 filas; con el real habrá que medirlo, pero el timeout por defecto del proxy debería bastar).

**Propuesta:** IIS ya corre con URL Rewrite y ARR instalados y el proxy de ARR ya está activo (`proxy enabled="true"`).
Briefing va en un **sitio nuevo** de IIS con bindings de host `briefing.pickupec.duckdns.org` en 80 y 443 (SNI) y una
regla de rewrite hacia `127.0.0.1:8001`. El `Default Web Site` de REQ (`*:80`, `*:443`, `pickupec.duckdns.org:443`)
no se toca.
**Respuesta:**

### 10. Acceso
¿La app queda abierta en toda la red interna o se limita por IP o VPN? ¿Desde dónde entran los usuarios?

Contexto: REQ está publicado en Internet. Con la propuesta de P7–P9, Briefing también queda en Internet. El firewall solo
abre 80 y 443; el 1433 (SQL) y el 8001 no tienen regla de entrada.
**Recomendación:** si las agencias entran desde fuera, dejarlo público con el límite de login. Si solo entra Cobranza,
restringir por IP en el sitio de IIS.
**Respuesta:**

## Datos de la prueba de Briefing (2026-10-19, solo lectura)
Carga `AppCargas.Id = 1` (`Book1.xlsx`, una agencia). `AppCargas` y staging se leyeron con `briefing_app`; Destino lo
consultó un admin en SSMS (`briefing_app` no tiene acceso a Destino ni a objetos de REQ).
1. **SP de prueba**: 714 ms (`DuracionSpMs`); carga completa de 3,7 s; estado OK.
2. **Destino** (`Briefing_Prueba_Destino`): llegaron las 50 449 filas. `APLICA` 49 221 en 1 y 1 228 en 0; `PAGO` 1 101
   en 1 y el resto `NULL`; `FECHA_PAGO` 1 101 con fecha; `saldo` `NULL` en 11 406; `IDPERIODO` sin `NULL`; `Abono`
   `NULL` en 49 348 (solo viene con pago). Ningún valor de staging quedó sin convertir. `LoteId` es uno por fila (P4).
3. **Staging**: `TIPO_MORA = '#N/D'` 1 406, `SALDO` vacío 11 406, 33 `IDPERIODO` (202401–202609).

## Datos del servidor y de REQ (2026-10-19, solo lectura, consultas de un admin como `sa`)
- **Destino real**: esquema igual al documentado; 235 387 filas, 102 164 `LoteId`, 6 agencias (ver P0 y P4).
- **Quién escribe**: solo `dbo.Usp_Aplicar_Rebaja` referencia `Tbl_Rebaja_Retiro_Equipos` (lee de ahí y escribe en
  `Tbl_Asignacion_Retiro_Equipo`). No hay jobs del Agent.
- **`IDPERIODO`/`CANAL`/`Abono`**: existen en `Tbl_Asignacion_Retiro_Equipo` y en tablas de insumos y respaldos.
- **Respaldos**: ⚠️ el último completo es del **2026-07-28**. La BD está en modelo **FULL** sin respaldos de log: el log
  ocupa 14,7 GB y los datos 3,3 GB.
- **`briefing_app`**: tiene exactamente los permisos documentados y ningún rol.
- **Conexiones**: todas locales. `sa` lo usan SSMS y un programa .NET (`Core Microsoft SqlClient Data Provider`).
- **Red e IIS**: servidor en `WORKGROUP`. IIS con un sitio (`Default Web Site`), URL Rewrite, ARR con el proxy activo
  y win-acme sin renovaciones. El firewall abre 80 y 443. Ver P7–P10.
