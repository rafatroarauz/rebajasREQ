-- AppCargas.Agencia guarda la(s) agencia(s) del Excel de cada carga (la bitácora). AppUsuarios.Agencia quedó SIN USO
-- desde que la agencia sale del Excel (2026-10-16); se conserva solo para no alterar bases ya creadas.
IF COL_LENGTH('dbo.AppUsuarios', 'Agencia') IS NULL
    ALTER TABLE dbo.AppUsuarios ADD Agencia NVARCHAR(100) NULL;
GO
IF COL_LENGTH('dbo.AppCargas', 'Agencia') IS NULL
    ALTER TABLE dbo.AppCargas ADD Agencia NVARCHAR(100) NULL;
GO
