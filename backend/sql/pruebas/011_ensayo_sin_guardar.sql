-- Ensayo del SP REAL que SIEMPRE se deshace (ROLLBACK). Lo ejecuta un admin (sa) en SSMS, en una ventana acordada con REQ.
--
-- Alternativa al 009 cuando REQ no tiene cargado el mismo Excel: en vez de comparar con la carga de REQ, compara con
-- dbo.RebajasREQ_Prueba_Destino (la misma carga, hecha antes desde la app en modo prueba).
--
-- OJO: mientras corre (unos segundos) escribe en Tbl_Rebaja_Retiro_Equipos y Tbl_Asignacion_Retiro_Equipo dentro de una
-- transacción, así que REQ puede quedar esperando. Al final no queda ningún cambio; solo pueden saltarse números de Id.
-- Ejecutar el archivo completo (F5 sin texto seleccionado).

USE [Asignacion_Retiro_eq];
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;        -- si hay un error o se cancela la consulta, se deshace todo
SET LOCK_TIMEOUT 15000;   -- si REQ tiene las tablas ocupadas más de 15 s, se detiene

DECLARE @Agencia NVARCHAR(100) = N'COMSATESA';

-- ---- 0) Comprobaciones (no escriben nada) ----
IF @@TRANCOUNT > 0
BEGIN
    RAISERROR('Detenido: esta ventana tiene una transacción abierta; usa una ventana nueva', 16, 1);
    RETURN;
END
IF NOT EXISTS (SELECT 1 FROM msdb.dbo.backupset
               WHERE database_name = DB_NAME() AND type = 'D' AND backup_finish_date >= DATEADD(HOUR, -24, GETDATE()))
BEGIN
    RAISERROR('Detenido: no hay respaldo completo de la BD de las últimas 24 h (paso 3.1)', 16, 1);
    RETURN;
END
IF OBJECT_ID(N'dbo.RebajasREQ_Staging_Rebaja', 'U') IS NULL OR OBJECT_ID(N'dbo.sp_RebajasREQ_Aplicar_Rebaja', 'P') IS NULL
BEGIN
    RAISERROR('Detenido: faltan 007_staging_real.sql / 008_sp_real.sql', 16, 1);
    RETURN;
END
DECLARE @FilasStaging INT = (SELECT COUNT(*) FROM dbo.RebajasREQ_Prueba_Staging WHERE AGENCIA = @Agencia);
DECLARE @FilasPrueba  INT = (SELECT COUNT(*) FROM dbo.RebajasREQ_Prueba_Destino WHERE AGENCIA = @Agencia);
IF @FilasStaging = 0 OR @FilasStaging <> @FilasPrueba
BEGIN
    RAISERROR('Detenido: staging de prueba %d filas, destino de prueba %d (deben coincidir y no ser 0)', 16, 1,
              @FilasStaging, @FilasPrueba);
    RETURN;
END

-- Los resultados van en variables de tabla: sobreviven al ROLLBACK
DECLARE @Carga TABLE (filas INT, lotes INT, fila_min INT, fila_max INT);
DECLARE @Dif   TABLE (solo_en_sp_real INT, solo_en_prueba INT);
DECLARE @Asig  TABLE (momento CHAR(1), agencia NVARCHAR(200), filas INT, aplica_1 INT, con_saldo INT, saldo FLOAT);
DECLARE @FilasAntes INT, @FilasDespues INT, @t0 DATETIME2, @Ms INT, @Err NVARCHAR(2048);

SELECT @FilasAntes = COUNT(*) FROM dbo.Tbl_Rebaja_Retiro_Equipos WHERE AGENCIA = @Agencia;

