-- SOLO LECTURA. Monitoreo de cargas de rebajasREQ (paso 6.5): lo corre el responsable en SSMS. Lo normal es que las
-- dos primeras consultas salgan vacías.

USE [Asignacion_Retiro_eq];
GO
SET NOCOUNT ON;

-- 1) Cargas trabadas: EN_PROCESO hace más de 15 min (la app las marca como ERROR al reiniciarse el servicio)
SELECT Id, Usuario, Archivo, Agencia, Filas, Inicio, DATEDIFF(MINUTE, Inicio, SYSDATETIME()) minutos
FROM dbo.AppCargas
WHERE Estado = 'EN_PROCESO' AND Inicio < DATEADD(MINUTE, -15, SYSDATETIME());

-- 2) Cargas con ERROR en los últimos 7 días
SELECT Id, Usuario, Archivo, Agencia, Filas, Error, Inicio, Fin
FROM dbo.AppCargas
WHERE Estado = 'ERROR' AND Inicio >= DATEADD(DAY, -7, SYSDATETIME())
ORDER BY Id DESC;

-- 3) Resumen por día de los últimos 7 días
SELECT CAST(Inicio AS DATE) dia, Estado, COUNT(*) cargas, SUM(Filas) filas, MAX(DuracionSpMs) sp_ms_max
FROM dbo.AppCargas
WHERE Inicio >= DATEADD(DAY, -7, SYSDATETIME())
GROUP BY CAST(Inicio AS DATE), Estado
ORDER BY dia DESC, Estado;
