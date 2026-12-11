-- BORRADOR (fase 3): SP REAL de rebajasREQ. Propuesta de P1 en preguntas_req.md, a confirmar con REQ.
-- NO ejecutar hasta tener: (1) respaldo completo reciente de la BD, (2) el OK de REQ y (3) 007_staging_real.sql.
-- Lo ejecuta un admin en SSMS. Crea un SP NUEVO con nombre propio (CREATE OR ALTER no pisa nada de REQ).
--
-- Hace lo mismo que la carga de rebajas de REQ (P0), pero en una sola transacción:
--   1) DELETE de las rebajas de @Agencia en dbo.Tbl_Rebaja_Retiro_Equipos;
--   2) INSERT desde dbo.RebajasREQ_Staging_Rebaja, con la conversión de tipos ya verificada con sp_RebajasREQ_Prueba
--      (50 449 filas, 2026-10-19), un LoteId por ejecución, ArchivoOrigen, CargadoPorUsuario y FilaNumero (desde 2,
--      como REQ; la app omite las filas vacías, así que si el Excel las tiene en medio el número puede correrse);
--      IDPERIODO, CANAL y Abono se descartan (P3); #N/D y saldos vacíos quedan igual que en REQ (P5);
--   3) EXEC dbo.Usp_Aplicar_Rebaja (de REQ; no se modifica) solo para esta agencia y este lote. REQ le agregó esos
--      parámetros el 2026-10-20.
-- Si algo falla, se deshace todo (también lo de Usp_Aplicar_Rebaja) y el error llega a la app con THROW.
-- Es idempotente: ejecutarlo dos veces con la misma staging deja lo mismo. Por eso el reintento de la app es seguro.
--
-- Permisos: rebajasreq_app solo recibe EXECUTE sobre este SP (ver 000). El SP, dbo.Tbl_Rebaja_Retiro_Equipos y
-- dbo.Usp_Aplicar_Rebaja son de dbo: el encadenamiento de propiedad le permite escribir sin GRANT directo.
--
-- Ojo: Usp_Aplicar_Rebaja corre dentro de la transacción, así que mientras dura (hoy ~2 s; una versión anterior tardaba
-- ~117 s) bloquea las filas de Tbl_Asignacion_Retiro_Equipo que actualiza.
--
-- En la app (.env.production): SP_RETIRO=dbo.sp_RebajasREQ_Aplicar_Rebaja, SP_RETIRO_PARAM_AGENCIA=@Agencia,
-- SP_RETIRO_PARAM_ARCHIVO=@Archivo, SP_RETIRO_PARAM_USUARIO=@Usuario.

USE [Asignacion_Retiro_eq];
GO

CREATE OR ALTER PROCEDURE dbo.sp_RebajasREQ_Aplicar_Rebaja
    @Agencia NVARCHAR(100),
    @Archivo NVARCHAR(260) = NULL,
    @Usuario NVARCHAR(256) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    -- Sin filas en staging, el DELETE dejaría a la agencia sin rebajas: se rechaza
    IF NOT EXISTS (SELECT 1 FROM dbo.RebajasREQ_Staging_Rebaja WHERE AGENCIA = @Agencia)
        THROW 50010, 'No hay filas en la staging para la agencia indicada', 1;

    IF EXISTS (SELECT 1 FROM dbo.RebajasREQ_Staging_Rebaja
               WHERE AGENCIA = @Agencia
                 AND UPPER(LTRIM(RTRIM(APLICA))) NOT IN (N'SI', N'SÍ', N'NO', N'1', N'0', N'TRUE', N'FALSE'))
        THROW 50011, 'APLICA con valor no reconocido (use SI/NO/1/0/TRUE/FALSE)', 1;

    DECLARE @Lote UNIQUEIDENTIFIER = NEWID();          -- uno por carga, como REQ (P4)
    DECLARE @Ahora DATETIME2(7) = SYSUTCDATETIME();

    BEGIN TRY
        BEGIN TRAN;

        DELETE dbo.Tbl_Rebaja_Retiro_Equipos WHERE AGENCIA = @Agencia;

        INSERT dbo.Tbl_Rebaja_Retiro_Equipos
            (CONTRATO, NUMERO_SERIE, TIPO, ESTADO_PRODUCTO, TIPO_MORA, APLICA, PAGO, FECHA_PAGO, Gestion_Agencia,
             AGENCIA, OBS_FINAL, Fecha_Carga_UTC, LoteId, ArchivoOrigen, FilaNumero, CargadoPorUsuario, saldo)
        SELECT CONTRATO, NUMERO_SERIE, TIPO, ESTADO_PRODUCTO, TIPO_MORA,
               CASE WHEN UPPER(LTRIM(RTRIM(APLICA))) IN (N'SI', N'SÍ', N'1', N'TRUE') THEN 1 ELSE 0 END,
               CASE WHEN UPPER(LTRIM(RTRIM(PAGO))) IN (N'SI', N'SÍ', N'1', N'TRUE') THEN 1
                    WHEN UPPER(LTRIM(RTRIM(PAGO))) IN (N'NO', N'0', N'FALSE')       THEN 0 END,
               TRY_CONVERT(DATE, LEFT(FECHA_PAGO, 10)),
               Gestion_Agencia, AGENCIA, OBS_FINAL,
               @Ahora, @Lote, @Archivo,
               ROW_NUMBER() OVER (ORDER BY Id) + 1,   -- fila del Excel (la 1 son los títulos), como REQ
               @Usuario,
               TRY_CONVERT(FLOAT, saldo)
        FROM dbo.RebajasREQ_Staging_Rebaja
        WHERE AGENCIA = @Agencia;

        -- Sin parámetros aplicaría las rebajas guardadas de TODAS las agencias, aunque sean viejas
        EXEC dbo.Usp_Aplicar_Rebaja @Agencia = @Agencia, @LoteId = @Lote;

        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        THROW;
    END CATCH
END
GO
