-- Limpia SOLO los datos de la prueba de rebajasREQ para repetir la demo desde cero.
-- Borra filas (DELETE), no objetos: las tablas, el SP, el login y el usuario 'prueba' se conservan.
-- Solo toca objetos propios: RebajasREQ_Prueba_Staging, RebajasREQ_Prueba_Destino y dbo.AppCargas.
-- No toca ninguna tabla de REQ (p. ej. Tbl_Rebaja_Retiro_Equipos). Ejecutar con un admin.
USE [Asignacion_Retiro_eq];
GO
SET XACT_ABORT ON;

-- 1) Antes: cuántas filas hay
SELECT 'Staging' AS tabla, COUNT(*) AS filas FROM dbo.RebajasREQ_Prueba_Staging
UNION ALL SELECT 'Destino', COUNT(*) FROM dbo.RebajasREQ_Prueba_Destino
UNION ALL SELECT 'AppCargas (prueba)', COUNT(*) FROM dbo.AppCargas WHERE Usuario = N'prueba';

BEGIN TRAN;
    DELETE FROM dbo.RebajasREQ_Prueba_Destino;
    DELETE FROM dbo.RebajasREQ_Prueba_Staging;
    DELETE FROM dbo.AppCargas WHERE Usuario = N'prueba';   -- bitácora solo del usuario de prueba

    -- Opcional: que los Id vuelvan a empezar en 1 (útil para la demo)
    DBCC CHECKIDENT ('dbo.RebajasREQ_Prueba_Destino', RESEED, 0) WITH NO_INFOMSGS;
    DBCC CHECKIDENT ('dbo.RebajasREQ_Prueba_Staging', RESEED, 0) WITH NO_INFOMSGS;
    IF NOT EXISTS (SELECT 1 FROM dbo.AppCargas)
        DBCC CHECKIDENT ('dbo.AppCargas', RESEED, 0) WITH NO_INFOMSGS;
COMMIT;

-- 2) Después: todo debe quedar en 0
SELECT 'Staging' AS tabla, COUNT(*) AS filas FROM dbo.RebajasREQ_Prueba_Staging
UNION ALL SELECT 'Destino', COUNT(*) FROM dbo.RebajasREQ_Prueba_Destino
UNION ALL SELECT 'AppCargas (prueba)', COUNT(*) FROM dbo.AppCargas WHERE Usuario = N'prueba';
GO
