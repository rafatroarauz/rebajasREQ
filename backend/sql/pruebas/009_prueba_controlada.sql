-- Prueba controlada del SP REAL (fase 3.4). SOLO para pruebas; lo ejecuta un admin (sa) en SSMS, en una ventana
-- acordada con REQ y con la agencia del piloto (por defecto SMART LEGAL).
--
-- OJO: a diferencia de 005/006, ESTE SCRIPT ESCRIBE EN TABLAS DE REQ, a través de dbo.sp_RebajasREQ_Aplicar_Rebaja:
-- Tbl_Rebaja_Retiro_Equipos (la agencia) y Tbl_Asignacion_Retiro_Equipo (vía Usp_Aplicar_Rebaja).
--
-- Idea: la staging de prueba tiene las filas del ÚLTIMO Excel que REQ cargó para la agencia (subido antes a rebajasREQ
-- en modo prueba). Si el SP real reaplica esos datos, el destino y la asignación deben quedar IGUALES (salvo LoteId,
-- fecha, archivo y usuario). Cualquier otra diferencia es un error de conversión del SP: se corrige antes de producción.
-- Si REQ vuelve a cargar la agencia después, hay que subir ese Excel nuevo a rebajasREQ: si no, el paso 0 se detiene.
--
-- Pasos (un solo lote; se detiene con un mensaje si falla alguna comprobación, sin haber escrito nada):
-- Requisitos: 007/008 ejecutados y el 000 corrido después; la staging de prueba sin limpiar (006 la vacía).
--
--   0) Comprobaciones: respaldo completo de la BD de menos de 24 h, 007/008 creados, permisos de rebajasreq_app,
--      la agencia en la staging de prueba con las mismas filas (cantidad y contenido) que en el destino, respaldos
--      propios aún no creados.
--   1) Respaldo propio: las rebajas de la agencia y APLICA/SALDO de toda la asignación (tablas RebajasREQ_Prueba_Respaldo_*).
--   2) Copia la agencia de RebajasREQ_Prueba_Staging a la staging real.
--   3) Ejecuta el SP real COMO rebajasreq_app (EXECUTE AS), midiendo la duración.
--   4) Verificación: conteos, un solo LoteId, FilaNumero, y diferencias contra el respaldo (deben ser 0).
-- La reversa, si hiciera falta, está comentada al final.
-- Cuando todo esté OK y REQ lo confirme, un admin borra las tablas RebajasREQ_Prueba_Respaldo_* (a mano).

USE [Asignacion_Retiro_eq];
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;

DECLARE @Agencia NVARCHAR(100) = N'SMART LEGAL';
DECLARE @Archivo NVARCHAR(260) = N'rebajasREQ prueba controlada';  -- así se distingue de las cargas de REQ
DECLARE @Usuario NVARCHAR(256) = N'rebajasreq-prueba';

-- ---- 0) Comprobaciones ----
DECLARE @UltimoRespaldo DATETIME = (SELECT MAX(backup_finish_date) FROM msdb.dbo.backupset
                                    WHERE database_name = DB_NAME() AND type = 'D');
IF @UltimoRespaldo IS NULL OR @UltimoRespaldo < DATEADD(HOUR, -24, GETDATE())
BEGIN
    DECLARE @Ultimo NVARCHAR(30) = ISNULL(CONVERT(NVARCHAR(30), @UltimoRespaldo, 120), N'ninguno');
    RAISERROR('Detenido: no hay respaldo completo de la BD de las últimas 24 h (último: %s)', 16, 1, @Ultimo);
    RETURN;
END
IF OBJECT_ID(N'dbo.RebajasREQ_Staging_Rebaja', 'U') IS NULL OR OBJECT_ID(N'dbo.sp_RebajasREQ_Aplicar_Rebaja', 'P') IS NULL
BEGIN
    RAISERROR('Detenido: faltan 007_staging_real.sql / 008_sp_real.sql', 16, 1);
    RETURN;
END
EXECUTE AS USER = N'rebajasreq_app';
DECLARE @PuedeEjecutar INT = HAS_PERMS_BY_NAME(N'dbo.sp_RebajasREQ_Aplicar_Rebaja', 'OBJECT', 'EXECUTE');
REVERT;
IF ISNULL(@PuedeEjecutar, 0) = 0
BEGIN
    RAISERROR('Detenido: rebajasreq_app no tiene EXECUTE sobre el SP real (vuelve a correr el 000)', 16, 1);
    RETURN;
