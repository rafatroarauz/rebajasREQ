-- Cada usuario pertenece a una agencia; la carga y la bitácora quedan por agencia
IF COL_LENGTH('dbo.AppUsuarios', 'Agencia') IS NULL
    ALTER TABLE dbo.AppUsuarios ADD Agencia NVARCHAR(100) NULL;
GO
IF COL_LENGTH('dbo.AppCargas', 'Agencia') IS NULL
    ALTER TABLE dbo.AppCargas ADD Agencia NVARCHAR(100) NULL;
GO
