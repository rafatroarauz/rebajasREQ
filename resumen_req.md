# rebajasREQ: qué necesita saber y aprobar REQ

rebajasREQ es una app aparte (sitio propio de IIS en el mismo servidor, en `https://rebajasreq.duckdns.org`). Reemplaza, para las agencias que se pasen a
ella, la carga de rebajas de REQ: hace lo mismo (borra la agencia, inserta su Excel y ejecuta
`dbo.Usp_Aplicar_Rebaja`), pero en una sola transacción.

**Qué se crea en `Asignacion_Retiro_eq`** (objetos nuevos; no se modifica ningún objeto de REQ):
- `dbo.RebajasREQ_Staging_Rebaja`: staging propia de rebajasREQ (`007_staging_real.sql`).
- `dbo.sp_RebajasREQ_Aplicar_Rebaja @Agencia, @Archivo, @Usuario` (`008_sp_real.sql`). En una transacción con
  `TRY/CATCH`:
  1. `DELETE` de la agencia en `Tbl_Rebaja_Retiro_Equipos`;
  2. `INSERT` desde la staging, con un `LoteId` por carga, `ArchivoOrigen`, `CargadoPorUsuario` y `FilaNumero`;
  3. `EXEC dbo.Usp_Aplicar_Rebaja`, sin cambios.

  Si falla, se deshace todo. Descarta `IDPERIODO`, `CANAL` y `Abono`, y guarda los datos tal cual, igual que la
  carga de REQ.
- Login `rebajasreq_app`: solo puede ejecutar ese SP y escribir en sus tablas propias (`AppUsuarios`, `AppCargas` y la
  staging). No tiene permisos sobre objetos de REQ.

**Qué se pide a REQ**
1. **OK** para crear el `007` y el `008`.
2. **Ventana** para la prueba controlada (`pruebas/009_prueba_controlada.sql`). Antes se hace un respaldo completo.
   La prueba reaplica a SMART LEGAL el último Excel que REQ le haya cargado (al 2026-12-03, el del 02/12, con 43 924
   filas), y destino y asignación tienen que quedar iguales. Escribe en `Tbl_Rebaja_Retiro_Equipos` y `Tbl_Asignacion_Retiro_Equipo` solo a través del SP, y trae la
   reversa.
3. **Piloto con SMART LEGAL**: mientras dure, esa agencia **no** se carga por la pantalla de REQ. Cada agencia se
   carga por una sola vía, porque la última carga reemplaza a la anterior.

**Avisos para quien administre REQ y la BD** (no los cambia rebajasREQ):
- Al 2026-12-03 el único respaldo completo registrado de la BD es del 2026-07-28. Está en modelo FULL sin respaldos
  de log, y el log ocupaba 14,7 GB (2026-10-19).
- La instancia de SQL Server es **Developer Edition**, cuya licencia no permite usarla en producción.
- El certificado de `pickupec.duckdns.org` vence el **2027-01-12** y no tiene renovación programada en win-acme.
- `Usp_Aplicar_Rebaja`:
  - nunca devuelve `APLICA` a 1;
  - un `saldo` vacío deja en `NULL` el saldo de la asignación;
  - cruza solo por `NUMERO_SERIE` (3 695 series están en más de una agencia);
  - `Tbl_Asignacion_Retiro_Equipo` no tiene índice por esa columna.

  Detalle en la P1 de `preguntas_req.md`.
