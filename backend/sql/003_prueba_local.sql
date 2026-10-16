-- Solo pruebas locales: staging y SP de ejemplo (el SP procesa solo la agencia indicada)
IF OBJECT_ID('dbo.RetiroResultado_Staging','U') IS NOT NULL DROP TABLE dbo.RetiroResultado_Staging;
IF OBJECT_ID('dbo.RetiroResultado','U') IS NOT NULL DROP TABLE dbo.RetiroResultado;
GO
CREATE TABLE dbo.RetiroResultado_Staging (
    Agencia NVARCHAR(100) NOT NULL, Serie NVARCHAR(50) NOT NULL, Estado_Retiro NVARCHAR(50) NOT NULL,
    Observacion NVARCHAR(200) NULL, Fecha NVARCHAR(30) NULL);
CREATE TABLE dbo.RetiroResultado (Agencia NVARCHAR(100), Serie NVARCHAR(50), Estado_Retiro NVARCHAR(50), Procesado DATETIME2 DEFAULT SYSDATETIME());
GO
CREATE OR ALTER PROCEDURE dbo.sp_ProcesarRetiro @Agencia NVARCHAR(100) AS
BEGIN
    IF EXISTS (SELECT 1 FROM dbo.RetiroResultado_Staging WHERE Agencia = @Agencia AND Estado_Retiro = 'FALLAR')
        THROW 50001, 'Estado FALLAR de prueba', 1;
    DELETE dbo.RetiroResultado WHERE Agencia = @Agencia;
    INSERT dbo.RetiroResultado (Agencia, Serie, Estado_Retiro)
        SELECT Agencia, Serie, Estado_Retiro FROM dbo.RetiroResultado_Staging WHERE Agencia = @Agencia;
END
GO