END
DECLARE @FilasStaging INT = (SELECT COUNT(*) FROM dbo.RebajasREQ_Prueba_Staging WHERE AGENCIA = @Agencia);
DECLARE @FilasDestino INT = (SELECT COUNT(*) FROM dbo.Tbl_Rebaja_Retiro_Equipos WHERE AGENCIA = @Agencia);
IF @FilasStaging = 0 OR @FilasStaging <> @FilasDestino
BEGIN
    RAISERROR('Detenido: la staging de prueba tiene %d filas de la agencia y el destino %d (deben coincidir)', 16, 1,
              @FilasStaging, @FilasDestino);
    RETURN;
END
-- Mismo contenido (columnas de texto; las demás las convierte el SP): con otro Excel el SP pisaría la carga de REQ
DECLARE @Distintas INT = (SELECT COUNT(*) FROM (
    SELECT CAST(CONTRATO AS NVARCHAR(200)) c, CAST(NUMERO_SERIE AS NVARCHAR(200)) n, CAST(TIPO AS NVARCHAR(200)) t,
           CAST(ESTADO_PRODUCTO AS NVARCHAR(200)) e, CAST(TIPO_MORA AS NVARCHAR(200)) m,
           CAST(Gestion_Agencia AS NVARCHAR(4000)) g, CAST(OBS_FINAL AS NVARCHAR(4000)) o
    FROM dbo.RebajasREQ_Prueba_Staging WHERE AGENCIA = @Agencia
    EXCEPT
    SELECT CAST(CONTRATO AS NVARCHAR(200)), CAST(NUMERO_SERIE AS NVARCHAR(200)), CAST(TIPO AS NVARCHAR(200)),
           CAST(ESTADO_PRODUCTO AS NVARCHAR(200)), CAST(TIPO_MORA AS NVARCHAR(200)),
           CAST(Gestion_Agencia AS NVARCHAR(4000)), CAST(OBS_FINAL AS NVARCHAR(4000))
    FROM dbo.Tbl_Rebaja_Retiro_Equipos WHERE AGENCIA = @Agencia) x);
IF @Distintas > 0
BEGIN
    RAISERROR('Detenido: %d filas de la staging de prueba no están en el destino: REQ cargó otro Excel; súbelo a rebajasREQ', 16, 1,
              @Distintas);
    RETURN;
END
IF OBJECT_ID(N'dbo.RebajasREQ_Prueba_Respaldo_Rebaja', 'U') IS NOT NULL
   OR OBJECT_ID(N'dbo.RebajasREQ_Prueba_Respaldo_Asignacion', 'U') IS NOT NULL
BEGIN
    RAISERROR('Detenido: ya existen respaldos de una prueba anterior (RebajasREQ_Prueba_Respaldo_*); revísalos y bórralos a mano', 16, 1);
    RETURN;
END
RAISERROR('0) Comprobaciones OK: %d filas de la agencia', 0, 1, @FilasStaging) WITH NOWAIT;

-- ---- 1) Respaldo propio ----
SELECT * INTO dbo.RebajasREQ_Prueba_Respaldo_Rebaja
FROM dbo.Tbl_Rebaja_Retiro_Equipos WHERE AGENCIA = @Agencia;

SELECT IDPERIODO, CONTRATO, NUMERO_SERIE, AGENCIA, APLICA, SALDO INTO dbo.RebajasREQ_Prueba_Respaldo_Asignacion
FROM dbo.Tbl_Asignacion_Retiro_Equipo;
RAISERROR('1) Respaldo propio creado', 0, 1) WITH NOWAIT;

-- ---- 2) Staging real con las filas de la agencia ----
BEGIN TRAN;
    DELETE dbo.RebajasREQ_Staging_Rebaja WHERE AGENCIA = @Agencia;
    INSERT dbo.RebajasREQ_Staging_Rebaja
        (IDPERIODO, CANAL, Abono, CONTRATO, NUMERO_SERIE, TIPO, ESTADO_PRODUCTO, TIPO_MORA, APLICA, PAGO, FECHA_PAGO,
         Gestion_Agencia, AGENCIA, OBS_FINAL, saldo)
    SELECT IDPERIODO, CANAL, Abono, CONTRATO, NUMERO_SERIE, TIPO, ESTADO_PRODUCTO, TIPO_MORA, APLICA, PAGO, FECHA_PAGO,
           Gestion_Agencia, AGENCIA, OBS_FINAL, saldo
    FROM dbo.RebajasREQ_Prueba_Staging
    WHERE AGENCIA = @Agencia
    ORDER BY Id;   -- mismo orden que el Excel (FilaNumero)
