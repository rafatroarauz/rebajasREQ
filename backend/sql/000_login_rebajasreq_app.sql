-- Login de mínimo privilegio para la app rebajasREQ (en vez de sa).
-- Lo ejecuta un administrador (sa) en SSMS. NO crea tablas ni SP: eso lo hacen 001/002/004/005.
-- Es idempotente. Orden recomendado:
--   1) Este script (crea login/usuario; los GRANT se saltan los objetos que aún no existen)
--   2) 001_usuarios.sql, 002_bitacora_carga.sql, 004_agencia.sql, pruebas/005_prueba_remoto.sql
--      (producción: 007_staging_real.sql y 008_sp_real.sql)
--   3) Este script otra vez (ahora sí aplica los GRANT)
-- Antes de ejecutar: cambia la contraseña de abajo (no la subas a git con el valor real).

USE [master];
GO
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'rebajasreq_app')
    CREATE LOGIN [rebajasreq_app]
        WITH PASSWORD = N'CAMBIA_ESTA_CLAVE',
             CHECK_POLICY = ON,
             DEFAULT_DATABASE = [Asignacion_Retiro_eq];
GO

USE [Asignacion_Retiro_eq];
GO
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'rebajasreq_app')
    CREATE USER [rebajasreq_app] FOR LOGIN [rebajasreq_app] WITH DEFAULT_SCHEMA = dbo;
GO

-- Tablas propias de la app: usuarios y bitácora (create_user.py hace MERGE -> SELECT/INSERT/UPDATE)
IF OBJECT_ID(N'dbo.AppUsuarios', 'U') IS NOT NULL
    GRANT SELECT, INSERT, UPDATE ON dbo.AppUsuarios TO [rebajasreq_app];
ELSE PRINT 'Pendiente: dbo.AppUsuarios no existe todavía';

IF OBJECT_ID(N'dbo.AppCargas', 'U') IS NOT NULL
    GRANT SELECT, INSERT, UPDATE ON dbo.AppCargas TO [rebajasreq_app];
ELSE PRINT 'Pendiente: dbo.AppCargas no existe todavía';

-- Staging de prueba: la app hace DELETE (solo filas de la agencia) + INSERT y lee sys.columns (lo da el SELECT)
IF OBJECT_ID(N'dbo.RebajasREQ_Prueba_Staging', 'U') IS NOT NULL
    GRANT SELECT, INSERT, DELETE ON dbo.RebajasREQ_Prueba_Staging TO [rebajasreq_app];
ELSE PRINT 'Pendiente: dbo.RebajasREQ_Prueba_Staging no existe todavía';

-- SP de prueba: la app solo lo ejecuta. Como el SP y la tabla Destino son del mismo dueño (dbo),
-- el encadenamiento de propiedad permite que escriba en RebajasREQ_Prueba_Destino sin GRANT directo.
IF OBJECT_ID(N'dbo.sp_RebajasREQ_Prueba', 'P') IS NOT NULL
    GRANT EXECUTE ON dbo.sp_RebajasREQ_Prueba TO [rebajasreq_app];
ELSE PRINT 'Pendiente: dbo.sp_RebajasREQ_Prueba no existe todavía';
GO

-- Producción (007/008): lo mismo sobre la staging y el SP reales. El SP escribe en dbo.Tbl_Rebaja_Retiro_Equipos y
-- ejecuta dbo.Usp_Aplicar_Rebaja por encadenamiento de propiedad (todo es de dbo), sin GRANT directo.
IF OBJECT_ID(N'dbo.RebajasREQ_Staging_Rebaja', 'U') IS NOT NULL
    GRANT SELECT, INSERT, DELETE ON dbo.RebajasREQ_Staging_Rebaja TO [rebajasreq_app];
ELSE PRINT 'Pendiente: dbo.RebajasREQ_Staging_Rebaja no existe todavía (007)';

IF OBJECT_ID(N'dbo.sp_RebajasREQ_Aplicar_Rebaja', 'P') IS NOT NULL
    GRANT EXECUTE ON dbo.sp_RebajasREQ_Aplicar_Rebaja TO [rebajasreq_app];
ELSE PRINT 'Pendiente: dbo.sp_RebajasREQ_Aplicar_Rebaja no existe todavía (008)';
GO

-- No se concede nada sobre dbo.Tbl_Rebaja_Retiro_Equipos ni otros objetos de REQ.
-- Al cerrar la prueba: rotar la contraseña (ALTER LOGIN [rebajasreq_app] WITH PASSWORD = N'...') y quitar lo de prueba:
--   REVOKE SELECT, INSERT, DELETE ON dbo.RebajasREQ_Prueba_Staging FROM [rebajasreq_app];
--   REVOKE EXECUTE ON dbo.sp_RebajasREQ_Prueba FROM [rebajasreq_app];
