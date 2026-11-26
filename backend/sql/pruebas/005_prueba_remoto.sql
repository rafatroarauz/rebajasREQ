-- Prueba de rebajasREQ contra la BD de REQ, SOLO con objetos de nombre propio (RebajasREQ_Prueba_*).
-- Réplica de 003_prueba_local.sql con estas diferencias: no hace DROP (usa guardas) y las columnas
-- imitan a dbo.Tbl_Rebaja_Retiro_Equipos. No toca ningún objeto de REQ.
-- Objetos: dbo.RebajasREQ_Prueba_Staging, dbo.RebajasREQ_Prueba_Destino, dbo.sp_RebajasREQ_Prueba
-- Ejecutar con un admin (el login rebajasreq_app no puede crear objetos).

-- Staging: lo que llega del Excel, tal cual (incluida AGENCIA, que viene en el propio Excel).
-- Tipos laxos (NVARCHAR) a propósito: los tipos y reglas viven en el SP. Incluye IDPERIODO, CANAL y Abono
-- del Excel real aunque dbo.Tbl_Rebaja_Retiro_Equipos no los tenga.
IF OBJECT_ID(N'dbo.RebajasREQ_Prueba_Staging', 'U') IS NULL
CREATE TABLE dbo.RebajasREQ_Prueba_Staging (
    Id               BIGINT IDENTITY(1,1) NOT NULL PRIMARY KEY,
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

-- Destino de prueba: misma forma que dbo.Tbl_Rebaja_Retiro_Equipos (tipos reales, defaults de lote y fecha).
IF OBJECT_ID(N'dbo.RebajasREQ_Prueba_Destino', 'U') IS NULL
CREATE TABLE dbo.RebajasREQ_Prueba_Destino (
    Id               BIGINT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    IDPERIODO        INT           NULL,
    CANAL            NVARCHAR(50)  NULL,
    Abono            FLOAT         NULL,
    CONTRATO         NVARCHAR(50)  NOT NULL,
    NUMERO_SERIE     NVARCHAR(100) NOT NULL,
    TIPO             NVARCHAR(200) NOT NULL,
    ESTADO_PRODUCTO  NVARCHAR(200) NULL,
    TIPO_MORA        NVARCHAR(50)  NULL,
    APLICA           BIT           NOT NULL,
    PAGO             BIT           NULL,
    FECHA_PAGO       DATE          NULL,
    Gestion_Agencia  NVARCHAR(200) NULL,
    AGENCIA          NVARCHAR(100) NOT NULL,
    OBS_FINAL        NVARCHAR(500) NULL,
    Fecha_Carga_UTC  DATETIME2(3)  NOT NULL CONSTRAINT DF_RebajasREQ_Prueba_Destino_Fecha DEFAULT (SYSUTCDATETIME()),
    LoteId           UNIQUEIDENTIFIER NOT NULL CONSTRAINT DF_RebajasREQ_Prueba_Destino_Lote DEFAULT (NEWID()),
    FilaNumero       INT           NULL,
    saldo            FLOAT         NULL
);
GO

-- Si las tablas ya existían de una ejecución anterior, se les agregan las columnas nuevas (re-ejecutable).
IF COL_LENGTH('dbo.RebajasREQ_Prueba_Staging', 'IDPERIODO') IS NULL ALTER TABLE dbo.RebajasREQ_Prueba_Staging ADD IDPERIODO NVARCHAR(10) NULL;
IF COL_LENGTH('dbo.RebajasREQ_Prueba_Staging', 'CANAL')     IS NULL ALTER TABLE dbo.RebajasREQ_Prueba_Staging ADD CANAL     NVARCHAR(50) NULL;
IF COL_LENGTH('dbo.RebajasREQ_Prueba_Staging', 'Abono')     IS NULL ALTER TABLE dbo.RebajasREQ_Prueba_Staging ADD Abono     NVARCHAR(30) NULL;
IF COL_LENGTH('dbo.RebajasREQ_Prueba_Destino', 'IDPERIODO') IS NULL ALTER TABLE dbo.RebajasREQ_Prueba_Destino ADD IDPERIODO INT          NULL;
IF COL_LENGTH('dbo.RebajasREQ_Prueba_Destino', 'CANAL')     IS NULL ALTER TABLE dbo.RebajasREQ_Prueba_Destino ADD CANAL     NVARCHAR(50) NULL;
IF COL_LENGTH('dbo.RebajasREQ_Prueba_Destino', 'Abono')     IS NULL ALTER TABLE dbo.RebajasREQ_Prueba_Destino ADD Abono     FLOAT        NULL;
GO

-- SP de prueba: procesa solo la agencia indicada (reemplaza lo de esa agencia en Destino).
-- Falla a propósito si alguna fila tiene ESTADO_PRODUCTO = 'FALLAR' (para probar el reintento).
-- Nombre propio y nuevo: CREATE OR ALTER no pisa nada de REQ.
CREATE OR ALTER PROCEDURE dbo.sp_RebajasREQ_Prueba @Agencia NVARCHAR(100) AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF EXISTS (SELECT 1 FROM dbo.RebajasREQ_Prueba_Staging WHERE AGENCIA = @Agencia AND ESTADO_PRODUCTO = N'FALLAR')
        THROW 50001, 'ESTADO_PRODUCTO = FALLAR de prueba', 1;

    IF EXISTS (SELECT 1 FROM dbo.RebajasREQ_Prueba_Staging
               WHERE AGENCIA = @Agencia
                 AND UPPER(APLICA) NOT IN (N'SI', N'SÍ', N'NO', N'1', N'0', N'TRUE', N'FALSE'))
        THROW 50002, 'APLICA con valor no reconocido (use SI/NO/1/0/TRUE/FALSE)', 1;

    BEGIN TRAN;
        DELETE dbo.RebajasREQ_Prueba_Destino WHERE AGENCIA = @Agencia;

        INSERT dbo.RebajasREQ_Prueba_Destino
            (IDPERIODO, CANAL, Abono, CONTRATO, NUMERO_SERIE, TIPO, ESTADO_PRODUCTO, TIPO_MORA, APLICA, PAGO,
             FECHA_PAGO, Gestion_Agencia, AGENCIA, OBS_FINAL, FilaNumero, saldo)
        SELECT TRY_CONVERT(INT, IDPERIODO), CANAL, TRY_CONVERT(FLOAT, Abono),
               CONTRATO, NUMERO_SERIE, TIPO, ESTADO_PRODUCTO, TIPO_MORA,
               CASE WHEN UPPER(APLICA) IN (N'SI', N'SÍ', N'1', N'TRUE') THEN 1 ELSE 0 END,
               CASE WHEN UPPER(PAGO)   IN (N'SI', N'SÍ', N'1', N'TRUE') THEN 1
                    WHEN UPPER(PAGO)   IN (N'NO', N'0', N'FALSE')       THEN 0 END,
               TRY_CONVERT(DATE, LEFT(FECHA_PAGO, 10)),
               Gestion_Agencia, AGENCIA, OBS_FINAL,
               ROW_NUMBER() OVER (ORDER BY Id),
               TRY_CONVERT(FLOAT, saldo)
        FROM dbo.RebajasREQ_Prueba_Staging
        WHERE AGENCIA = @Agencia;
    COMMIT;
END
GO