BEGIN TRY
    BEGIN TRAN;

    INSERT @Asig
    SELECT 'A', ISNULL(AGENCIA, N''), COUNT(*), SUM(CASE WHEN APLICA = 1 THEN 1 ELSE 0 END), COUNT(SALDO),
           ROUND(SUM(TRY_CONVERT(FLOAT, SALDO)), 2)
    FROM dbo.Tbl_Asignacion_Retiro_Equipo GROUP BY ISNULL(AGENCIA, N'');

    -- ---- 1) Staging real con las filas de la agencia, en el orden del Excel ----
    DELETE dbo.RebajasREQ_Staging_Rebaja WHERE AGENCIA = @Agencia;
    INSERT dbo.RebajasREQ_Staging_Rebaja
        (IDPERIODO, CANAL, Abono, CONTRATO, NUMERO_SERIE, TIPO, ESTADO_PRODUCTO, TIPO_MORA, APLICA, PAGO, FECHA_PAGO,
         Gestion_Agencia, AGENCIA, OBS_FINAL, saldo)
    SELECT IDPERIODO, CANAL, Abono, CONTRATO, NUMERO_SERIE, TIPO, ESTADO_PRODUCTO, TIPO_MORA, APLICA, PAGO, FECHA_PAGO,
           Gestion_Agencia, AGENCIA, OBS_FINAL, saldo
    FROM dbo.RebajasREQ_Prueba_Staging WHERE AGENCIA = @Agencia ORDER BY Id;

    -- ---- 2) SP real, como la app ----
    SET @t0 = SYSDATETIME();
    EXECUTE AS USER = N'rebajasreq_app';
    EXEC dbo.sp_RebajasREQ_Aplicar_Rebaja @Agencia = @Agencia, @Archivo = N'ensayo', @Usuario = N'ensayo';
    REVERT;
    SET @Ms = DATEDIFF(MILLISECOND, @t0, SYSDATETIME());

    -- ---- 3) Medir antes de deshacer ----
    INSERT @Carga
    SELECT COUNT(*), COUNT(DISTINCT LoteId), MIN(FilaNumero), MAX(FilaNumero)
    FROM dbo.Tbl_Rebaja_Retiro_Equipos WHERE AGENCIA = @Agencia;

    -- El SP de prueba numera las filas desde 1 y el real desde 2
    INSERT @Dif
    SELECT
        (SELECT COUNT(*) FROM (
            SELECT CONTRATO, NUMERO_SERIE, TIPO, ESTADO_PRODUCTO, TIPO_MORA, APLICA, PAGO, FECHA_PAGO, Gestion_Agencia,
                   OBS_FINAL, saldo, FilaNumero - 1 fila FROM dbo.Tbl_Rebaja_Retiro_Equipos WHERE AGENCIA = @Agencia
            EXCEPT
            SELECT CONTRATO, NUMERO_SERIE, TIPO, ESTADO_PRODUCTO, TIPO_MORA, APLICA, PAGO, FECHA_PAGO, Gestion_Agencia,
                   OBS_FINAL, saldo, FilaNumero FROM dbo.RebajasREQ_Prueba_Destino WHERE AGENCIA = @Agencia) x),
        (SELECT COUNT(*) FROM (
            SELECT CONTRATO, NUMERO_SERIE, TIPO, ESTADO_PRODUCTO, TIPO_MORA, APLICA, PAGO, FECHA_PAGO, Gestion_Agencia,
                   OBS_FINAL, saldo, FilaNumero fila FROM dbo.RebajasREQ_Prueba_Destino WHERE AGENCIA = @Agencia
            EXCEPT
            SELECT CONTRATO, NUMERO_SERIE, TIPO, ESTADO_PRODUCTO, TIPO_MORA, APLICA, PAGO, FECHA_PAGO, Gestion_Agencia,
                   OBS_FINAL, saldo, FilaNumero - 1 FROM dbo.Tbl_Rebaja_Retiro_Equipos WHERE AGENCIA = @Agencia) x);

    INSERT @Asig
    SELECT 'D', ISNULL(AGENCIA, N''), COUNT(*), SUM(CASE WHEN APLICA = 1 THEN 1 ELSE 0 END), COUNT(SALDO),
           ROUND(SUM(TRY_CONVERT(FLOAT, SALDO)), 2)
    FROM dbo.Tbl_Asignacion_Retiro_Equipo GROUP BY ISNULL(AGENCIA, N'');

    ROLLBACK;   -- siempre: es un ensayo
END TRY
BEGIN CATCH
    SET @Err = ERROR_MESSAGE();
    IF @@TRANCOUNT > 0 ROLLBACK;
    IF USER_NAME() = N'rebajasreq_app' REVERT;
    RAISERROR('El ensayo falló y se deshizo todo: %s', 16, 1, @Err);
    RETURN;
END CATCH

-- ---- 4) Resultados ----
SELECT @FilasDespues = COUNT(*) FROM dbo.Tbl_Rebaja_Retiro_Equipos WHERE AGENCIA = @Agencia;

-- a) filas = las del Excel, lotes = 1, fila_min = 2
SELECT filas, @FilasStaging filas_esperadas, lotes, fila_min, fila_max, @Ms duracion_sp_ms FROM @Carga;

-- b) Debe dar 0 y 0: el SP real convierte los datos igual que el de prueba
SELECT solo_en_sp_real, solo_en_prueba FROM @Dif;

-- c) Qué cambiaría en la asignación, por agencia (solo las que cambian). Solo debe salir la agencia del ensayo: si sale
--    otra, el SP real está aplicando rebajas ajenas (pasó el 2026-12-04, antes de pasarle la agencia a Usp_Aplicar_Rebaja).
SELECT a.agencia, a.filas,
       a.aplica_1  aplica_1_antes,  d.aplica_1  aplica_1_despues,
       a.con_saldo con_saldo_antes, d.con_saldo con_saldo_despues,
       a.saldo     saldo_antes,     d.saldo     saldo_despues
FROM @Asig a JOIN @Asig d ON d.agencia = a.agencia AND d.momento = 'D'
WHERE a.momento = 'A'
  AND (a.aplica_1 <> d.aplica_1 OR a.con_saldo <> d.con_saldo OR ISNULL(a.saldo, 0) <> ISNULL(d.saldo, 0))
ORDER BY a.agencia;

-- d) Se deshizo: los dos primeros números deben ser iguales y el tercero 0
SELECT @FilasAntes rebajas_req_antes, @FilasDespues rebajas_req_ahora,
       (SELECT COUNT(*) FROM dbo.RebajasREQ_Staging_Rebaja WHERE AGENCIA = @Agencia) staging_real;
GO
SET LOCK_TIMEOUT -1;
