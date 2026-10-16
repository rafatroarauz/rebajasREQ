-- Bitácora de cargas del resultado de retiro
IF OBJECT_ID('dbo.AppCargas', 'U') IS NULL
CREATE TABLE dbo.AppCargas (
    Id         INT IDENTITY(1,1) PRIMARY KEY,
    Usuario    NVARCHAR(100)  NOT NULL,
    Archivo    NVARCHAR(260)  NOT NULL,
    Filas      INT            NULL,
    Estado     VARCHAR(10)    NOT NULL,  -- EN_PROCESO | OK | ERROR
    Error      NVARCHAR(1000) NULL,
    Inicio     DATETIME2      NOT NULL DEFAULT SYSDATETIME(),
    Fin        DATETIME2      NULL,
    DuracionSpMs INT          NULL
);
GO
