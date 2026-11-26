-- SOLO LECTURA. Revisión del piloto (paso 6.4): lo corre el responsable en SSMS y pega el resultado en el chat.
-- Cambia la agencia si el piloto no es SMART LEGAL.

USE [Asignacion_Retiro_eq];
GO
SET NOCOUNT ON;
DECLARE @Agencia NVARCHAR(100) = N'SMART LEGAL';

-- 1) Carga vigente de la agencia en el destino: debe ser UNA carga de rebajasREQ (un LoteId, archivo y usuario de la
--    app, FilaNumero desde 2). Si aparece una carga de REQ posterior, la agencia se cargó por las dos vías.
SELECT LoteId, ArchivoOrigen, CargadoPorUsuario, MIN(Fecha_Carga_UTC) fecha_utc, COUNT(*) filas,
       MIN(FilaNumero) fila_min, MAX(FilaNumero) fila_max,
       SUM(CASE WHEN APLICA = 1 THEN 1 ELSE 0 END) aplica_1, SUM(CASE WHEN APLICA = 0 THEN 1 ELSE 0 END) aplica_0,
       SUM(CASE WHEN saldo IS NULL THEN 1 ELSE 0 END) saldo_null
FROM dbo.Tbl_Rebaja_Retiro_Equipos
WHERE AGENCIA = @Agencia
GROUP BY LoteId, ArchivoOrigen, CargadoPorUsuario;

-- 2) Últimas cargas de rebajasREQ de la agencia (bitácora de la app)
SELECT TOP 10 Id, Usuario, Archivo, Agencia, Filas, Estado, Error, Inicio, Fin, DuracionSpMs
FROM dbo.AppCargas
WHERE Agencia LIKE N'%' + @Agencia + N'%'
ORDER BY Id DESC;

-- 3) Efecto en la asignación: series de la agencia con APLICA = 0 en la rebaja que siguen en 1 en la asignación
--    (debe ser 0; Usp_Aplicar_Rebaja cruza solo por NUMERO_SERIE)
SELECT COUNT(DISTINCT a.NUMERO_SERIE) series_sin_aplicar
FROM dbo.Tbl_Rebaja_Retiro_Equipos r
JOIN dbo.Tbl_Asignacion_Retiro_Equipo a ON a.NUMERO_SERIE = r.NUMERO_SERIE
WHERE r.AGENCIA = @Agencia AND r.APLICA = 0 AND a.APLICA = 1;

-- 4) Saldo: filas con APLICA = 1 cuyo saldo en la asignación no coincide con el de la rebaja (debe ser 0, salvo
--    series repetidas con saldos distintos: ver P1 de preguntas_req.md)
SELECT COUNT(*) saldo_distinto
FROM dbo.Tbl_Rebaja_Retiro_Equipos r
JOIN dbo.Tbl_Asignacion_Retiro_Equipo a ON a.NUMERO_SERIE = r.NUMERO_SERIE
WHERE r.AGENCIA = @Agencia AND r.APLICA = 1
  AND EXISTS (SELECT r.saldo EXCEPT SELECT a.SALDO);