COMMIT;
RAISERROR('2) Staging real cargada', 0, 1) WITH NOWAIT;

-- ---- 3) SP real como rebajasreq_app ----
DECLARE @t0 DATETIME2 = SYSDATETIME(), @Ms INT;
BEGIN TRY
    EXECUTE AS USER = N'rebajasreq_app';
    EXEC dbo.sp_RebajasREQ_Aplicar_Rebaja @Agencia = @Agencia, @Archivo = @Archivo, @Usuario = @Usuario;
    REVERT;
END TRY
BEGIN CATCH
    IF USER_NAME() = N'rebajasreq_app' REVERT;
    DECLARE @Err NVARCHAR(2048) = ERROR_MESSAGE();
    RAISERROR('3) El SP falló (se deshizo todo; el destino quedó como estaba). Para repetir, borra a mano las tablas RebajasREQ_Prueba_Respaldo_*: %s', 16, 1, @Err);
    RETURN;
END CATCH
SET @Ms = DATEDIFF(MILLISECOND, @t0, SYSDATETIME());
RAISERROR('3) SP ejecutado en %d ms', 0, 1, @Ms) WITH NOWAIT;

-- ---- 4) Verificación ----
-- a) Debe salir: filas = las de antes, lotes = 1, fila_min = 2, archivo y usuario de esta prueba
SELECT COUNT(*) filas, COUNT(DISTINCT LoteId) lotes, MIN(FilaNumero) fila_min, MAX(FilaNumero) fila_max,
       MIN(ArchivoOrigen) archivo, MIN(CargadoPorUsuario) usuario, @Ms duracion_sp_ms
FROM dbo.Tbl_Rebaja_Retiro_Equipos WHERE AGENCIA = @Agencia;

-- b) Diferencias en los datos de negocio contra la carga de REQ (deben ser 0 en ambos sentidos)
SELECT
    (SELECT COUNT(*) FROM (
        SELECT CONTRATO, NUMERO_SERIE, TIPO, ESTADO_PRODUCTO, TIPO_MORA, APLICA, PAGO, FECHA_PAGO, Gestion_Agencia,
               AGENCIA, OBS_FINAL, saldo, FilaNumero
        FROM dbo.Tbl_Rebaja_Retiro_Equipos WHERE AGENCIA = @Agencia
        EXCEPT
        SELECT CONTRATO, NUMERO_SERIE, TIPO, ESTADO_PRODUCTO, TIPO_MORA, APLICA, PAGO, FECHA_PAGO, Gestion_Agencia,
               AGENCIA, OBS_FINAL, saldo, FilaNumero
        FROM dbo.RebajasREQ_Prueba_Respaldo_Rebaja) d) solo_en_rebajasreq,
    (SELECT COUNT(*) FROM (
        SELECT CONTRATO, NUMERO_SERIE, TIPO, ESTADO_PRODUCTO, TIPO_MORA, APLICA, PAGO, FECHA_PAGO, Gestion_Agencia,
               AGENCIA, OBS_FINAL, saldo, FilaNumero
        FROM dbo.RebajasREQ_Prueba_Respaldo_Rebaja
        EXCEPT
        SELECT CONTRATO, NUMERO_SERIE, TIPO, ESTADO_PRODUCTO, TIPO_MORA, APLICA, PAGO, FECHA_PAGO, Gestion_Agencia,
               AGENCIA, OBS_FINAL, saldo, FilaNumero
        FROM dbo.Tbl_Rebaja_Retiro_Equipos WHERE AGENCIA = @Agencia) d) solo_en_req;

-- c) Si hay diferencias: las primeras 10 de cada lado, por fila del Excel, para ver qué columna cambia
SELECT TOP 10 'rebajasREQ' lado, * FROM (
    SELECT CONTRATO, NUMERO_SERIE, TIPO, ESTADO_PRODUCTO, TIPO_MORA, APLICA, PAGO, FECHA_PAGO, Gestion_Agencia,
           AGENCIA, OBS_FINAL, saldo, FilaNumero
    FROM dbo.Tbl_Rebaja_Retiro_Equipos WHERE AGENCIA = @Agencia
    EXCEPT
    SELECT CONTRATO, NUMERO_SERIE, TIPO, ESTADO_PRODUCTO, TIPO_MORA, APLICA, PAGO, FECHA_PAGO, Gestion_Agencia,
           AGENCIA, OBS_FINAL, saldo, FilaNumero
    FROM dbo.RebajasREQ_Prueba_Respaldo_Rebaja) d
