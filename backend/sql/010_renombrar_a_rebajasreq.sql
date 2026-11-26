-- Paso R de despliegue.md: la app pasó de llamarse Briefing a rebajasREQ (2026-11-26). Renombra en la BD lo que ya
-- existía con el nombre viejo. Solo toca objetos propios de la app; nada de REQ.
-- Lo ejecuta un admin (sa) en SSMS, CON EL SERVICIO DETENIDO (guia_servidor.md, paso R). Es re-ejecutable.
-- Orden completo: este script -> pruebas/005_prueba_remoto.sql (crea dbo.sp_RebajasREQ_Prueba) ->
--                 000_login_rebajasreq_app.sql (crea rebajasreq_app con sus GRANT; cambiar CAMBIA_ESTA_CLAVE en la copia local).
-- No cambia datos: las filas de staging, destino, AppUsuarios y AppCargas se conservan.
USE [Asignacion_Retiro_eq];
GO
SET XACT_ABORT ON;

-- Que nadie esté conectado con el login viejo (el servicio tiene que estar detenido)
IF EXISTS (SELECT 1 FROM sys.dm_exec_sessions WHERE login_name = N'briefing_app')
BEGIN
    RAISERROR('Detenido: hay sesiones de briefing_app. Detén el servicio briefingREQ y vuelve a ejecutar.', 16, 1);
    SET NOEXEC ON;
END
GO

BEGIN TRAN;
    -- 1) Tablas de prueba
    IF OBJECT_ID(N'dbo.Briefing_Prueba_Staging', 'U') IS NOT NULL AND OBJECT_ID(N'dbo.RebajasREQ_Prueba_Staging', 'U') IS NULL
        EXEC sp_rename N'dbo.Briefing_Prueba_Staging', N'RebajasREQ_Prueba_Staging';
    IF OBJECT_ID(N'dbo.Briefing_Prueba_Destino', 'U') IS NOT NULL AND OBJECT_ID(N'dbo.RebajasREQ_Prueba_Destino', 'U') IS NULL
        EXEC sp_rename N'dbo.Briefing_Prueba_Destino', N'RebajasREQ_Prueba_Destino';

    -- 2) Defaults del destino de prueba
    IF OBJECT_ID(N'dbo.DF_Briefing_Prueba_Destino_Fecha', 'D') IS NOT NULL
        EXEC sp_rename N'dbo.DF_Briefing_Prueba_Destino_Fecha', N'DF_RebajasREQ_Prueba_Destino_Fecha', N'OBJECT';
    IF OBJECT_ID(N'dbo.DF_Briefing_Prueba_Destino_Lote', 'D') IS NOT NULL
        EXEC sp_rename N'dbo.DF_Briefing_Prueba_Destino_Lote', N'DF_RebajasREQ_Prueba_Destino_Lote', N'OBJECT';

    -- 3) Respaldos de un 009 anterior, si los hubiera (el intento del 2026-10 se detuvo antes de crearlos)
    IF OBJECT_ID(N'dbo.Briefing_Prueba_Respaldo_Rebaja', 'U') IS NOT NULL AND OBJECT_ID(N'dbo.RebajasREQ_Prueba_Respaldo_Rebaja', 'U') IS NULL
        EXEC sp_rename N'dbo.Briefing_Prueba_Respaldo_Rebaja', N'RebajasREQ_Prueba_Respaldo_Rebaja';
    IF OBJECT_ID(N'dbo.Briefing_Prueba_Respaldo_Asignacion', 'U') IS NOT NULL AND OBJECT_ID(N'dbo.RebajasREQ_Prueba_Respaldo_Asignacion', 'U') IS NULL
        EXEC sp_rename N'dbo.Briefing_Prueba_Respaldo_Asignacion', N'RebajasREQ_Prueba_Respaldo_Asignacion';

    -- 4) SP de prueba viejo: no se renombra (sp_rename deja el nombre viejo en su definición); el 005 lo crea de nuevo
    IF OBJECT_ID(N'dbo.sp_Briefing_Prueba', 'P') IS NOT NULL
        DROP PROCEDURE dbo.sp_Briefing_Prueba;
COMMIT;
GO

-- 5) Usuario y login viejos (no son dueños de nada; el 000 crea rebajasreq_app)
IF EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'briefing_app')
    DROP USER [briefing_app];
GO
USE [master];
GO
IF EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'briefing_app')
    DROP LOGIN [briefing_app];
GO
SET NOEXEC OFF;
GO

-- Verificación: debe listar RebajasREQ_Prueba_Staging y RebajasREQ_Prueba_Destino, y ningún objeto Briefing_*
USE [Asignacion_Retiro_eq];
SELECT name, type_desc FROM sys.objects
WHERE name LIKE N'%Briefing%' OR name LIKE N'%RebajasREQ%'
ORDER BY name;
SELECT name FROM sys.database_principals WHERE name IN (N'briefing_app', N'rebajasreq_app');
GO
