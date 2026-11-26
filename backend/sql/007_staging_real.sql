-- BORRADOR (fase 3): staging REAL de rebajasREQ en la BD de REQ. Propuesta de P2 en preguntas_req.md, a confirmar con REQ.
-- NO ejecutar hasta tener: (1) respaldo completo reciente de la BD y (2) el OK de REQ.
-- Lo ejecuta un admin en SSMS. Re-ejecutable (guardas), sin DROP. No toca ningún objeto de REQ.
--
-- Es una copia exacta de dbo.RebajasREQ_Prueba_Staging (verificado el 2026-10-19): todo en NVARCHAR, con los largos de
-- dbo.Tbl_Rebaja_Retiro_Equipos, para que un valor demasiado largo falle al cargar la staging (error claro en la app)
-- y no dentro del SP. Los tipos los convierte el SP (008). IDPERIODO, CANAL y Abono vienen en el Excel y se guardan
-- aquí, pero el SP los descarta (P3).
-- La app borra e inserta por agencia (DELETE ... WHERE AGENCIA = ?): de ahí el índice por AGENCIA.

USE [Asignacion_Retiro_eq];
GO

IF OBJECT_ID(N'dbo.RebajasREQ_Staging_Rebaja', 'U') IS NULL
CREATE TABLE dbo.RebajasREQ_Staging_Rebaja (
    Id               BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_RebajasREQ_Staging_Rebaja PRIMARY KEY,
    IDPERIODO        NVARCHAR(10)  NULL,
    CANAL            NVARCHAR(50)  NULL,
    Abono            NVARCHAR(30)  NULL,
    CONTRATO         NVARCHAR(50)  NOT NULL,
    NUMERO_SERIE     NVARCHAR(100) NOT NULL,
    TIPO             NVARCHAR(200) NOT NULL,
    ESTADO_PRODUCTO  NVARCHAR(200) NULL,
    TIPO_MORA        NVARCHAR(50)  NULL,
    APLICA           NVARCHAR(10)  NOT NULL,   -- SI/NO/1/0/TRUE/FALSE; el SP lo convierte a bit
    PAGO             NVARCHAR(10)  NULL,
    FECHA_PAGO       NVARCHAR(30)  NULL,       -- el SP lo convierte a date
    Gestion_Agencia  NVARCHAR(200) NULL,
    AGENCIA          NVARCHAR(100) NOT NULL,
    OBS_FINAL        NVARCHAR(500) NULL,
    saldo            NVARCHAR(30)  NULL        -- el SP lo convierte a float
);
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes
               WHERE object_id = OBJECT_ID(N'dbo.RebajasREQ_Staging_Rebaja') AND name = N'IX_RebajasREQ_Staging_Rebaja_Agencia')
    CREATE INDEX IX_RebajasREQ_Staging_Rebaja_Agencia ON dbo.RebajasREQ_Staging_Rebaja (AGENCIA);
GO
