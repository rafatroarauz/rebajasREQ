# Preguntas abiertas para salir a producción (Briefing)

Decisiones que bloquean el paso a producción (fase 3 de [despliegue.md](despliegue.md)). Cada pregunta trae su contexto
y una recomendación. Los datos medidos en `OPERACIONES-WEB` están en la sección final.
Cuando llegue una respuesta, se anota en **Respuesta** y se pasa a `documentacion_proyectos.md` / `despliegue.md`.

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

**Recomendación:** que el SP sea idempotente: borra y vuelve a insertar las filas de esa agencia, o hace un `MERGE`
por `CONTRATO` + `NUMERO_SERIE`, dentro de una transacción.
**Respuesta:**

### 2. Staging real
¿Cuál es el nombre de la tabla, qué columnas y tipos tiene, y cómo se llama la columna de agencia? Briefing empareja las
columnas del Excel por nombre, y las `NOT NULL` sin valor por defecto pasan a ser obligatorias en el Excel.

**Recomendación:** una copia de `Briefing_Prueba_Staging`, con las columnas en NVARCHAR, dejando que el SP convierta los tipos.
**Respuesta:**

### 3. `IDPERIODO`, `CANAL` y `Abono`
Vienen en el Excel, pero no existen en `Tbl_Rebaja_Retiro_Equipos`. ¿Se agregan al destino o el SP los descarta?

**Recomendación:** si nadie los consulta en Retiro de Equipos, que el SP los descarte (pueden quedar en staging como historial).
**Respuesta:**

### 4. `LoteId`
Hoy se genera uno por fila (`NEWID()` por defecto). ¿El negocio espera un identificador por carga, para poder rastrear o
revertir una carga completa?

**Recomendación:** uno por carga, generado por el SP en cada ejecución (o el `Id` de `AppCargas` pasado como parámetro).
**Respuesta:**

### 5. Datos sucios y periodos mezclados
En el Excel real hay:
- `TIPO_MORA = #N/D`: 1 406 filas;
- `SALDO` vacío: 11 406 filas;
- 33 `IDPERIODO` distintos en un mismo archivo (de `202401` a `202609`).

Cifras confirmadas en staging el 2026-10-19. Hoy el SP de prueba deja `#N/D` tal cual y el `SALDO` vacío como `NULL`.
- ¿Los limpia el SP (por ejemplo `#N/D` → `NULL`) o la app debe rechazar el archivo o avisar?
- ¿Un archivo debe traer un solo periodo?

**Recomendación:** que el SP convierta `#N/D` y los vacíos en `NULL`. Que la app **avise** (sin bloquear) cuando
haya varios `IDPERIODO`, salvo que el negocio diga que deben rechazarse.
**Respuesta:**

### 6. Quién carga qué agencia
Desde el 16/10, la agencia sale de la columna `AGENCIA` del Excel: cualquier usuario puede cargar cualquier agencia y el
historial es común. ¿Quiénes van a usar Briefing: solo personal de Cobranza o cada agencia con su propio usuario?

**Recomendación:** si solo carga Cobranza, dejarlo así. Si entran las agencias, limitar cada usuario a sus agencias
(se puede reutilizar `AppUsuarios.Agencia`).
**Respuesta:**

## Para TI

### 7. Dominio
¿Qué nombre usamos (por ejemplo `briefing.<dominio-corporativo>`) y quién crea el registro DNS hacia `OPERACIONES-WEB`?
**Respuesta:**

### 8. Certificado TLS
¿Viene de la PKI interna o de un certificado de la empresa? ¿Quién lo renueva?
**Respuesta:**

### 9. Proxy inverso en `OPERACIONES-WEB`
¿Se puede instalar IIS con URL Rewrite y ARR hacia `127.0.0.1:8001`? Necesita:
- enviar `X-Forwarded-For`, porque el límite de intentos del login se cuenta por IP;
- aceptar archivos de hasta 25 MB;
- un timeout mayor que lo que tarda el SP multiplicado por el número de agencias (el de prueba tarda 714 ms con
  50 449 filas; con el real habrá que medirlo, pero el timeout por defecto del proxy debería bastar).

**Respuesta:**

### 10. Acceso
¿La app queda abierta en toda la red interna o se limita por IP o VPN? ¿Desde dónde entran los usuarios?
**Respuesta:**

## Datos obtenidos en `OPERACIONES-WEB` (2026-10-19, solo lectura)
Carga `AppCargas.Id = 1` (`Book1.xlsx`, una agencia). `AppCargas` y staging se leyeron con `briefing_app`; Destino lo
consultó un admin en SSMS (`briefing_app` no tiene acceso a Destino ni a objetos de REQ).
1. **SP de prueba**: 714 ms (`DuracionSpMs`); carga completa de 3,7 s; estado OK.
2. **Destino** (`Briefing_Prueba_Destino`): llegaron las 50 449 filas. `APLICA` 49 221 en 1 y 1 228 en 0; `PAGO` 1 101
   en 1 y el resto `NULL`; `FECHA_PAGO` 1 101 con fecha; `saldo` `NULL` en 11 406; `IDPERIODO` sin `NULL`; `Abono`
   `NULL` en 49 348 (solo viene con pago). Ningún valor de staging quedó sin convertir. `LoteId` es uno por fila (P4).
3. **Staging**: `TIPO_MORA = '#N/D'` 1 406, `SALDO` vacío 11 406, 33 `IDPERIODO` (202401–202609).
4. **Esquema de `Tbl_Rebaja_Retiro_Equipos`**: no se volvió a consultar; el documentado en `documentacion_proyectos.md`
   sigue siendo la referencia.