ORDER BY FilaNumero;
SELECT TOP 10 'REQ' lado, * FROM (
    SELECT CONTRATO, NUMERO_SERIE, TIPO, ESTADO_PRODUCTO, TIPO_MORA, APLICA, PAGO, FECHA_PAGO, Gestion_Agencia,
           AGENCIA, OBS_FINAL, saldo, FilaNumero
    FROM dbo.RebajasREQ_Prueba_Respaldo_Rebaja
    EXCEPT
    SELECT CONTRATO, NUMERO_SERIE, TIPO, ESTADO_PRODUCTO, TIPO_MORA, APLICA, PAGO, FECHA_PAGO, Gestion_Agencia,
           AGENCIA, OBS_FINAL, saldo, FilaNumero
    FROM dbo.Tbl_Rebaja_Retiro_Equipos WHERE AGENCIA = @Agencia) d
ORDER BY FilaNumero;

-- d) La asignación (APLICA y SALDO de todas las agencias) debería quedar igual: 0 y 0.
--    Usp_Aplicar_Rebaja recorre TODAS las rebajas, no solo las de la agencia: si la asignación cambió desde la última
--    carga de REQ (p. ej. una asignación nueva), aquí aparecerán diferencias que no son de rebajasREQ; cualquier carga de
--    REQ las produciría igual. Revisarlas con REQ antes de concluir.
SELECT
    (SELECT COUNT(*) FROM (SELECT IDPERIODO, CONTRATO, NUMERO_SERIE, AGENCIA, APLICA, SALDO FROM dbo.Tbl_Asignacion_Retiro_Equipo
                           EXCEPT SELECT * FROM dbo.RebajasREQ_Prueba_Respaldo_Asignacion) d) asignacion_cambiada,
    (SELECT COUNT(*) FROM (SELECT * FROM dbo.RebajasREQ_Prueba_Respaldo_Asignacion
                           EXCEPT SELECT IDPERIODO, CONTRATO, NUMERO_SERIE, AGENCIA, APLICA, SALDO FROM dbo.Tbl_Asignacion_Retiro_Equipo) d) asignacion_antes;
GO

/* ---- REVERSA (solo si la verificación sale mal; cambia la agencia si no es SMART LEGAL) ----
-- Rebajas: vuelve a dejar exactamente la carga de REQ (con su LoteId, archivo y usuario).
BEGIN TRAN;
    DELETE dbo.Tbl_Rebaja_Retiro_Equipos WHERE AGENCIA = N'SMART LEGAL';
    INSERT dbo.Tbl_Rebaja_Retiro_Equipos
        (CONTRATO, NUMERO_SERIE, TIPO, ESTADO_PRODUCTO, TIPO_MORA, APLICA, PAGO, FECHA_PAGO, Gestion_Agencia, AGENCIA,
         OBS_FINAL, Fecha_Carga_UTC, LoteId, ArchivoOrigen, FilaNumero, CargadoPorUsuario, saldo)
    SELECT CONTRATO, NUMERO_SERIE, TIPO, ESTADO_PRODUCTO, TIPO_MORA, APLICA, PAGO, FECHA_PAGO, Gestion_Agencia, AGENCIA,
           OBS_FINAL, Fecha_Carga_UTC, LoteId, ArchivoOrigen, FilaNumero, CargadoPorUsuario, saldo
    FROM dbo.RebajasREQ_Prueba_Respaldo_Rebaja;
COMMIT;

-- Asignación: solo si d) mostró cambios. Antes de correrlo, revisa que (IDPERIODO, CONTRATO, NUMERO_SERIE) no se
-- repita en las filas que cambiaron; si se repite, la reversa de esas filas es ambigua y hay que verla con REQ.
UPDATE a SET APLICA = r.APLICA, SALDO = r.SALDO
FROM dbo.Tbl_Asignacion_Retiro_Equipo a
JOIN dbo.RebajasREQ_Prueba_Respaldo_Asignacion r
  ON r.IDPERIODO = a.IDPERIODO AND r.CONTRATO = a.CONTRATO AND r.NUMERO_SERIE = a.NUMERO_SERIE
WHERE EXISTS (SELECT a.APLICA, a.SALDO EXCEPT SELECT r.APLICA, r.SALDO);
*/
